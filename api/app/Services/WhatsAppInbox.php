<?php

namespace App\Services;

use App\Models\User;
use App\Models\WhatsAppChat;
use App\Models\WhatsAppChatMessage;
use App\Support\Mobile;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use RuntimeException;
use Symfony\Component\Mime\MimeTypes;
use Throwable;

/**
 * The WhatsApp inbox: replies people send to the ABVP Connect WhatsApp number (from Meta's
 * webhook) and the admins' answers. Photos, voice notes, videos and files are copied to private
 * storage, because Meta deletes its copy after about 30 days.
 */
class WhatsAppInbox
{
    public const KEEP_DAYS = 90;

    public const MAX_MEDIA_BYTES = 16 * 1024 * 1024;

    private const MEDIA = ['image', 'video', 'audio', 'document', 'sticker'];

    /**
     * Saves the messages in one webhook "value". Returns the IDs of saved messages whose photo or
     * file still has to be downloaded (done after the webhook has answered Meta).
     */
    public static function receive(array $value): array
    {
        $names = [];
        foreach ($value['contacts'] ?? [] as $c) {
            if (! empty($c['wa_id'])) {
                $names[(string) $c['wa_id']] = Str::limit(trim((string) ($c['profile']['name'] ?? '')), 120, '');
            }
        }

        $download = [];
        foreach ($value['messages'] ?? [] as $msg) {
            $from = preg_replace('/\D/', '', (string) ($msg['from'] ?? ''));
            $wamid = (string) ($msg['id'] ?? '');
            if ($from === '' || $wamid === '' || ($msg['type'] ?? '') === 'reaction'
                || WhatsAppChatMessage::where('wamid', $wamid)->where('direction', 'in')->exists()) {
                continue;
            }
            [$type, $body, $media] = self::parse($msg);
            $mobile = Mobile::normalize($from) ?? '+'.$from;
            $at = isset($msg['timestamp']) && ctype_digit((string) $msg['timestamp'])
                ? \Illuminate\Support\Carbon::createFromTimestamp((int) $msg['timestamp']) : now();

            $chat = WhatsAppChat::firstOrNew(['mobile' => $mobile]);
            $chat->user_id ??= User::where('mobile', $mobile)->value('id');
            if (! empty($names[$from])) {
                $chat->name = $names[$from];
            }
            $chat->last_preview = Str::limit(self::preview($type, $body), 190);
            $chat->last_message_at = $at;
            $chat->last_inbound_at = $at;
            $chat->unread = ($chat->unread ?? 0) + 1;
            $chat->save();

            $m = $chat->messages()->create([
                'direction' => 'in', 'type' => $type, 'body' => $body, 'wamid' => $wamid, 'status' => 'received',
                'media_id' => $media['id'] ?? null, 'media_mime' => $media['mime_type'] ?? null,
                'media_name' => isset($media['filename']) ? Str::limit((string) $media['filename'], 190, '') : null,
                'created_at' => $at,
            ]);
            if ($m->media_id) {
                $download[] = $m->id;
            }
        }

        return $download;
    }

    /** Delivery reports for the admins' replies. */
    public static function status(array $s): void
    {
        $rank = ['sent' => 1, 'delivered' => 2, 'read' => 3, 'failed' => 4];
        $status = $s['status'] ?? null;
        if (! isset($rank[$status]) || empty($s['id'])) {
            return;
        }
        $m = WhatsAppChatMessage::where('wamid', $s['id'])->where('direction', 'out')->first();
        if (! $m || $rank[$status] <= ($rank[$m->status] ?? 0)) {
            return;
        }
        $err = null;
        if ($status === 'failed') {
            $e = $s['errors'][0] ?? [];
            $err = Str::limit(trim('('.($e['code'] ?? '?').') '.($e['error_data']['details'] ?? $e['message'] ?? $e['title'] ?? 'Failed')), 240);
        }
        $m->update(['status' => $status, 'error' => $err]);
    }

    /** [type, text, media] from one webhook message. */
    private static function parse(array $msg): array
    {
        $type = (string) ($msg['type'] ?? 'other');

        return match (true) {
            $type === 'text' => ['text', (string) ($msg['text']['body'] ?? ''), null],
            in_array($type, self::MEDIA, true) => [$type, isset($msg[$type]['caption']) ? (string) $msg[$type]['caption'] : null, $msg[$type] ?? null],
            $type === 'button' => ['button', (string) ($msg['button']['text'] ?? ''), null],
            $type === 'interactive' => ['button', (string) ($msg['interactive']['button_reply']['title'] ?? $msg['interactive']['list_reply']['title'] ?? ''), null],
            $type === 'location' => ['location', trim(implode("\n", array_filter([
                $msg['location']['name'] ?? null, $msg['location']['address'] ?? null,
                isset($msg['location']['latitude'], $msg['location']['longitude'])
                    ? 'https://maps.google.com/?q='.$msg['location']['latitude'].','.$msg['location']['longitude'] : null,
            ]))), null],
            $type === 'contacts' => ['other', 'Contact: '.trim((string) ($msg['contacts'][0]['name']['formatted_name'] ?? '')), null],
            default => ['other', 'This message type cannot be shown here. Open it on WhatsApp.', null],
        };
    }

