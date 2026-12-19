<?php

namespace App\Support;

/**
 * "My ABVP journey": what someone did in ABVP and what they do now.
 * Anyone can fill it – current karyakartas, former karyakartas and supporters.
 */
class Journey
{
    public const STATUSES = ['active', 'former', 'supporter'];

    public const LEVELS = ['unit', 'nagar', 'district', 'vibhag', 'prant', 'kshetra', 'national', 'other'];

    public const NOW = ['student', 'job', 'business', 'profession', 'public_life', 'farming', 'teaching', 'homemaker', 'retired', 'other'];

    public const HELP = ['mentor', 'volunteer', 'speak', 'donate', 'network'];

    public static function rules(): array
    {
        $year = (int) date('Y');

        return [
            'status' => ['required', 'in:'.implode(',', self::STATUSES)],
            'joined_year' => ['nullable', 'integer', 'min:1949', 'max:'.$year],
            'joined_place' => ['nullable', 'string', 'max:120'],
            'roles' => ['nullable', 'array', 'max:15'],
            'roles.*.title' => ['required', 'string', 'max:80'],
            'roles.*.level' => ['nullable', 'in:'.implode(',', self::LEVELS)],
            'roles.*.place' => ['nullable', 'string', 'max:80'],
            'roles.*.from' => ['nullable', 'integer', 'min:1949', 'max:'.$year],
            'roles.*.to' => ['nullable', 'integer', 'min:1949', 'max:'.$year, 'gte:roles.*.from'],
            'now_doing' => ['nullable', 'in:'.implode(',', self::NOW)],
            'now_details' => ['nullable', 'string', 'max:160'],
            'now_city' => ['nullable', 'string', 'max:80'],
            'can_help' => ['nullable', 'array', 'max:5'],
            'can_help.*' => ['in:'.implode(',', self::HELP)],
            'note' => ['nullable', 'string', 'max:1000'],
        ];
    }

    /** Clean, ordered copy of what was sent (newest role first). */
    public static function clean(array $v): array
    {
        $roles = collect($v['roles'] ?? [])
            ->map(fn ($r) => [
                'title' => trim($r['title']),
                'level' => $r['level'] ?? null,
                'place' => isset($r['place']) && trim($r['place']) !== '' ? trim($r['place']) : null,
                'from' => isset($r['from']) ? (int) $r['from'] : null,
                'to' => isset($r['to']) ? (int) $r['to'] : null,
            ])
            ->sortByDesc(fn ($r) => [$r['to'] === null ? 9999 : $r['to'], $r['from'] ?? 0])
            ->values()->all();

        $str = fn ($k) => isset($v[$k]) && trim((string) $v[$k]) !== '' ? trim((string) $v[$k]) : null;

        return [
            'status' => $v['status'],
            'joined_year' => isset($v['joined_year']) ? (int) $v['joined_year'] : null,
            'joined_place' => $str('joined_place'),
            'roles' => $roles,
            'now_doing' => $v['now_doing'] ?? null,
            'now_details' => $str('now_details'),
            'now_city' => $str('now_city'),
            'can_help' => array_values(array_unique($v['can_help'] ?? [])),
            'note' => $str('note'),
            'updated_at' => now()->toIso8601String(),
        ];
    }

    /** One line for profiles, e.g. "With ABVP since 2008 · Prant Sah Mantri (2014–2016)". */
    /** Admin → Settings → Website: whether members see and fill the ABVP journey. On by default. */
    public static function enabled(): bool
    {
        return \App\Models\Setting::value('features.journey', '1') !== '0';
    }

    public static function summary(?array $j): ?string
    {
        if (! self::enabled()) {
            return null;
        }
        if (! $j || empty($j['status'])) {
            return null;
        }
        $bits = [];
        $since = $j['joined_year'] ?? null;
        $bits[] = match ($j['status']) {
            'active' => $since ? "Karyakarta since {$since}" : 'Karyakarta',
            'former' => $since ? "Former karyakarta · joined {$since}" : 'Former karyakarta',
            default => $since ? "With ABVP since {$since}" : 'ABVP supporter',
        };
        $top = $j['roles'][0] ?? null;
        if ($top) {
            $years = $top['from'] ? ' ('.$top['from'].'–'.($top['to'] ?? 'now').')' : '';
            $bits[] = $top['title'].$years;
        }

        return implode(' · ', $bits);
    }
}
