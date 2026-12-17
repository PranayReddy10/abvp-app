Namaste{{ $name ? ' '.$name : '' }},

@if (! empty($heading)){{ $heading }}

@endif
{!! $plain !!}
@if (! empty($buttonUrl))

{{ $buttonLabel ?: 'Open' }}: {{ $buttonUrl }}
@endif

--
{{ $reason }}
@if (! empty($unsubscribeUrl))
Unsubscribe: {{ $unsubscribeUrl }}
@endif
ABVP Connect · abvpconnect.org
