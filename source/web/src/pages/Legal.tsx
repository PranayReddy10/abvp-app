import { useState, type FormEvent, type ReactNode } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { api, token } from '../api'
import { useAuth } from '../auth'
import { ErrorBox, Icon } from '../components/ui'
import { useSeo } from '../seo'

/** Contact for privacy questions and deletion requests. */
export const CONTACT = 'support@abvpconnect.org'
const UPDATED = '20 December 2026'

function Doc({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div className="page wrap legal">
      <span className="eyebrow">ABVP Connect</span>
      <h1>{title}</h1>
      <p className="muted">Last updated {UPDATED}</p>
      {children}
      <hr />
      <p className="muted">
        Questions? Write to <a href={`mailto:${CONTACT}`}>{CONTACT}</a>. See also our{' '}
        <Link to="/privacy">Privacy Policy</Link>, <Link to="/terms">Terms of Use</Link>,{' '}
        <Link to="/delete-account">Delete your account</Link> and <Link to="/child-safety">Child Safety Standards</Link>.
      </p>
    </div>
  )
}

export function Privacy() {
  useSeo({ title: 'Privacy Policy', description: 'How ABVP Connect collects, uses, shares and deletes your information, including advertising.', path: '/privacy' })
  return (
    <Doc title="Privacy Policy">
      <p>ABVP Connect (the website abvpconnect.org and the ABVP Connect app for Android and iPhone) is run by Akhil Bharatiya Vidyarthi Parishad (“ABVP”, “we”). This policy explains what information we collect, why, who can see it, and how you can delete it. We follow the Digital Personal Data Protection Act, 2023 (India).</p>
      <h2>1. What we collect</h2>
      <h3>Information you give us</h3>
      <ul>
        <li><b>Account:</b> your name, mobile number and/or email address, password (stored only as a secure hash), gender and your area (state and, where your state has them, district).</li>
        <li><b>Profile (optional):</b> photo, username, date of birth, college or institution, course, occupation, a short bio, skills and languages, your Instagram and Facebook usernames, and your ABVP journey (when you joined, responsibilities you held and what you do now).</li>
        <li><b>Conference forms:</b> the delegate form (first name, surname, mobile, email, gender, prant, responsibility, arrival date, time and place) and the return travel form (return date and time, how and from where you travel back, and whether you need a drop).</li>
        <li><b>What you post:</b> community posts, photos, videos, comments, likes, reposts, people you tag and who you follow; messages in team chats; help-desk chats and tickets.</li>
        <li><b>Google or Apple sign-in (optional):</b> if you choose it, the name, email address and account ID that Google or Apple shares with us. With Apple you can hide your email; we then receive a private relay address from Apple.</li>
      </ul>
      <h3>Information collected when you use the app</h3>
      <ul>
        <li><b>Location – only when you turn it on.</b> During an event you can choose to share your live location with the event team (for example for pickup) or to find the nearest help desk. It is used only for that, stops when you stop sharing or when the time you chose ends, and is never collected in the background.</li>
        <li><b>Camera, photos and videos – only when you use them:</b> to choose a photo or video for your profile or a post, or to scan a member or check-in QR code. Scanned codes are not stored as images.</li>
        <li><b>Notifications:</b> a notification token for your device (from Google Firebase or Apple) so we can send you alerts you asked for. You can turn notifications off in your phone settings.</li>
        <li><b>Usage analytics:</b> pages and screens opened and the kind of action taken (for example “signed up” or “sent a help request”), with device type and approximate region, through Google Analytics / Firebase. No names, mobile numbers, emails or messages are sent to Google.</li>
        <li><b>Advertising information:</b> see section 3.</li>
        <li><b>Security logs:</b> each sign-in or failed attempt with its time, method, device, IP address and the approximate place worked out from that address (city and network). Admins use it to spot misuse and block addresses that attack accounts; you get an alert when your account is used from a new place. Kept for 180 days.</li>
      </ul>
      <h2>2. Why we use it</h2>
      <ul>
        <li>To create and run your account and sign you in, including sending one-time codes by SMS, WhatsApp or email.</li>
        <li>To organise events: delegate registration, stay, transport, return travel, food, volunteers and the help desk.</li>
        <li>To run the members community (posts, comments, follows, tags, reels and live streams) and team chats.</li>
        <li>To let admins verify members (the blue tick) and keep the community safe (reports and moderation).</li>
        <li>To send you emails: a welcome email, and member updates and announcements. Member updates are switched on for new accounts; switch them off any time in Settings or with the unsubscribe link in every email. Emails about your account (codes, password reset, security alerts) are always sent.</li>
        <li>To show advertisements that help pay for running ABVP Connect (see section 3).</li>
        <li>To improve the app using anonymous usage statistics.</li>
      </ul>
      <p>We do not sell your information.</p>
      <h2>3. Advertising</h2>
      <ul>
        <li>The community feed and reels show some advertisements, always marked <b>Sponsored</b>. Some are placed by ABVP itself; others come from <b>Google AdMob</b> and its partners <b>Meta Audience Network</b> and <b>AppLovin</b>.</li>
        <li>We never give advertisers your name, mobile number, email, posts or messages.</li>
        <li>To choose, show and count ads, these ad companies may collect your device’s advertising ID (Android), the type of device and app version, your IP address and approximate location from it, and which ads you see or tap. They use it under their own privacy policies: Google (policies.google.com/privacy), Meta (facebook.com/privacy/policy) and AppLovin (applovin.com/privacy).</li>
        <li>On iPhone we do not ask to track you across other apps, so your advertising identifier is not shared.</li>
        <li>On Android you can reset or delete your advertising ID, or turn off personalised ads, in <b>Settings → Google → Ads</b> (or <b>Settings → Privacy → Ads</b>).</li>
        <li>For the ads ABVP places itself, we count how many times each ad is shown and tapped, without linking that to you.</li>
      </ul>
      <h2>4. Who can see your information</h2>
      <ul>
        <li><b>Anyone on the internet</b> can see your public profile page and your approved community posts on abvpconnect.org: your name, photo, username, member ID, area, blue tick, bio, Instagram and Facebook links, ABVP journey summary and posts. Profiles and posts with content can appear in search engines such as Google. Your mobile number, email, date of birth and forms are never shown there.</li>
        <li><b>Other signed-in users</b> see the same, plus your college or institution (you can hide it in <b>Edit profile → Privacy</b>). Volunteers on the conference team show their mobile number to signed-in users so delegates can call them.</li>
        <li><b>ABVP office-bearers and admins</b> for your area see your account details and conference forms to organise events and verify members.</li>
        <li><b>Service providers</b> who work for us: our web hosting and file storage (Hostinger and DigitalOcean); the SMS companies that send sign-in codes; Meta (WhatsApp, for sign-in codes, updates and replies to messages you send us); our email sending service (such as Amazon Web Services); Google (sign-in, Firebase analytics and notifications, AdMob ads, and YouTube for live streams and videos); Apple (Sign in with Apple and notifications); Meta Audience Network and AppLovin (ads, see section 3); and ip-api.com, which turns a sign-in IP address into an approximate city (only the IP address is sent). They may use the data only to provide their service.</li>
        <li><b>The law:</b> if a valid legal request requires it.</li>
      </ul>
      <h2>5. How we protect it</h2>
      <p>All connections use HTTPS encryption. Passwords and sign-in codes are stored as one-way hashes. Photos are served through short-lived signed links. Sign-ins are limited to stop guessing, admins can turn on a second sign-in step, and admin access is limited by role and area. Sign-in tokens expire after a year.</p>
      <h2>6. How long we keep it</h2>
      <p>We keep your information while your account is open. Messages you send to the ABVP Connect WhatsApp number (with any photos or files) are kept for 90 days so our team can reply, then deleted. When you delete your account it is deleted straight away from our live systems; copies in server backups are overwritten in the normal backup cycle. Anonymous counts (for example how many people attended an event) are kept.</p>
      <h2>7. Your choices and rights</h2>
      <ul>
        <li>See and correct your details any time in <b>Settings → Edit profile</b> (app) or <b>Home → Edit profile</b> (website), and choose who sees your mobile, email, institution and date of birth under <b>Privacy</b>.</li>
        <li>Turn off location sharing at any time, or never turn it on.</li>
        <li>Switch off member update emails in Settings or with the unsubscribe link in any email.</li>
        <li>Turn off personalised ads in your phone settings (see section 3).</li>
        <li><b>Delete your account</b> in the app (<b>Settings → Delete my account</b>) or on the website at <Link to="/delete-account">abvpconnect.org/delete-account</Link>.</li>
        <li>Ask us anything or raise a grievance at <a href={`mailto:${CONTACT}`}>{CONTACT}</a>. We reply within 30 days.</li>
      </ul>
      <h2>8. Age</h2>
      <p>ABVP Connect is for students and members aged 16 and over. If you are under 18, use it with the knowledge of a parent or guardian.</p>
      <h2>9. Changes</h2>
      <p>If we change this policy we will update the date above and, for important changes, tell you in the app.</p>
    </Doc>
  )
}

