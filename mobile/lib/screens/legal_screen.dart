import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n.dart';
import '../theme.dart';

/// Privacy policy and terms, shown inside the app. Opening abvpconnect.org/privacy in a
/// browser does not work from the app: those links open ABVP Connect itself.
/// Keep this text the same as source/web/src/pages/Legal.tsx on the website.
enum LegalDoc { privacy, terms }

const _contact = 'support@abvpconnect.org';
const _updated = '28 November 2026';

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
                fontSize: 12,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w800,
                color: AppColors.saffron,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              privacy ? 'Privacy Policy' : 'Terms of Use',
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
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
    const body = TextStyle(fontSize: 15, height: 1.5, color: AppColors.ink);
    if (text.startsWith('# ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 22, bottom: 6),
        child: Text(
          text.substring(2),
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
      );
    }
    if (text.startsWith('## ')) {
      return Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(
          text.substring(3),
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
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
  '- **Account:** your name, mobile number, password (stored only as a secure hash), gender and your area (state and district). Email is optional.',
  '- **Profile (optional):** photo, date of birth, college or institution, course, occupation and a short bio.',
  '- **Delegate form for a conference:** first name, surname, mobile, email (optional), gender, prant, responsibility, arrival date, time and place, departure date and how you are travelling (train, bus, flight, own vehicle or other).',
  '- **What you post:** community posts, photos, comments, likes, reposts and who you follow; messages in team chats; help-desk chats and tickets.',
  '- **Google sign-in (optional):** if you choose it, the email address and Google account ID that Google shares with us.',
  '## Information collected when you use the app',
  '- **Location – only when you turn it on.** During an event you can choose to share your live location with the event team (for example for pickup) or to find the nearest help desk. It is used only for that, stops when you stop sharing or when the time you chose ends, and is never collected in the background.',
  '- **Camera and photos – only when you choose a photo** for your profile or a post.',
  '- **Usage analytics:** pages and screens opened and the kind of action taken (for example “signed up” or “sent a help request”), with device type and approximate region, through Google Analytics / Firebase. No names, mobile numbers, emails or messages are sent to Google.',
  '- **Security logs:** each sign-in or failed attempt with its time, method, device, IP address and the approximate place worked out from that address (city and network). Admins use it to spot misuse and block addresses that attack accounts; you get an alert when your account is used from a new place. Kept for 180 days.',
  '# 2. Why we use it',
  '- To create and run your account and sign you in (including sending one-time codes by SMS).',
  '- To organise events: delegate registration, stay, transport, food, volunteers and the help desk.',
  '- To run the members community (posts, comments, follows) and team chats.',
  '- To let admins verify members (the blue tick) and keep the community safe (reports and moderation).',
  '- To improve the app using anonymous usage statistics.',
  'We do not sell your information and we do not show advertisements.',
  '# 3. Who can see your information',
  '- **Other signed-in users** see your name, photo, member ID, area, blue tick and your posts. Volunteers on the conference team show their mobile number to signed-in users so delegates can call them.',
  '- **ABVP office-bearers and admins** for your area see your account details and delegate form to organise events and verify members.',
  '- **Service providers** who work for us: our web hosting and file storage, the SMS company that sends sign-in codes, Google (sign-in and analytics) and an IP-location service that turns a sign-in IP address into an approximate city (only the IP address is sent). They may use the data only to provide their service to us.',
  '- **The law:** if a valid legal request requires it.',
  '# 4. How we protect it',
  'All connections use HTTPS encryption. Passwords are stored as one-way hashes. Photos are served through short-lived signed links. Admin access is limited by role and area.',
  '# 5. How long we keep it',
  'We keep your information while your account is open. When you delete your account it is deleted straight away from our live systems; copies in server backups are overwritten in the normal backup cycle. Anonymous counts (for example how many people attended an event) are kept.',
  '# 6. Your choices and rights',
  '- See and correct your details any time in **Me → Edit profile** (app) or **Home → Edit profile** (website).',
  '- Turn off location sharing at any time, or never turn it on.',
  '- **Delete your account** in the app (**Me → Delete my account**) or on the website at abvpconnect.org/delete-account.',
  '- Ask us anything or raise a grievance at $_contact. We reply within 30 days.',
  '# 7. Age',
  'ABVP Connect is for students and members aged 16 and over. If you are under 18, use it with the knowledge of a parent or guardian.',
  '# 8. Changes',
  'If we change this policy we will update the date above and, for important changes, tell you in the app.',
];

const _terms = <String>[
  'By creating an account or using ABVP Connect you agree to these terms.',
  '# 1. Your account',
  '- Give your real name and your own mobile number, and keep your password private.',
  '- You are responsible for what is done with your account.',
  '- You must be at least 16 years old.',
  '# 2. What you post',
  '- Post only what you have the right to share. You keep ownership of your posts and photos; you allow us to show them in ABVP Connect.',
  '- Do not post anything that is abusive, hateful, sexual, violent, false or misleading, an advertisement or spam, or that shares someone else’s personal details without permission.',
  '- Never post anything that sexually exploits or endangers children. We remove it, close the account and report it to the authorities.',
  '- **There is no tolerance for objectionable content or abusive users.** Anyone breaking these rules loses their posts and, for serious or repeated cases, their account.',
  '- Anyone can report a post, and you can block any member: you will no longer see their posts or comments, and they will not see yours. Unblock them any time in Settings → Blocked members.',
  '- We review reports within 24 hours, remove content that breaks these rules and block the account of whoever posted it. Admins may also require approval before posts appear.',
  '# 3. Events and the conference guide',
  'Event details, stays, transport and contacts are given in good faith and can change. Always follow the instructions of the event team on the day. In an emergency call 108 or 112.',
  '# 4. Our service',
  'We work to keep ABVP Connect available and correct but cannot promise it will always be free of errors or interruptions. We may change or stop features.',
  '# 5. Ending',
  'You can delete your account at any time (Settings → Delete my account). We may block accounts that break these terms.',
  '# 6. Law',
  'These terms are governed by the laws of India.',
];
