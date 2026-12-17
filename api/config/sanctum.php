<?php

// Only the settings we change; Sanctum fills in the rest from its own defaults.
return [
    // Sign-in tokens stop working after this many minutes (default one year).
    // Before, tokens never expired, so a stolen or forgotten token worked forever.
    'expiration' => (int) env('SANCTUM_EXPIRATION', 525600),
];