export function Terms() {
  useSeo({ title: 'Terms of Use', description: 'The rules for using ABVP Connect.', path: '/terms' })
  return (
    <Doc title="Terms of Use">
      <p>By creating an account or using ABVP Connect you agree to these terms.</p>
      <h2>1. Your account</h2>
      <ul>
        <li>Give your real name and your own mobile number or email, and keep your password private.</li>
        <li>You are responsible for what is done with your account.</li>
        <li>You must be at least 16 years old.</li>
      </ul>
      <h2>2. What you post</h2>
      <ul>
        <li>Post only what you have the right to share. You keep ownership of your posts, photos and videos; you allow us to show them in ABVP Connect and on its public pages.</li>
        <li>Do not post anything that is abusive, hateful, sexual, violent, false or misleading, an advertisement or spam, or that shares someone else’s personal details without permission.</li>
        <li>Tag only people who are in the post; anyone you tag can remove the tag.</li>
        <li>Never post anything that sexually exploits or endangers children. We remove it, close the account and report it to the authorities.</li>
        <li><b>There is no tolerance for objectionable content or abusive users.</b> Anyone breaking these rules loses their posts and, for serious or repeated cases, their account.</li>
        <li>Anyone can report a post, and you can block any member: you will no longer see their posts or comments, and they will not see yours. Unblock them any time in Settings → Blocked members.</li>
        <li>We review reports within 24 hours, remove content that breaks these rules and block the account of whoever posted it. Admins may also require approval before posts appear.</li>
      </ul>
      <h2>3. Events and the conference guide</h2>
      <p>Event details, stays, transport and contacts are given in good faith and can change. Always follow the instructions of the event team on the day. In an emergency call 108 or 112.</p>
      <h2>4. Advertisements</h2>
      <p>ABVP Connect shows some advertisements, marked Sponsored, to help pay for running it. Ads from other companies are their responsibility; check any offer before you buy or sign up.</p>
      <h2>5. Our service</h2>
      <p>We work to keep ABVP Connect available and correct but cannot promise it will always be free of errors or interruptions. We may change or stop features.</p>
      <h2>6. Ending</h2>
      <p>You can delete your account at any time (<Link to="/delete-account">see how</Link>). We may block accounts that break these terms.</p>
      <h2>7. Law</h2>
      <p>These terms are governed by the laws of India.</p>
    </Doc>
  )
}

