<?php

namespace App\Http\Middleware;

use App\Services\AdminTwoStep;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

/** Admin routes: while two-step sign-in is on, a token signed in without the second code cannot use them. */
class AdminTwoStepGate
{
    public function handle(Request $request, Closure $next): Response
    {
        $user = $request->user();
        if ($user && AdminTwoStep::enabled() && ! $user->tokenCan(AdminTwoStep::ABILITY)) {
            return response()->json([
                'success' => false,
                'error' => ['code' => 'TWO_STEP_REQUIRED', 'message' => 'Two-step sign-in is on. Sign out and sign in to the admin panel again with the code.'],
                'meta' => ['request_id' => $request->attributes->get('request_id')],
            ], 403);
        }

        return $next($request);
    }
}
