<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light">
<title>{{ $subject }}</title>
</head>
<body style="margin:0;padding:0;background:#FFF3E6;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#1B1B2F;">
<div style="display:none;max-height:0;overflow:hidden;">Your ABVP Connect account is ready{{ $memberId ? ' · Member ID '.$memberId : '' }}. Here is how to get started.</div>
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#FFF3E6;padding:28px 12px;">
<tr><td align="center">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border-radius:18px;overflow:hidden;box-shadow:0 6px 24px rgba(150,70,0,.10);">
    {{-- Header (unchanged) --}}
    <tr><td style="background:#E8650C;background-image:linear-gradient(135deg,#F07B1F,#C2410C);padding:22px 28px;">
      <table role="presentation" cellpadding="0" cellspacing="0"><tr>
        <td style="vertical-align:middle;"><img src="https://abvpconnect.org/abvp-emblem-r.png" width="44" height="44" alt="ABVP" style="display:block;border-radius:50%;background:#fff;"></td>
        <td style="vertical-align:middle;padding-left:12px;color:#ffffff;">
          <div style="font-size:18px;font-weight:800;letter-spacing:.2px;">ABVP Connect</div>
          <div style="font-size:12px;opacity:.9;">Akhil Bharatiya Vidyarthi Parishad</div>
        </td>
      </tr></table>
    </td></tr>

    {{-- Hero --}}
    <tr><td align="center" style="padding:30px 28px 6px;">
      <div style="font-size:40px;line-height:1;">🎉</div>
      <h1 style="margin:12px 0 6px;font-size:25px;line-height:1.25;color:#1B1B2F;">Welcome to ABVP Connect!</h1>
      <p style="margin:0 0 6px;font-size:17px;font-weight:700;color:#3F3F55;">Namaste {{ $name }} 🙏</p>
      <p style="margin:0;font-size:15px;line-height:1.6;color:#5B5B70;">Your account is ready. You are now part of a nationwide family of karyakartas across Bharat.</p>
    </td></tr>

    {{-- Member card --}}
    <tr><td style="padding:22px 28px 6px;">
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background:#FFF7EE;border:1px solid #F7D9B8;border-radius:16px;">
        <tr><td style="padding:18px 20px;">
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr>
            <td width="56" style="vertical-align:middle;">
              <div style="width:52px;height:52px;border-radius:50%;background:#E8650C;color:#ffffff;font-size:22px;font-weight:800;line-height:52px;text-align:center;">{{ $initial }}</div>
            </td>
            <td style="vertical-align:middle;padding-left:12px;">
              <div style="font-size:17px;font-weight:800;color:#1B1B2F;">{{ $name }}</div>
              <div style="font-size:13px;color:#7A6F66;margin-top:2px;">ABVP Connect member</div>
            </td>
          </tr></table>
          @if ($memberId || $username)
          <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin-top:14px;border-top:1px dashed #F0C79C;"><tr>
            @if ($memberId)
            <td style="padding-top:12px;vertical-align:top;">
              <div style="font-size:11px;letter-spacing:.8px;text-transform:uppercase;color:#9A8F86;font-weight:700;">Member ID</div>
              <div style="font-size:16px;font-weight:800;color:#1B1B2F;font-family:'SFMono-Regular',Menlo,Consolas,monospace;margin-top:3px;">{{ $memberId }}</div>
            </td>
            @endif
            @if ($username)
            <td style="padding-top:12px;vertical-align:top;">
              <div style="font-size:11px;letter-spacing:.8px;text-transform:uppercase;color:#9A8F86;font-weight:700;">Username</div>
              <div style="font-size:16px;font-weight:800;color:#1B1B2F;margin-top:3px;">{{ '@'.$username }}</div>
            </td>
            @endif
          </tr></table>
          @endif
          <div style="font-size:13px;color:#7A6F66;margin-top:12px;">Your profile: <a href="{{ $openUrl }}" style="color:#C2410C;font-weight:700;text-decoration:none;">{{ $profileLabel }}</a></div>
        </td></tr>
      </table>
    </td></tr>

    {{-- Features --}}
    <tr><td style="padding:22px 28px 4px;">
      <h2 style="margin:0 0 12px;font-size:18px;color:#1B1B2F;">Explore ABVP Connect</h2>
      @foreach ($features as $f)
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin-bottom:10px;background:#ffffff;border:1px solid #F1E6DA;border-radius:14px;"><tr>
        <td width="64" style="padding:12px 0 12px 12px;vertical-align:middle;">
          <div style="width:52px;height:52px;border-radius:14px;background:{{ $f['bg'] }};font-size:26px;line-height:52px;text-align:center;">{{ $f['icon'] }}</div>
        </td>
        <td style="padding:12px 14px;vertical-align:middle;">
          <div style="font-size:15px;font-weight:800;color:#1B1B2F;">{{ $f['title'] }}</div>
          <div style="font-size:13.5px;line-height:1.5;color:#5B5B70;margin-top:2px;">{{ $f['text'] }}</div>
        </td>
      </tr></table>
      @endforeach
    </td></tr>

    {{-- Button --}}
    <tr><td style="padding:14px 28px 6px;">
      <table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="background:#E8650C;background-image:linear-gradient(135deg,#F07B1F,#C2410C);border-radius:14px;">
        <a href="{{ $openUrl }}" style="display:block;padding:15px 20px;font-size:17px;font-weight:800;color:#ffffff;text-decoration:none;">Open ABVP Connect →</a>
      </td></tr></table>
      <p style="margin:10px 0 0;font-size:12.5px;line-height:1.5;color:#9A8F86;text-align:center;">Opens in the app if it is installed, otherwise on abvpconnect.org.</p>
      @if ($android || $ios)
      <p style="margin:8px 0 0;font-size:13px;text-align:center;color:#7A6F66;">Get the app:
        @if ($android)<a href="{{ $android }}" style="color:#C2410C;font-weight:700;text-decoration:none;">Google Play</a>@endif
        @if ($android && $ios) · @endif
        @if ($ios)<a href="{{ $ios }}" style="color:#C2410C;font-weight:700;text-decoration:none;">App Store</a>@endif
      </p>
      @endif
    </td></tr>

    <tr><td align="center" style="padding:18px 28px 22px;">
      <p style="margin:0;font-size:14.5px;color:#3F3F55;">Thank you for joining us. Let's connect and grow together!</p>
      <p style="margin:6px 0 0;font-size:13px;font-weight:800;letter-spacing:1.5px;color:#C2410C;">GYAN · SHEEL · EKTA</p>
    </td></tr>

    <tr><td style="padding:6px 28px 24px;font-size:12px;color:#9A8F86;line-height:1.6;border-top:1px solid #F3E6D8;">
      <p style="margin:14px 0 6px;">{{ $reason }}</p>
      <p style="margin:0 0 6px;"><a href="{{ $unsubscribeUrl }}" style="color:#9A8F86;text-decoration:underline;">Unsubscribe from ABVP Connect updates</a></p>
      <p style="margin:0;"><a href="https://abvpconnect.org" style="color:#C2410C;text-decoration:none;font-weight:700;">abvpconnect.org</a></p>
    </td></tr>
  </table>
</td></tr>
</table>
</body>
</html>