export function ChildSafety() {
  useSeo({ title: 'Child Safety Standards', description: 'ABVP Connect standards against child sexual abuse and exploitation (CSAE).', path: '/child-safety' })
  return (
    <Doc title="Child Safety Standards">
      <p>ABVP Connect has zero tolerance for child sexual abuse and exploitation (CSAE) and child sexual abuse material (CSAM).</p>
      <ul>
        <li><b>Prohibited:</b> any content or behaviour that sexualises, grooms, exploits or endangers a child is forbidden in posts, photos, comments and chats.</li>
        <li><b>Report in the app:</b> every post has a <b>Report</b> option. Reported posts are hidden automatically after several reports and reviewed by admins.</li>
        <li><b>Report to us directly:</b> write to <a href={`mailto:${CONTACT}`}>{CONTACT}</a>. Our designated child-safety contact reviews every report.</li>
        <li><b>Our action:</b> we remove the content, block the account, keep the evidence needed by law, and report to the National Cyber Crime Reporting Portal (cybercrime.gov.in) and other authorities as required by Indian law, including the POCSO Act.</li>
        <li>Members must be 16 or older.</li>
      </ul>
      <p>If a child is in immediate danger, call <b>112</b> or the Childline number <b>1098</b>.</p>
    </Doc>
  )
}

