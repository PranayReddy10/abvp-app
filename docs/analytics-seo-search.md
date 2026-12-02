# Google Analytics, Search Console, SEO and search

Everything is built in. What is left needs **your Google account**: create the properties below and paste the IDs where shown. No code change or rebuild is needed for the website; the app needs one build with the Firebase values.

---

## 1. Google Analytics for the website (5 minutes)

1. Open <https://analytics.google.com> → **Admin** → **Create** → **Property**. Name: `ABVP Connect`, time zone India, currency INR.
2. **Data streams** → **Add stream** → **Web** → URL `https://abvpconnect.org`, name `Website`.
3. Copy the **Measurement ID** (it looks like `G-ABC123XYZ`).
4. Admin panel → **Settings** → **Website – analytics and Google** → paste it → **Save**.

That is all. The website loads Google Analytics on the next page view. You will see visitors under **Reports → Realtime** within a minute.

What is sent:
- a page view for every page (the website is a single-page app, so each page change is counted correctly);
- these actions: `sign_up`, `login` (password, SMS code or Google), `delegate_register`, `post_create`, `help_request` (chat or ticket), `search` (only that a search happened – never the words typed).

No names, mobile numbers, emails or messages are ever sent. To switch analytics off, clear the ID and save.

## 2. Google Search Console – get the site on Google (10 minutes)

1. Open <https://search.google.com/search-console> → **Add property**.
2. Choose **Domain** and type `abvpconnect.org` (covers www, api and admin too).
3. Google shows a **TXT record**. In Hostinger: **Domains → abvpconnect.org → DNS / Nameservers → Add record** → type `TXT`, name `@`, value = what Google gave → save. Back in Search Console press **Verify** (DNS can take a few minutes to an hour).
   - Prefer the “URL prefix” method instead? Choose **HTML tag**, copy the tag and paste it into Admin → Settings → Website → *Google Search Console verification*, save, then press Verify.
4. In Search Console → **Sitemaps** → add `https://abvpconnect.org/sitemap.xml` → **Submit**.
5. Optional, for Bing and other engines: <https://www.bing.com/webmasters> → *Import from Google Search Console* (or paste the `msvalidate.01` code in the same Settings card).

Google usually starts showing the site within a few days. Search for `site:abvpconnect.org` to check.

## 3. Firebase – real analytics for the app and the website (15 minutes, no new app build)

1. <https://console.firebase.google.com> → **Add project** → name `ABVP Connect` → **enable Google Analytics** → choose or create the Analytics account.
2. **Add app → Android**: package name `com.abvp.connect`, nickname `ABVP Connect` → **Register** → **Download google-services.json**. (Skip the "add SDK" steps – the app already has it.)
3. *(iPhone, optional)* **Add app → iOS**: bundle ID `com.abvp.connect` → download **GoogleService-Info.plist**.
4. **Add app → Web**: nickname `abvpconnect.org` → Register. In the config shown, copy **measurementId** (`G-…`).
5. Admin panel → **Settings → Website – analytics and Google**:
   - paste the `G-…` into **Google Analytics Measurement ID** (website);
   - open `google-services.json` in Notepad, copy everything, paste it into the **App analytics (Firebase)** box – the fields fill in by themselves (do the same with the `.plist` for iPhone);
   - **Save**. Both pills turn green: *Website analytics on* · *App analytics on*.
6. Done. The website sends data from the next page view; the app from its next start (it reads the values from the server and remembers them). See them in Firebase → **Analytics → Dashboard / Realtime**, or in Google Analytics.

The values are public client settings (they are inside every copy of an app anyway); keep the Firebase account itself secure.
You can also bake the values into a build with `--dart-define=FIREBASE_API_KEY=… FIREBASE_PROJECT_ID=… FIREBASE_SENDER_ID=… FIREBASE_ANDROID_APP_ID=… FIREBASE_IOS_APP_ID=…`; build values win over the admin panel.

What the app sends: screen views (Home, Community, Me, Guide and each section, Delegate form, Volunteer, Help, Edit profile, Search), app opens, and the actions `login`, `sign_up`, `delegate_register`, `post_create`, `help_request`, `search` – never names, numbers, messages or search words.

Play Store: in *App content → Data safety* declare **App activity – App interactions** and **Device or other IDs**, collected for **Analytics**, not shared.

## 4. SEO – what is already done on the website

