<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light">
<title>{{ $subject }}</title>
</head>
<body style="margin:0;padding:0;background:#FFF3E6;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#1B1B2F;">
<div style="display:none;max-height:0;overflow:hidden;">{{ $preview }}</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#FFF3E6;padding:28px 12px;">
<tr><td align="center">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border-radius:18px;overflow:hidden;box-shadow:0 6px 24px rgba(150,70,0,.10);">
    <tr><td style="background:#E8650C;background-image:linear-gradient(135deg,#F07B1F,#C2410C);padding:22px 28px;">
      <table role="presentation" cellpadding="0" cellspacing="0"><tr>
        <td style="vertical-align:middle;"><img src="https://abvpconnect.org/abvp-emblem-r.png?v=3" width="44" height="44" alt="ABVP" style="display:block;border-radius:50%;background:#fff;"></td>
        <td style="vertical-align:middle;padding-left:12px;color:#ffffff;">
          <div style="font-size:18px;font-weight:800;letter-spacing:.2px;">ABVP Connect</div>
          <div style="font-size:12px;opacity:.9;">Your week in {{ $prant }}</div>
        </td>
      </tr></table>
    </td></tr>
    <tr><td style="padding:26px 28px 6px;">
      <p style="margin:0 0 6px;font-size:16px;">Namaste{{ $name ? ' '.$name : '' }} 🙏</p>
      <p style="margin:0 0 8px;font-size:15px;line-height:1.6;color:#3F3F55;">Here is what happened in {{ $prant }} this week.</p>
    </td></tr>

    @if (count($circulars))
    <tr><td style="padding:10px 28px 4px;">
      <div style="font-size:12px;font-weight:800;letter-spacing:1.2px;color:#C2410C;text-transform:uppercase;margin-bottom:10px;">📢 New circulars</div>
      @foreach ($circulars as $c)
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#FFF7EE;border:1px solid #F6E2CC;border-radius:12px;margin:0 0 10px;">
        <tr><td style="padding:12px 14px;">
          <div style="font-size:15px;font-weight:700;color:#1B1B2F;">{{ $c['title'] }}</div>
          <div style="font-size:12px;color:#9A8F86;margin:2px 0 6px;">{{ $c['date'] }}</div>
          @if ($c['text'])<div style="font-size:14px;line-height:1.5;color:#3F3F55;">{{ $c['text'] }}</div>@endif
        </td></tr>
      </table>
      @endforeach
    </td></tr>
    @endif

    @if (count($posts))
    <tr><td style="padding:12px 28px 4px;">
      <div style="font-size:12px;font-weight:800;letter-spacing:1.2px;color:#C2410C;text-transform:uppercase;margin-bottom:10px;">🔥 Top posts</div>
      @foreach ($posts as $p)
      <a href="{{ $p['url'] }}" style="text-decoration:none;color:inherit;display:block;">
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="border:1px solid #F1E6DA;border-radius:12px;margin:0 0 12px;overflow:hidden;">
        <tr>
          @if ($p['image'])<td width="96" style="width:96px;vertical-align:top;"><img src="{{ $p['image'] }}" width="96" height="96" alt="" style="display:block;width:96px;height:96px;object-fit:cover;"></td>@endif
          <td style="padding:10px 14px;vertical-align:top;">
            <div style="font-size:14px;font-weight:700;color:#1B1B2F;">{{ $p['author'] }}</div>
            @if ($p['text'])<div style="font-size:14px;line-height:1.45;color:#3F3F55;margin-top:3px;">{{ $p['text'] }}</div>@endif
            <div style="font-size:12px;color:#9A8F86;margin-top:6px;">♥ {{ $p['likes'] }} &nbsp; 💬 {{ $p['comments'] }}</div>
          </td>
        </tr>
      </table>
      </a>
      @endforeach
    </td></tr>
    @endif

    <tr><td style="padding:4px 28px 22px;">
      <table role="presentation" cellpadding="0" cellspacing="0"><tr><td style="background:#E8650C;border-radius:12px;">
        <a href="https://abvpconnect.org/app" style="display:inline-block;padding:13px 24px;font-size:15px;font-weight:700;color:#ffffff;text-decoration:none;">Open ABVP Connect</a>
      </td></tr></table>
    </td></tr>
    <tr><td style="padding:6px 28px 24px;font-size:12px;color:#9A8F86;line-height:1.6;border-top:1px solid #F3E6D8;">
      <p style="margin:14px 0 6px;">You get this weekly summary because "Email me updates" is on in your ABVP Connect profile.</p>
      <p style="margin:0 0 6px;"><a href="{{ $unsubscribeUrl }}" style="color:#9A8F86;text-decoration:underline;">Unsubscribe from ABVP Connect updates</a></p>
      <p style="margin:0;">Gyan · Sheel · Ekta · <a href="https://abvpconnect.org" style="color:#C2410C;text-decoration:none;font-weight:700;">abvpconnect.org</a></p>
    </td></tr>
  </table>
</td></tr>
</table>
</body>
</html>