export function DeleteAccount() {
  useSeo({ title: 'Delete your account', description: 'How to delete your ABVP Connect account and what is deleted.', path: '/delete-account' })
  const { me, loading } = useAuth()
  const nav = useNavigate()
  const [pw, setPw] = useState('')
  const [confirm, setConfirm] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [done, setDone] = useState(false)
  const hasPassword = !!me?.has_password

  async function del(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setErr(null)
    try {
      await api.del('/me', hasPassword ? { password: pw } : { confirm })
      token.clear()
      window.dispatchEvent(new Event('abvp-web:signed-out'))
      setDone(true)
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <Doc title="Delete your ABVP Connect account">
      <p>You can delete your account at any time. It is deleted straight away and cannot be undone.</p>
      <h2>In the app</h2>
      <p>Open ABVP Connect → <b>Me</b> → <b>Delete my account</b> → confirm.</p>
      <h2>On this website</h2>
      {done ? (
        <div className="notice">Your account has been deleted. Thank you for being part of ABVP Connect.</div>
      ) : loading ? null : me ? (
        <form className="card" style={{ display: 'grid', gap: 12, maxWidth: 520 }} onSubmit={del}>
          <b>Signed in as {me.profile?.full_name ?? me.name} ({me.mobile})</b>
          {hasPassword ? (
            <div className="field"><label htmlFor="dpw">Your password</label><input id="dpw" className="input" type="password" autoComplete="current-password" required value={pw} onChange={(e) => setPw(e.target.value)} /></div>
          ) : (
            <div className="field"><label htmlFor="dcf">Type DELETE to confirm</label><input id="dcf" className="input" required value={confirm} onChange={(e) => setConfirm(e.target.value)} /></div>
          )}
          <ErrorBox error={err} />
          <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
            <button className="btn danger" disabled={busy}><Icon name="trash" size={16} /> {busy ? 'Deleting…' : 'Delete my account'}</button>
            <button type="button" className="btn ghost" onClick={() => nav('/me')}>Cancel</button>
          </div>
        </form>
      ) : (
        <p><Link to="/login?next=/delete-account" className="btn primary">Sign in to delete your account</Link></p>
      )}
      <h2>Can’t sign in?</h2>
      <p>Email <a href={`mailto:${CONTACT}?subject=Delete%20my%20ABVP%20Connect%20account`}>{CONTACT}</a> from any address with the subject “Delete my account” and the mobile number of the account. We confirm it is your account and delete it within 7 days.</p>

      <h2>What is deleted</h2>
      <ul>
        <li>Your name, mobile number, email, password, gender, area and profile details, and your photo.</li>
        <li>Your posts, photos, comments, likes, reposts and follows.</li>
        <li>Your team chat messages, help-desk chats and tickets, and notifications.</li>
        <li>Your delegate forms, travel details and location-sharing history.</li>
        <li>Your Google sign-in link and all signed-in devices. Sign-in security logs are kept for up to 180 days without your name and then deleted.</li>
      </ul>
      <h2>What is kept</h2>
      <p>Only an anonymous “Deleted account” entry in past event attendance lists, so that totals stay correct. It contains no name, number or other details. Copies in server backups are overwritten in the normal backup cycle. Your mobile number is freed and can be used to sign up again.</p>
    </Doc>
  )
}
