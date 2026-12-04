# Push notifications and site status

## Push notifications (Firebase Cloud Messaging)
Every in-app notification is also sent as a phone push: announcements, team chat announcements, help desk replies, "you were added to a team", post approved / not approved, new follower, meeting invites, registration decisions, tasks.

Setup (once):
1. Firebase console → the same project as the app (Admin → Settings → Website → App analytics) → ⚙ Project settings → **Service accounts** → **Generate new private key**.
2. Admin → Settings → **Push notifications** → paste the whole JSON file → **Save key**. It is stored encrypted and never shown again.
3. Open the app on your phone (signed in), allow notifications, then press **Send test push to me**.

How it works: after sign-in the app asks to allow notifications and sends its Firebase token to `POST /me/devices`; sign-out removes it. The server signs a Google OAuth token from the service account and calls FCM HTTP v1 after the response is sent (nobody waits). Tokens of uninstalled apps are removed automatically. Android uses the high-importance channel "ABVP Connect alerts". Tapping a push opens the notifications list; while the app is open a banner shows at the top.

## Site status (Maintenance / Coming soon)
Admin → Settings → **Site status**: Live, Maintenance or Coming soon, heading, message, time (India time) and whether it applies to the **website**, the **app**, or both.
- Everyone sees a full page with the message and a live countdown. "Admin sign-in" stays available; signed-in admins use the site/app as normal with a banner. The admin panel is never closed.
- Maintenance with a "back at" time ends by itself at that time. Coming soon stays until set back to Live.
- The app checks again every minute and opens by itself when the status is Live.
