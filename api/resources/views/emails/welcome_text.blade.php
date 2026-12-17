Welcome to ABVP Connect!

Namaste {{ $name }},

Your account is ready. You are now part of a nationwide family of karyakartas across Bharat.

@if ($memberId)Member ID: {{ $memberId }}
@endif
@if ($username)Username: {{ '@'.$username }}
@endif
Your profile: {{ $openUrl }}

Explore ABVP Connect:
@foreach ($features as $f)
- {{ $f['title'] }}: {{ $f['text'] }}
@endforeach

Open ABVP Connect: {{ $openUrl }}
(Opens in the app if it is installed, otherwise on abvpconnect.org.)
@if ($android)Google Play: {{ $android }}
@endif
@if ($ios)App Store: {{ $ios }}
@endif

Thank you for joining us. Let's connect and grow together!

--
{{ $reason }}
Unsubscribe: {{ $unsubscribeUrl }}
ABVP Connect · abvpconnect.org
