# Google Play launch kit – ABVP Connect

Everything needed to publish the app, in the order Play Console asks for it. Copy the text as it is.
Graphics are in `graphics/`. Package name: **`com.abvp.connect`**.

| Public page (Play asks for these links) | URL |
|---|---|
| Privacy policy | https://abvpconnect.org/privacy |
| Delete account (web) | https://abvpconnect.org/delete-account |
| Terms of use | https://abvpconnect.org/terms |
| Child safety standards | https://abvpconnect.org/child-safety |
| Website | https://abvpconnect.org |
| Contact email | support@abvpconnect.org *(create this mailbox in Hostinger → Emails first, or change it in `source/web/src/pages/Legal.tsx` and here)* |

> The pages go live after `git pull` on the server. Open each link once to check before you submit.
> The legal pages are a careful draft written for this app. Ask someone in the organisation to read them once.

---

## 0. Before you start

1. **Play Console account** – https://play.google.com/console → sign up (one-time US$25).
   - Choose **Organization** if ABVP will publish (needs a D-U-N-S number, free from Dun & Bradstreet, takes a few days).
   - A **Personal** account created after Nov 2023 must run a **closed test with at least 12 testers for 14 days** before production. Organization accounts skip this.
2. **Upload key (once, keep it safe forever)** – on your computer:
   ```
   keytool -genkey -v -keystore ~/abvp-upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   ```
   Copy `mobile/android/key.properties.example` to `mobile/android/key.properties` and fill in the passwords and the full path of the `.jks` file. **Never commit or share these files.** Back up the `.jks` and passwords – without them you cannot update the app.
3. **Google sign-in** – Google Cloud Console → APIs & Services → Credentials → *Create OAuth client ID → Android*, package `com.abvp.connect`, SHA-1 of the **app signing key** (Play Console → Setup → App signing, after the first upload) and of your upload key. Skip if you do not use Google sign-in in the app.
4. **Build the release** (from the `mobile` branch):
   ```
   flutter build appbundle --release --dart-define=API_URL=https://api.abvpconnect.org/api/v1
   ```
   Add the `--dart-define=FIREBASE_…` values from `docs/analytics-seo-search.md` if you set up analytics, and `--dart-define=GOOGLE_SERVER_CLIENT_ID=…` if the app uses Google sign-in.
   The file to upload: `build/app/outputs/bundle/release/app-release.aab`.
   For each update raise the version in `pubspec.yaml` (`version: 1.0.1+2` – the number after `+` must always go up).

---

## 1. Create app

| Field | Answer |
|---|---|
| App name | ABVP Connect |
| Default language | English (India) – en-IN |
| App or game | App |
| Free or paid | Free |
| Declarations | Tick Developer Program Policies and US export laws |

---

## 2. Store listing (Grow → Store presence → Main store listing)

**App name** (30): `ABVP Connect`

**Short description** (80):
```
Delegate registration, conference guide, volunteers and help desk for ABVP.
```

**Full description** (4000):
```
ABVP Connect is the official app of Akhil Bharatiya Vidyarthi Parishad for members, delegates and volunteers of the Rashtriya Adhiveshan (national conference) and other ABVP events.

ONE APP FOR EVERY KARYAKARTA
• Sign up in a minute with your mobile number – everyone who joins gets a member ID.
• Home shows your details, a live countdown to the conference, and two big buttons: Delegate and Volunteer.

REGISTER AS A DELEGATE
• One simple form: your details, prant, responsibility, arrival and departure, and how you are travelling.
• Edit it any time from the guide.

THE COMPLETE CONFERENCE GUIDE
• Accommodation for your prant, transport desks at stations and the airport, food halls, sessions, offices, exhibition, campus facilities and nearby places.
• A real person to call for every place – Call and WhatsApp in one tap.
• Gallery with photos and videos from every day.

VOLUNTEERS – THE CONFERENCE TEAM
• Every ghat, department and volunteer, with their role.
• Team chat and announcements for your department.
• Verified members carry the blue tick.

HELP AND EMERGENCY
• Emergency numbers (108, 112, 181) and the emergency lead of every hall.
• Chat with the help desk or raise a ticket – replies come back in the app.

COMMUNITY
• Share the work of your unit with posts and photos, follow karyakartas, like and comment.
• Report anything that breaks the rules; admins can review posts before they appear.

SEARCH AND LANGUAGES
• One search for guide places, volunteers, members, events and posts.
• The whole app works in English, हिन्दी and తెలుగు.

PRIVACY
• No ads. Your data is never sold. Location is shared only when you turn it on during an event.
• Delete your account any time from Me → Delete my account.

ज्ञान · शील · एकता
```

**Graphics** (`graphics/`):

| Item | File |
|---|---|
| App icon 512×512 | `icon-512.png` |
| Feature graphic 1024×500 | `feature-graphic-1024x500.png` |
| Phone screenshots (2–8, 1080×1920) | `screenshots/01-home.png` … `08-telugu.png` |

The screenshots use sample data. Retake them from the live app later if you like (any 9:16 image, at least 1080 px wide).

**Category**: Events · **Tags**: Events, Community, Social, Education
**Contact details**: email support@abvpconnect.org · website https://abvpconnect.org · phone optional (the helpline)

### Hindi and Telugu listings (optional – *Add translations*)
- **hi-IN** short: `ABVP के लिए प्रतिनिधि पंजीकरण, अधिवेशन मार्गदर्शिका, स्वयंसेवक और सहायता।`
- **te-IN** short: `ABVP కోసం ప్రతినిధి నమోదు, సమావేశ మార్గదర్శి, స్వచ్ఛంద సేవకులు, సహాయం.`
- Full description: use the English text (Play shows it when no translation is given).