- Title, description, keywords, canonical link and language tags on every page; each page sets its own title and description.
- Share previews (WhatsApp, Facebook, X, Telegram, LinkedIn) with a 1200×630 image: `og-image.jpg`.
- Structured data for Google: Organization, WebSite with a search box, the mobile app, and an **Event** for the conference and each event page (dates, venue, organiser) so Google can show it as an event.
- `robots.txt` (personal pages such as My space, sign-in and the delegate form are kept out of Google) and `sitemap.xml`, rebuilt on every build with all published events.
- Sign-in-only pages (guide, volunteer, My space) are marked *noindex*.
- The admin panel and the API tell search engines not to index them.
- `site.webmanifest`, icons and theme colour, so the site can be added to a phone's home screen.

## 5. Search inside the website and the app

- Website: the 🔍 button in the menu (or `abvpconnect.org/search?q=…`).
- App: the 🔍 button at the top of Home, next to the bell. Works in English, Hindi and Telugu.

What each person can find:

| Who | Results |
|---|---|
| Anyone | Upcoming published events |
| Signed in | + volunteers of the conference team (with call), members, community posts they can already see |
| Delegates (form filled) | + places in the conference guide: stays, food halls, transport desks, sessions, exhibition, emergency… |

Server: `GET /api/v1/search?q=…` (2–60 characters). Admin setting: `GET/PUT /api/v1/admin/settings/website` (super admins). Public: `GET /api/v1/site`.

## Shared post links (link previews)

When someone shares a post (`https://abvpconnect.org/community/post/123`) in WhatsApp, Facebook, X, LinkedIn or Telegram, the preview card shows the author, the post text and its first photo (or the YouTube thumbnail).

- `.htaccess` sends `/community/post/<id>` to `share.php`. That page fills the post's title, description, image, canonical link and `SocialMediaPosting` structured data into the normal website page. Crawlers read those tags; people get the normal website.
- The details come from `GET /api/v1/share/posts/<id>` and the photo from `GET /api/v1/share/posts/<id>/image`. These need no sign-in.
- Only **live posts meant for all members** show their content. District or Vibhag posts, hidden, not-approved or waiting posts, and deleted posts show a plain "A post on ABVP Connect" card marked `noindex`.
- To test a link: paste it into https://developers.facebook.com/tools/debug/ (press "Scrape again" after changes). WhatsApp caches previews for a while, so a link shared before an update can keep its old card.
- If PHP cannot reach the API (both on the same server), the normal page is served, with the default card.

## Public profiles and posts (Instagram-style)

- **Profile page** `abvpconnect.org/people/<member ID>`: photo, name, blue tick, member ID, district, current responsibilities, bio, counts, and posts as a 3-column grid (or a list). Same layout in the app.
- **Without signing in** anyone with the link sees the public profile and public posts. Signing in adds Follow, Call / WhatsApp, college, Vibhags, email and replies.
- **Never shown publicly:** phone number, email, date of birth, college, replies, who liked, district-only / Vibhag / hidden / waiting posts.
- **Members choose:** Edit profile → "Public profile" (on by default). Off = the profile and its link card are only for signed-in people; their posts for all members still show their name but no photo or profile link.
- **API (no sign-in):** `GET /public/members/<id>`, `/public/members/<id>/posts`, `/public/posts/<id>`, `/public/sitemap`; previews `GET /share/members/<id>` (+ `/photo`).
- **SEO:** `/people/<id>` links get their own title, description, photo and `ProfilePage` structured data through `share.php`. `sitemap.xml` is an index of `sitemap-pages.xml` (site pages and events, made at build) and `sitemap-community.xml` (every public profile and post, made live by `sitemap-community.php`). Submit only `sitemap.xml` in Google Search Console → Sitemaps.

## Sitemap and indexing (updated)

- `sitemap.xml` → `sitemap-pages.xml` (site pages, at build) + `sitemap-community.xml` (live on every request: **every public profile**, every public post with its photo as an image entry, and published events). Nothing to regenerate by hand.
- **Admin → Settings → Search engines (SEO)** shows how many pages, events, profiles and posts are listed and has **Update & notify search engines**: it sends every link to IndexNow (Bing, Yandex, Seznam, Naver…). New public posts, approvals and public profiles are sent automatically after they are saved.
- IndexNow proves ownership with `https://abvpconnect.org/<key>.txt` (served by `indexnow.php`; the key is made once and kept in settings).
- Google does not take pings any more: add `sitemap.xml` once in Search Console → Sitemaps and Google re-reads it by itself. Do the same in Bing Webmaster Tools.
- Event links (`/events/<id>`) now get their own title, description, cover image and `Event` structured data in the page itself (dates, venue, organiser) – eligible for Google's event results.
