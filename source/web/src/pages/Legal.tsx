import { useState, type FormEvent, type ReactNode } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { api, token } from '../api'
import { useAuth } from '../auth'
import { ErrorBox, Icon } from '../components/ui'
import { useSeo } from '../seo'

/** Contact for privacy questions and deletion requests. */
export const CONTACT = 'support@abvpconnect.org'
const UPDATED = '28 November 2026'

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
  useSeo({ title: 'Privacy Policy', description: 'How ABVP Connect collects, uses, shares and deletes your information.', path: '/privacy' })
  return (
    <Doc title="Privacy Policy">
      <p>
        ABVP Connect (the website abvpconnect.org and the ABVP Connect app for Android and iPhone) is run by Akhil Bharatiya
        Vidyarthi Parishad (“ABVP”, “we”). This policy explains what information we collect, why, who can see it, and how you
        can delete it. We follow the Digital Personal Data Protection Act, 2023 (India).
      </p>

      <h2>1. What we collect</h2>
      <h3>Information you give us</h3>
      <ul>
        <li><b>Account:</b> your name, mobile number, password (stored only as a secure hash), gender and your area (state and district). Email is optional.</li>
        <li><b>Profile (optional):</b> photo, date of birth, college or institution, course, occupation and a short bio.</li>
        <li><b>Delegate form for a conference:</b> first name, surname, mobile, email (optional), gender, prant, responsibility, arrival date, time and place, departure date and how you are travelling (train, bus, flight, own vehicle or other).</li>
        <li><b>What you post:</b> community posts, photos, comments, likes, reposts and who you follow; messages in team chats; help-desk chats and tickets.</li>
        <li><b>Google sign-in (optional):</b> if you choose it, the email address and Google account ID that Google shares with us.</li>
      </ul>
      <h3>Information collected when you use the app</h3>
      <ul>
        <li><b>Location – only when you turn it on.</b> During an event you can choose to share your live location with the event team (for example for pickup) or to find the nearest help desk. It is used only for that, stops when you stop sharing or when the time you chose ends, and is never collected in the background.</li>
        <li><b>Camera and photos – only when you choose a photo</b> for your profile or a post.</li>
        <li><b>Usage analytics:</b> pages and screens opened and the kind of action taken (for example “signed up” or “sent a help request”), with device type and approximate region, through Google Analytics / Firebase. No names, mobile numbers, emails or messages are sent to Google.</li>
        <li><b>Security logs:</b> each sign-in or failed attempt with its time, method, device, IP address and the approximate place worked out from that address (city and network). Admins use it to spot misuse and block addresses that attack accounts; you get an alert when your account is used from a new place. Kept for 180 days.</li>
      </ul>

      <h2>2. Why we use it</h2>
      <ul>
        <li>To create and run your account and sign you in (including sending one-time codes by SMS).</li>
        <li>To organise events: delegate registration, stay, transport, food, volunteers and the help desk.</li>
        <li>To run the members community (posts, comments, follows) and team chats.</li>
        <li>To let admins verify members (the blue tick) and keep the community safe (reports and moderation).</li>
        <li>To improve the app using anonymous usage statistics.</li>
      </ul>
      <p>We do not sell your information and we do not show advertisements.</p>

      <h2>3. Who can see your information</h2>
      <ul>
        <li><b>Other signed-in users</b> see your name, photo, member ID, area, blue tick and your posts. Volunteers on the conference team show their mobile number to signed-in users so delegates can call them.</li>
        <li><b>ABVP office-bearers and admins</b> for your area see your account details and delegate form to organise events and verify members.</li>
        <li><b>Service providers</b> who work for us: our web hosting and file storage, the SMS company that sends sign-in codes, Google (sign-in and analytics) and an IP-location service that turns a sign-in IP address into an approximate city (only the IP address is sent). They may use the data only to provide their service to us.</li>
        <li><b>The law:</b> if a valid legal request requires it.</li>
      </ul>

      <h2>4. How we protect it</h2>
      <p>All connections use HTTPS encryption. Passwords are stored as one-way hashes. Photos are served through short-lived signed links. Admin access is limited by role and area.</p>

      <h2>5. How long we keep it</h2>
      <p>We keep your information while your account is open. When you delete your account it is deleted straight away from our live systems; copies in server backups are overwritten in the normal backup cycle. Anonymous counts (for example how many people attended an event) are kept.</p>

      <h2>6. Your choices and rights</h2>
      <ul>
        <li>See and correct your details any time in <b>Me → Edit profile</b> (app) or <b>Home → Edit profile</b> (website).</li>
        <li>Turn off location sharing at any time, or never turn it on.</li>
        <li><b>Delete your account</b> in the app (<b>Me → Delete my account</b>) or on the website at <Link to="/delete-account">abvpconnect.org/delete-account</Link>.</li>
        <li>Ask us anything or raise a grievance at <a href={`mailto:${CONTACT}`}>{CONTACT}</a>. We reply within 30 days.</li>
      </ul>

      <h2>7. Age</h2>
      <p>ABVP Connect is for students and members aged 16 and over. If you are under 18, use it with the knowledge of a parent or guardian.</p>

      <h2>8. Changes</h2>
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
        <li>Give your real name and your own mobile number, and keep your password private.</li>
        <li>You are responsible for what is done with your account.</li>
        <li>You must be at least 16 years old.</li>
      </ul>
      <h2>2. What you post</h2>
      <ul>
        <li>Post only what you have the right to share. You keep ownership of your posts and photos; you allow us to show them in ABVP Connect.</li>
        <li>Do not post anything that is abusive, hateful, sexual, violent, false or misleading, an advertisement or spam, or that shares someone else’s personal details without permission.</li>
        <li>Never post anything that sexually exploits or endangers children. We remove it, close the account and report it to the authorities.</li>
        <li><b>There is no tolerance for objectionable content or abusive users.</b> Anyone breaking these rules loses their posts and, for serious or repeated cases, their account.</li>
        <li>Anyone can report a post, and you can block any member: you will no longer see their posts or comments, and they will not see yours. Unblock them any time in Settings → Blocked members.</li>
        <li>We review reports within 24 hours, remove content that breaks these rules and block the account of whoever posted it. Admins may also require approval before posts appear.</li>
      </ul>
      <h2>3. Events and the conference guide</h2>
      <p>Event details, stays, transport and contacts are given in good faith and can change. Always follow the instructions of the event team on the day. In an emergency call 108 or 112.</p>
      <h2>4. Our service</h2>
      <p>We work to keep ABVP Connect available and correct but cannot promise it will always be free of errors or interruptions. We may change or stop features.</p>
      <h2>5. Ending</h2>
      <p>You can delete your account at any time (<Link to="/delete-account">see how</Link>). We may block accounts that break these terms.</p>
      <h2>6. Law</h2>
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
