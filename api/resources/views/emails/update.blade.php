<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light">
<title>{{ $subject }}</title>
</head>
<body style="margin:0;padding:0;background:#FFF3E6;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#1B1B2F;">
@if (! empty($preview))<div style="display:none;max-height:0;overflow:hidden;">{{ $preview }}</div>@endif
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#FFF3E6;padding:28px 12px;">
<tr><td align="center">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border-radius:18px;overflow:hidden;box-shadow:0 6px 24px rgba(150,70,0,.10);">
    <tr><td style="background:#E8650C;background-image:linear-gradient(135deg,#F07B1F,#C2410C);padding:22px 28px;">
      <table role="presentation" cellpadding="0" cellspacing="0"><tr>
        <td style="vertical-align:middle;"><img src="https://abvpconnect.org/abvp-emblem-r.png?v=3" width="44" height="44" alt="ABVP" style="display:block;border-radius:50%;background:#fff;"></td>
        <td style="vertical-align:middle;padding-left:12px;color:#ffffff;">
          <div style="font-size:18px;font-weight:800;letter-spacing:.2px;">ABVP Connect</div>
          <div style="font-size:12px;opacity:.9;">Akhil Bharatiya Vidyarthi Parishad</div>
        </td>
      </tr></table>
    </td></tr>
    <tr><td style="padding:28px 28px 8px;">
      <p style="margin:0 0 14px;font-size:16px;">Namaste{{ $name ? ' '.$name : '' }} 🙏</p>
      @if (! empty($heading))<h1 style="margin:0 0 14px;font-size:22px;line-height:1.3;color:#1B1B2F;">{{ $heading }}</h1>@endif
      @foreach ($paragraphs as $p)
        <p style="margin:0 0 14px;font-size:15px;line-height:1.6;color:#3F3F55;">{!! $p !!}</p>
      @endforeach
      @if (! empty($buttonUrl))
      <table role="presentation" cellpadding="0" cellspacing="0" style="margin:8px 0 18px;"><tr><td style="background:#E8650C;border-radius:12px;">
        <a href="{{ $buttonUrl }}" style="display:inline-block;padding:13px 24px;font-size:15px;font-weight:700;color:#ffffff;text-decoration:none;">{{ $buttonLabel ?: 'Open' }}</a>
      </td></tr></table>
      @endif
    </td></tr>
    <tr><td style="padding:6px 28px 24px;font-size:12px;color:#9A8F86;line-height:1.6;border-top:1px solid #F3E6D8;">
      <p style="margin:14px 0 6px;">{{ $reason }}</p>
      @if (! empty($unsubscribeUrl))<p style="margin:0 0 6px;"><a href="{{ $unsubscribeUrl }}" style="color:#9A8F86;text-decoration:underline;">Unsubscribe from ABVP Connect updates</a></p>@endif
      <p style="margin:0;">Gyan · Sheel · Ekta · <a href="https://abvpconnect.org" style="color:#C2410C;text-decoration:none;font-weight:700;">abvpconnect.org</a></p>
    </td></tr>
  </table>
</td></tr>
</table>
</body>
</html>
