<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<meta name="theme-color" content="#E8650C">
<title>{{ $on ? 'Subscribed' : 'Unsubscribed' }} · ABVP Connect</title>
<link rel="icon" href="https://abvpconnect.org/favicon-r.png?v=3">
<style>
  * { box-sizing: border-box }
  body { margin: 0; min-height: 100vh; background: #FFF3E6; background-image: radial-gradient(circle at 15% 0%, #FFE2C4 0, transparent 45%), radial-gradient(circle at 100% 100%, #FFE9D6 0, transparent 40%); font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; color: #1B1B2F; }
  .wrap { max-width: 480px; margin: 0 auto; padding: 40px 16px; }
  .card { background: #fff; border-radius: 22px; overflow: hidden; box-shadow: 0 10px 40px rgba(150, 70, 0, .14); }
  .head { display: flex; align-items: center; gap: 12px; padding: 18px 22px; color: #fff; background: linear-gradient(135deg, #F07B1F, #C2410C); }
  .head img { width: 42px; height: 42px; border-radius: 50%; background: #fff; }
  .head b { display: block; font-size: 17px; letter-spacing: .2px; }
  .head span { font-size: 12px; opacity: .9; }
  .body { padding: 30px 26px 26px; text-align: center; }
  .icon { width: 76px; height: 76px; margin: 0 auto 16px; border-radius: 50%; display: grid; place-items: center; font-size: 34px; }
  .icon.off { background: #FFF1E3; box-shadow: 0 0 0 8px #FFF8F1; }
  .icon.on { background: #E3F6EC; box-shadow: 0 0 0 8px #F2FBF6; }
  h1 { font-size: 23px; line-height: 1.25; margin: 0 0 8px; }
  .lead { color: #5E5E73; line-height: 1.6; margin: 0 0 20px; font-size: 15px; }
  .lead b { color: #1B1B2F; }
  .list { text-align: left; background: #FFF9F3; border: 1px solid #F6E3CF; border-radius: 16px; padding: 14px 16px; margin: 0 0 22px; }
  .list p { margin: 0 0 6px; font-size: 12px; font-weight: 800; letter-spacing: .8px; text-transform: uppercase; color: #9A8F86; }
  .list div { display: flex; gap: 10px; align-items: flex-start; font-size: 14px; line-height: 1.5; color: #3F3F55; padding: 5px 0; }
  .list i { font-style: normal; width: 22px; flex: none; text-align: center; }
  .btn { display: block; width: 100%; border: 0; border-radius: 14px; padding: 14px 18px; font: inherit; font-size: 15.5px; font-weight: 800; cursor: pointer; text-decoration: none; text-align: center; }
  .btn.primary { color: #fff; background: linear-gradient(135deg, #F07B1F, #C2410C); box-shadow: 0 6px 18px rgba(194, 65, 12, .28); }
  .btn.soft { color: #B9470A; background: #FFF1E4; margin-top: 10px; }
  .btn:active { transform: scale(.99); }
  .note { margin: 14px 0 0; font-size: 12.5px; color: #9A8F86; line-height: 1.5; }
  .foot { text-align: center; margin: 18px 0 0; font-size: 12.5px; color: #9A8F86; }
  .foot a { color: #C2410C; font-weight: 700; text-decoration: none; }
  .motto { display: block; margin-top: 6px; font-size: 11.5px; font-weight: 800; letter-spacing: 1.6px; color: #C2410C; }
</style>
</head>
<body>
<div class="wrap">
  <div class="card">
    <div class="head">
      <img src="https://abvpconnect.org/abvp-emblem-r.png?v=3" alt="ABVP">
      <div><b>ABVP Connect</b><span>Akhil Bharatiya Vidyarthi Parishad</span></div>
    </div>
    <div class="body">
      @if ($on)
        <div class="icon on" aria-hidden="true">✅</div>
        <h1>You're subscribed again</h1>
        <p class="lead">We'll email <b>{{ $email }}</b> about events, campaigns and news from ABVP Connect.</p>
        <a class="btn primary" href="https://abvpconnect.org">Open ABVP Connect →</a>
        <p class="note">You can switch “Email me updates” off any time in Settings, or with the link at the bottom of any email.</p>
      @else
        <div class="icon off" aria-hidden="true">📭</div>
        <h1>You're unsubscribed</h1>
        <p class="lead">We won't send news and event updates to <b>{{ $email }}</b> any more.</p>
        <div class="list">
          <p>You will still get</p>
          <div><i>🔐</i><span>Codes you ask for, like password reset and sign-in codes.</span></div>
          <div><i>✉️</i><span>Personal messages sent to you by ABVP Connect admins.</span></div>
          <div><i>🔔</i><span>App notifications, which you control in the app.</span></div>
        </div>
        <form method="post" action="{{ $resubscribeUrl }}">
          <p class="note" style="margin:0 0 10px;">Changed your mind?</p>
          <button class="btn primary" type="submit">Subscribe again</button>
        </form>
        <a class="btn soft" href="https://abvpconnect.org">Open ABVP Connect</a>
      @endif
    </div>
  </div>
  <p class="foot"><a href="https://abvpconnect.org">abvpconnect.org</a><span class="motto">GYAN · SHEEL · EKTA</span></p>
</div>
</body>
</html>
