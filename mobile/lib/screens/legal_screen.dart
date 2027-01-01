import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../theme.dart';

/// Privacy policy and terms, shown inside the app. Opening abvpconnect.org/privacy in a
/// browser does not work from the app: those links open ABVP Connect itself.
/// Keep this text the same as source/web/src/pages/Legal.tsx on the website.
enum LegalDoc { privacy, terms }

const _contact = 'support@abvpconnect.org';
const _updated = '18 December 2026';

void openLegal(BuildContext context, LegalDoc doc) => Navigator.push(
  context,
  MaterialPageRoute(builder: (_) => LegalScreen(doc: doc)),
);

class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key, required this.doc});
  final LegalDoc doc;

  @override
  Widget build(BuildContext context) {
    final privacy = doc == LegalDoc.privacy;
    final blocks = privacy ? _privacy : _terms;
    return Scaffold(
      appBar: AppBar(
        title: Text(privacy ? t('Privacy policy') : t('Terms of use')),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text(
              'ABVP CONNECT',
              style: const TextStyle(
                fontSize: AppText.label,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w800,
                color: AppColors.saffron,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              privacy ? 'Privacy Policy' : 'Terms of Use',
              style: const TextStyle(
                fontSize: AppText.large,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Last updated $_updated',
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            for (final b in blocks) _Block(b),
            const Divider(height: 40),
            Text.rich(
              TextSpan(
                style: const TextStyle(color: AppColors.muted, height: 1.5),
                children: [
                  const TextSpan(text: 'Questions? Write to '),
                  WidgetSpan(
                    alignment: PlaceholderAlignment.baseline,
                    baseline: TextBaseline.alphabetic,
                    child: GestureDetector(
                      onTap: () => launchUrl(Uri.parse('mailto:$_contact')),
                      child: const Text(
                        _contact,
                        style: TextStyle(
                          color: AppColors.saffron,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                  const TextSpan(text: '.'),
                ],
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                  builder: (_) => LegalScreen(
                    doc: privacy ? LegalDoc.terms : LegalDoc.privacy,
                  ),
                ),
              ),
              icon: Icon(
                privacy
                    ? Icons.description_outlined
                    : Icons.privacy_tip_outlined,
              ),
              label: Text(privacy ? t('Terms of use') : t('Privacy policy')),
            ),
          ],
        ),
      ),
    );
  }
}

/// One line of the document: "# " heading, "## " sub-heading, "- " bullet, else a paragraph.
/// Text between ** is bold.
class _Block extends StatelessWidget {
  const _Block(this.text);
  final String text;

  static List<TextSpan> _spans(String s) {
    final parts = s.split('**');
    return [
      for (var i = 0; i < parts.length; i++)
        TextSpan(
          text: parts[i],
          style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    const body = TextStyle(
      fontSize: AppText.body,
      height: 1.5,
      color: AppColors.ink,
    );
    if (text.startsWith('# ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 6),
        child: Text(
          text.substring(2),
          style: const TextStyle(
            fontSize: AppText.title,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
    }
    if (text.startsWith('## ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(
          text.substring(3),
          style: const TextStyle(
            fontSize: AppText.body,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }
    if (text.startsWith('- ')) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 9, right: 10, left: 2),
              child: CircleAvatar(
                radius: 2.5,
                backgroundColor: AppColors.saffron,
              ),
            ),
            Expanded(
              child: Text.rich(
                TextSpan(style: body, children: _spans(text.substring(2))),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Text.rich(TextSpan(style: body, children: _spans(text))),
    );
  }
}

const _privacy = <String>[
  'ABVP Connect (the website abvpconnect.org and the ABVP Connect app for Android and iPhone) is run by Akhil Bharatiya Vidyarthi Parishad (“ABVP”, “we”). This policy explains what information we collect, why, who can see it, and how you can delete it. We follow the Digital Personal Data Protection Act, 2023 (India).',
  '# 1. What we collect',
  '## Information you give us',
  '- **Account:** your name, mobile number and/or email address, password (stored only as a secure hash), gender and your area (state and, where your state has them, district).',
  '- **Profile (optional):** photo, username, date of birth, college or institution, course, occupation, a short bio, skills and languages, your Instagram and Facebook usernames, and your ABVP journey (when you joined, responsibilities you held and what you do now).',
  '- **Conference forms:** the delegate form (first name, surname, mobile, email, gender, prant, responsibility, arrival date, time and place) and the return travel form (return date and time, how and from where you travel back, and whether you need a drop).',
  '- **What you post:** community posts, photos, videos, comments, likes, reposts, people you tag and who you follow; messages in team chats; help-desk chats and tickets.',
  '- **Google or Apple sign-in (optional):** if you choose it, the name, email address and account ID that Google or Apple shares with us. With Apple you can hide your email; we then receive a private relay address from Apple.',
  '## Information collected when you use the app',
  '- **Location – only when you turn it on.** During an event you can choose to share your live location with the event team (for example for pickup) or to find the nearest help desk. It is used only for that, stops when you stop sharing or when the time you chose ends, and is never collected in the background.',
  '- **Camera, photos and videos – only when you use them:** to choose a photo or video for your profile or a post, or to scan a member or check-in QR code. Scanned codes are not stored as images.',
  '- **Notifications:** a notification token for your device (from Google Firebase or Apple) so we can send you alerts you asked for. You can turn notifications off in your phone settings.',
  '- **Usage analytics:** pages and screens opened and the kind of action taken (for example “signed up” or “sent a help request”), with device type and approximate region, through Google Analytics / Firebase. No names, mobile numbers, emails or messages are sent to Google.',
  '- **Advertising information:** see section 3.',
  '- **Security logs:** each sign-in or failed attempt with its time, method, device, IP address and the approximate place worked out from that address (city and network). Admins use it to spot misuse and block addresses that attack accounts; you get an alert when your account is used from a new place. Kept for 180 days.',
  '# 2. Why we use it',
  '- To create and run your account and sign you in, including sending one-time codes by SMS, WhatsApp or email.',
  '- To organise events: delegate registration, stay, transport, return travel, food, volunteers and the help desk.',
  '- To run the members community (posts, comments, follows, tags, reels and live streams) and team chats.',
  '- To let admins verify members (the blue tick) and keep the community safe (reports and moderation).',
  '- To send you emails: a welcome email, and member updates and announcements. Member updates are switched on for new accounts; switch them off any time in Settings or with the unsubscribe link in every email. Emails about your account (codes, password reset, security alerts) are always sent.',
  '- To show advertisements that help pay for running ABVP Connect (see section 3).',
  '- To improve the app using anonymous usage statistics.',
  'We do not sell your information.',
  '# 3. Advertising',
  '- The community feed and reels show some advertisements, always marked **Sponsored**. Some are placed by ABVP itself; others come from **Google AdMob** and its partners **Meta Audience Network** and **AppLovin**.',
  '- We never give advertisers your name, mobile number, email, posts or messages.',
  '- To choose, show and count ads, these ad companies may collect your device’s advertising ID (Android), the type of device and app version, your IP address and approximate location from it, and which ads you see or tap. They use it under their own privacy policies: Google (policies.google.com/privacy), Meta (facebook.com/privacy/policy) and AppLovin (applovin.com/privacy).',
  '- On iPhone we do not ask to track you across other apps, so your advertising identifier is not shared.',
  '- On Android you can reset or delete your advertising ID, or turn off personalised ads, in **Settings → Google → Ads** (or **Settings → Privacy → Ads**).',
  '- For the ads ABVP places itself, we count how many times each ad is shown and tapped, without linking that to you.',
  '# 4. Who can see your information',
  '- **Anyone on the internet** can see your public profile page and your approved community posts on abvpconnect.org: your name, photo, username, member ID, area, blue tick, bio, Instagram and Facebook links, ABVP journey summary and posts. Profiles and posts with content can appear in search engines such as Google. Your mobile number, email, date of birth and forms are never shown there.',
  '- **Other signed-in users** see the same, plus your college or institution (you can hide it in **Edit profile → Privacy**). Volunteers on the conference team show their mobile number to signed-in users so delegates can call them.',
  '- **ABVP office-bearers and admins** for your area see your account details and conference forms to organise events and verify members.',
  '- **Service providers** who work for us: our web hosting and file storage (Hostinger and DigitalOcean); the SMS companies that send sign-in codes; Meta (WhatsApp, if codes are sent by WhatsApp); our email sending service (such as Amazon Web Services); Google (sign-in, Firebase analytics and notifications, AdMob ads, and YouTube for live streams and videos); Apple (Sign in with Apple and notifications); Meta Audience Network and AppLovin (ads, see section 3); and ip-api.com, which turns a sign-in IP address into an approximate city (only the IP address is sent). They may use the data only to provide their service.',
  '- **The law:** if a valid legal request requires it.',
  '# 5. How we protect it',
  'All connections use HTTPS encryption. Passwords and sign-in codes are stored as one-way hashes. Photos are served through short-lived signed links. Sign-ins are limited to stop guessing, admins can turn on a second sign-in step, and admin access is limited by role and area. Sign-in tokens expire after a year.',
  '# 6. How long we keep it',
  'We keep your information while your account is open. When you delete your account it is deleted straight away from our live systems; copies in server backups are overwritten in the normal backup cycle. Anonymous counts (for example how many people attended an event) are kept.',
  '# 7. Your choices and rights',
  '- See and correct your details any time in **Settings → Edit profile** (app) or **Home → Edit profile** (website), and choose who sees your mobile, email, institution and date of birth under **Privacy**.',
  '- Turn off location sharing at any time, or never turn it on.',
  '- Switch off member update emails in Settings or with the unsubscribe link in any email.',
  '- Turn off personalised ads in your phone settings (see section 3).',
  '- **Delete your account** in the app (**Settings → Delete my account**) or on the website at abvpconnect.org/delete-account.',
  '- Ask us anything or raise a grievance at $_contact. We reply within 30 days.',
  '# 8. Age',
  'ABVP Connect is for students and members aged 16 and over. If you are under 18, use it with the knowledge of a parent or guardian.',
  '# 9. Changes',
  'If we change this policy we will update the date above and, for important changes, tell you in the app.',
];

const _terms = <String>[
  'By creating an account or using ABVP Connect you agree to these terms.',
  '# 1. Your account',
  '- Give your real name and your own mobile number or email, and keep your password private.',
  '- You are responsible for what is done with your account.',
  '- You must be at least 16 years old.',
  '# 2. What you post',
  '- Post only what you have the right to share. You keep ownership of your posts, photos and videos; you allow us to show them in ABVP Connect and on its public pages.',
  '- Do not post anything that is abusive, hateful, sexual, violent, false or misleading, an advertisement or spam, or that shares someone else’s personal details without permission.',
  '- Tag only people who are in the post; anyone you tag can remove the tag.',
  '- Never post anything that sexually exploits or endangers children. We remove it, close the account and report it to the authorities.',
  '- **There is no tolerance for objectionable content or abusive users.** Anyone breaking these rules loses their posts and, for serious or repeated cases, their account.',
  '- Anyone can report a post, and you can block any member: you will no longer see their posts or comments, and they will not see yours. Unblock them any time in Settings → Blocked members.',
  '- We review reports within 24 hours, remove content that breaks these rules and block the account of whoever posted it. Admins may also require approval before posts appear.',
  '# 3. Events and the conference guide',
  'Event details, stays, transport and contacts are given in good faith and can change. Always follow the instructions of the event team on the day. In an emergency call 108 or 112.',
  '# 4. Advertisements',
  'ABVP Connect shows some advertisements, marked Sponsored, to help pay for running it. Ads from other companies are their responsibility; check any offer before you buy or sign up.',
  '# 5. Our service',
  'We work to keep ABVP Connect available and correct but cannot promise it will always be free of errors or interruptions. We may change or stop features.',
  '# 6. Ending',
  'You can delete your account at any time (see how). We may block accounts that break these terms.',
  '# 7. Law',
  'These terms are governed by the laws of India.',
];
