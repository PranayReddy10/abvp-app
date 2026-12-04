# Google sign-in – how it works and how to switch it on

## How it works

1. **First time.** The person taps **Continue with Google** (website, admin panel or app). Google confirms who they are and sends a signed *ID token* to our server, which checks it with Google (`/auth/google`).
2. **Link a mobile number once – no password.** The person enters their mobile number. With SMS codes on, they confirm it with the code. With codes off, the number alone is enough for a new account. **No password is ever asked** – they always sign in with Google.
   - If the number **already has an account**, that account's password is asked once, only to link Google to it (so nobody can take over someone else's account by typing their number). An existing account without a password signs in with an SMS code once instead.
3. **Complete the profile.** The account starts with the name and email from Google. Anything still missing – **name, gender, area (state → district)** – is asked once on a *Complete your profile* screen before the app or website opens. (The same screen appears for any account that is missing these, however it signed up.)
4. **Every later time.** Continue with Google signs straight in – no code, no form.

One Google account can be linked to only one mobile number. Blocked accounts and blocked IP addresses cannot sign in with Google either, and every Google sign-in appears in Activity & security.

## Switch it on (10 minutes, no rebuild)

1. <https://console.cloud.google.com> → pick a project (the Firebase project is fine).
2. **APIs & Services → OAuth consent screen**: External · app name *ABVP Connect* · support email · authorised domain `abvpconnect.org` · **Publish app**.
3. **Credentials → Create credentials → OAuth client ID → Web application**
   - Authorised JavaScript origins: `https://abvpconnect.org`, `https://admin.abvpconnect.org`
   - Copy the **client ID** (`…apps.googleusercontent.com`).
4. **Create OAuth client ID → Android**: package `com.abvp.connect`, SHA-1 of the **app signing key** (Play Console → Setup → App signing). Make a second Android client with your **upload key** SHA-1 for test builds (`keytool -list -v -keystore ~/abvp-upload-keystore.jks -alias upload`). Nothing from these is pasted anywhere – Google matches the app by package and SHA-1.
5. *(iPhone only)* **Create OAuth client ID → iOS**: bundle `com.abvp.connect`. Copy its client ID.
6. Admin panel → **Settings → Google sign-in** → paste the **Web client ID** (and the iPhone one) → **Save**.

The website, the admin panel and the app read the IDs from the server, so the button appears right away – no new build.
(The older `.env` value `GOOGLE_CLIENT_IDS` and build values still work as a fallback.)

## Where each piece is used

| Client | Used by | Where it goes |
|---|---|---|
| Web application | website, admin panel, and the Android app (as the "server client ID") | Admin → Settings → Google sign-in |
| Android (package + SHA-1) | lets the Android app ask Google for a token | only in Google Cloud Console |
| iOS | iPhone app | Admin → Settings → Google sign-in |

## Android: "Continue with Google" opens and then closes (nothing happens)

Google refuses the sign-in because it does not recognise **this copy** of the app. On Android this comes back as
"[16] Account reauth failed"; the app now shows *"Google sign-in is not set up for this app yet"* instead of closing silently.

Fix in **Google Cloud Console → APIs & Services → Credentials** (same project as the Web client ID used on the website):

1. **+ Create credentials → OAuth client ID → Android**, package name `com.abvp.connect`, and the **SHA-1 of the key that signed the app on the phone**. You need one Android client per key:
   - **Installed from Google Play** (internal / closed / production testing): Play Console → your app → **Test and release → App integrity → App signing key certificate** → copy *SHA-1*.
   - **APK built with your upload keystore and sent directly**: `keytool -list -v -keystore ~/abvp-upload-keystore.jks -alias upload` → *SHA1*. (Play Console shows it too, as *Upload key certificate*.)
   - **Debug build from Android Studio / `flutter run`**: `keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android` → *SHA1*.
2. The **OAuth consent screen** must be *In production*, or the person's Gmail must be in **Test users**.
3. Admin → Settings → Google sign-in: the **Web client ID** must be filled (the app sends it to Google as the server client ID; the website uses the same one, which is why the website already works).
4. Wait 5–10 minutes, then on the phone: Settings → Apps → ABVP Connect → **Clear storage**, open the app and try again. No new app build is needed.
