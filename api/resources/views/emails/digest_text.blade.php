Namaste{{ $name ? ' '.$name : '' }},

Here is what happened in {{ $prant }} this week.
@if (count($circulars))

NEW CIRCULARS
@foreach ($circulars as $c)
- {{ $c['title'] }} ({{ $c['date'] }})
@endforeach
@endif
@if (count($posts))

TOP POSTS
@foreach ($posts as $p)
- {{ $p['author'] }}: {{ $p['text'] }}
  {{ $p['url'] }}
@endforeach
@endif

Open ABVP Connect: https://abvpconnect.org/app

--
You get this weekly summary because "Email me updates" is on in your ABVP Connect profile.
Unsubscribe: {{ $unsubscribeUrl }}
ABVP Connect · abvpconnect.org