---

## 3. App content (Policy → App content)

### Privacy policy
`https://abvpconnect.org/privacy`

### App access → *All or some functionality is restricted*
Reviewers need an account. On the **live** admin panel: Members → **+ Add member** → name `Play Review`, a spare mobile number, a password, Approve ✓. Then in the app sign in once and fill the delegate form so the guide opens. Give Play:
```
Name: Play review account
Username: <the 10-digit mobile number>
Password: <the password>
Instructions: Open the app, choose Password, enter the mobile number and password. The Delegate tile opens the conference guide; Volunteer opens the conference team; Me has Delete my account.
```
Delete this account after review if you wish (Admin → Members).

### Ads
**No**, the app does not contain ads.

### Content rating (IARC questionnaire)
- Email: support@abvpconnect.org · Category: **All other app types** (social / communication)
- Violence, fear, sexuality, language, controlled substances, gambling: **No** to all
- Does the app allow users to interact or exchange content? **Yes**
- Share user-generated content (posts, photos): **Yes** · Users can communicate with each other (chat): **Yes**
- Shares the user's physical location with other users: **Yes** – only with the event team, when the user turns on sharing
- Allows purchase of digital goods: **No**
- Is it a web browser or search engine? **No**
Expected rating: **Teen / 12+** (because of user interaction).

### Target audience and content
- Age groups: **16–17** and **18 and over** (not designed for children)
- Appeals to children? **No**

### News app: **No** · COVID-19 contact tracing: **No** · Government app: **No** (ABVP is a student organisation) · Financial features: **None** · Health: **No**

### Data safety
**Overview answers**
| Question | Answer |
|---|---|
| Does your app collect or share user data? | Yes |
| Is all data encrypted in transit? | Yes |
| Do you provide a way to request deletion? | Yes – in the app and at https://abvpconnect.org/delete-account |
| Shared with third parties? | **No** for every type (hosting, SMS and Google Analytics act as our service providers, which Play does not count as sharing) |

**Data types collected** (Processed ephemerally: No for all)
| Data type | Collected | Required? | Purposes |
|---|---|---|---|
| Personal info → Name | Yes | Required | App functionality, Account management |
| Personal info → Email address | Yes | Optional | Account management |
| Personal info → Phone number | Yes | Required | App functionality, Account management, Fraud prevention/security |
| Personal info → User IDs (member ID) | Yes | Required | App functionality, Account management |
| Personal info → Other info (gender, date of birth, area, college, responsibility) | Yes | Gender & area required, rest optional | App functionality |
| Location → Approximate location | Yes | Required (from the sign-in IP address) | App functionality, Fraud prevention/security |
| Location → Precise location | Yes | Optional | App functionality |
| Messages → Other in-app messages (team chat, help desk) | Yes | Optional | App functionality |
| Photos and videos → Photos | Yes | Optional | App functionality |
| App activity → App interactions | Yes | Required | Analytics, Fraud prevention/security (sign-in history) |
| App activity → Other user-generated content (posts, comments) | Yes | Optional | App functionality |
| Device or other IDs | Yes *(only if Firebase analytics is switched on)* | Required | Analytics |

Not collected: financial info, health, contacts, calendar, files, audio, web history, installed apps, crash logs.
If you do **not** turn on Firebase analytics, untick *App interactions → Analytics* and *Device or other IDs*.

### Account deletion
- Can users create an account? **Yes**
- Delete account URL: `https://abvpconnect.org/delete-account`
- In-app: Me → Delete my account. What is deleted / kept is listed on that page.

### Child safety standards (required for social / community apps)
- Standards URL: `https://abvpconnect.org/child-safety`
- In-app reporting: **Yes** (Report on every post)
- Child safety point of contact: name of a responsible office-bearer, email support@abvpconnect.org
- Complies with child safety laws (POCSO, reporting to authorities): **Yes**

### Permissions
The app asks only for **location while in use** (live location sharing with the event team, nearest help desk) and lets the user pick photos. No background location, SMS, contacts or call-log permissions → no special declaration forms.

---

## 4. Release

1. **Testing → Closed testing** (personal accounts: 12+ testers for 14 days) *or* go straight to **Production** (organization accounts).
2. Countries: **India** (add others if needed).
3. Upload `app-release.aab`. Accept **Play App Signing**.
4. Release name: `1.0.0` · Release notes:
   ```
   <en-IN>
   First release of ABVP Connect: delegate registration, the conference guide, volunteers, help and emergency, community, search, and English, Hindi and Telugu.
   </en-IN>
   ```
5. **Send for review.** The first review usually takes a few days.

## 5. After approval
- Add the Play Store link to the website (home page and footer) – tell Claude and it will add the button.
- Each update: raise `version` in `pubspec.yaml`, build, upload a new release with notes.
- Watch *Quality → Android vitals* for crashes and *Policy status* for any warnings.

## Checklist
- [ ] support@abvpconnect.org mailbox created
- [ ] Server updated (`git pull`, `php artisan migrate --force`, `php artisan optimize`); all four legal pages open
- [ ] Upload keystore created and backed up; `key.properties` filled
- [ ] Release `.aab` built with the live API URL
- [ ] Review account created on the live server and delegate form filled
- [ ] Store listing text and graphics uploaded
- [ ] App content: privacy, app access, ads, rating, audience, data safety, account deletion, child safety
- [ ] Google sign-in Android client for `com.abvp.connect` (if used)
- [ ] Release sent for review
