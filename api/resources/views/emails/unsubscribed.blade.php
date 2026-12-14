<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>{{ $on ? 'Subscribed' : 'Unsubscribed' }} · ABVP Connect</title>
<link rel="icon" href="https://abvpconnect.org/favicon-r.png"></head>
<body style="margin:0;background:#FFF3E6;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#1B1B2F;">
<div style="max-width:460px;margin:48px auto;padding:0 16px;">
  <div style="background:#fff;border-radius:18px;padding:28px;text-align:center;box-shadow:0 6px 24px rgba(150,70,0,.10);">
    <img src="https://abvpconnect.org/abvp-emblem-r.png" width="64" height="64" alt="ABVP" style="border-radius:50%;">
    @if ($on)
      <h1 style="font-size:22px;margin:16px 0 8px;">You will get updates again</h1>
      <p style="color:#5E5E73;line-height:1.6;margin:0 0 18px;">We will email {{ $email }} about events and news from ABVP Connect.</p>
    @else
      <h1 style="font-size:22px;margin:16px 0 8px;">You are unsubscribed</h1>
      <p style="color:#5E5E73;line-height:1.6;margin:0 0 18px;">We will not send updates to {{ $email }} any more. You will still get codes you ask for, such as password reset.</p>
      <form method="post" action="{{ $resubscribeUrl }}"><button style="border:0;background:#FFF1E4;color:#B9470A;font-weight:700;font-size:15px;border-radius:12px;padding:12px 20px;cursor:pointer;">Changed your mind? Subscribe again</button></form>
    @endif
    <p style="margin:18px 0 0;"><a href="https://abvpconnect.org" style="color:#C2410C;font-weight:700;text-decoration:none;">abvpconnect.org</a></p>
  </div>
</div>
</body></html>