    public static function preview(string $type, ?string $body): string
    {
        $label = ['image' => '📷 Photo', 'video' => '🎥 Video', 'audio' => '🎤 Voice note', 'document' => '📄 Document', 'sticker' => 'Sticker', 'location' => '📍 Location'][$type] ?? null;
        $body = trim((string) $body);

        return $label ? trim($label.($body !== '' && $type !== 'location' ? ': '.$body : '')) : ($body !== '' ? $body : 'Message');
    }

    /** Copies a photo or file from Meta to private storage. */
    public static function download(WhatsAppChatMessage $m): void
    {
        if (! $m->media_id || $m->media_path) {
            return;
        }
        $w = SignInSettings::whatsapp();
        if (! $w['token']) {
            return;
        }
        try {
            $info = Http::timeout(15)->withToken($w['token'])->acceptJson()->get(WhatsAppMessages::url(rawurlencode($m->media_id)));
            $url = $info->json('url');
            if (! $info->successful() || ! $url || (int) $info->json('file_size') > self::MAX_MEDIA_BYTES) {
                $m->update(['error' => $info->successful() ? 'File larger than 16 MB, not saved.' : 'Could not download the file.']);

                return;
            }
            $file = Http::timeout(60)->withToken($w['token'])->get($url);
            if (! $file->successful() || strlen($file->body()) > self::MAX_MEDIA_BYTES) {
                $m->update(['error' => 'Could not download the file.']);

                return;
            }
            $mime = (string) ($info->json('mime_type') ?: $m->media_mime ?: 'application/octet-stream');
            $mime = trim(Str::before($mime, ';'));
            $ext = MimeTypes::getDefault()->getExtensions($mime)[0] ?? 'bin';
            $path = 'whatsapp/'.now()->format('Y/m').'/'.Str::uuid().'.'.$ext;
            Storage::disk(config('abvp.media_disk'))->put($path, $file->body(), ['visibility' => 'private']);
            $m->update(['media_path' => $path, 'media_mime' => $mime, 'media_id' => null, 'error' => null]);
        } catch (Throwable $e) {
            report($e);
        }
    }

    /** A short-lived private link to a saved photo or file, for the admin panel. */
    public static function mediaUrl(WhatsAppChatMessage $m): ?string
    {
        if (! $m->media_path) {
            return null;
        }
        $disk = MediaStorage::read($m->media_path);
        if (! $disk) {
            return null;
        }

        return MediaStorage::isLocal($disk)
            ? \Illuminate\Support\Facades\URL::temporarySignedRoute('whatsapp.media', now()->addMinutes(60), ['message' => $m->id])
            : $disk->temporaryUrl($m->media_path, now()->addMinutes(60));
    }

    /** Sends a free-form text reply (only inside the 24-hour window). Returns Meta's message ID. */
    public static function sendText(string $mobile, string $text): string
    {
        $w = SignInSettings::whatsapp();
        if (! $w['phone_number_id'] || ! $w['token']) {
            throw new RuntimeException('WhatsApp is not set up: Settings → Sign-in & members → WhatsApp.');
        }
        $r = Http::timeout(15)->withToken($w['token'])->acceptJson()->post(WhatsAppMessages::url(rawurlencode($w['phone_number_id']).'/messages'), [
            'messaging_product' => 'whatsapp', 'recipient_type' => 'individual',
            'to' => preg_replace('/\D/', '', $mobile),
            'type' => 'text', 'text' => ['body' => $text, 'preview_url' => true],
        ]);
        $id = $r->json('messages.0.id');
        if (! $r->successful() || ! $id) {
            $code = $r->json('error.code');
            $why = $r->json('error.error_data.details') ?: $r->json('error.message') ?: 'HTTP '.$r->status();
            throw new RuntimeException(($code ? '('.$code.') ' : '').$why, (int) $code);
        }

        return $id;
    }

    /** Shows the person blue ticks on their last message once an admin has opened the chat. */
    public static function markRead(string $wamid): void
    {
        $w = SignInSettings::whatsapp();
        if (! $w['phone_number_id'] || ! $w['token']) {
            return;
        }
        rescue(fn () => Http::timeout(8)->withToken($w['token'])->acceptJson()->post(WhatsAppMessages::url(rawurlencode($w['phone_number_id']).'/messages'), [
            'messaging_product' => 'whatsapp', 'status' => 'read', 'message_id' => $wamid,
        ]), null, false);
    }

    /** Deletes messages (and their files) older than 90 days, and chats left empty. */
    public static function prune(): int
    {
        $cut = now()->subDays(self::KEEP_DAYS);
        $n = 0;
        WhatsAppChatMessage::where('created_at', '<', $cut)->orderBy('id')->chunkById(500, function ($rows) use (&$n) {
            foreach ($rows as $m) {
                if ($m->media_path) {
                    rescue(fn () => MediaStorage::read($m->media_path)?->delete($m->media_path), null, false);
                }
            }
            $n += WhatsAppChatMessage::whereIn('id', $rows->pluck('id'))->delete();
        });
        WhatsAppChat::whereDoesntHave('messages')->delete();

        return $n;
    }

    /** Deletes one chat with all its messages and files. */
    public static function forget(WhatsAppChat $chat): void
    {
        foreach ($chat->messages()->whereNotNull('media_path')->pluck('media_path') as $path) {
            rescue(fn () => MediaStorage::read($path)?->delete($path), null, false);
        }
        $chat->delete();
    }
}
