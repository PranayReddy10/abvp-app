import { useEffect, useRef, useState, type FormEvent } from 'react'
import { api, ApiError, token } from '../api'
import { useAuth } from '../auth'
import type { Me } from '../types'
import { ErrorBox } from '../components/ui'

interface TwoStep { challenge: string; via: 'sms' | 'email'; sent_to: string; channels: ('sms' | 'email')[]; message: string }
type SignInReply = { token?: string; user?: Me; two_step?: boolean } & Partial<TwoStep>

export default function Login() {
  const { signIn } = useAuth()
  const [mode, setMode] = useState<'password' | 'code'>('password')
  const [mobile, setMobile] = useState('')
  const [password, setPassword] = useState('')
  const [code, setCode] = useState('')
  const [sentTo, setSentTo] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<unknown>(null)
  const [link, setLink] = useState<{ token: string; email: string } | null>(null)
  const [note, setNote] = useState('')
  const gBox = useRef<HTMLDivElement>(null)
  const [otpOn, setOtpOn] = useState(true)
  // Forgot password: 'ask' for the number, then 'code' with the new password.
  const [reset, setReset] = useState<null | 'ask' | 'code'>(null)
  const [resetMsg, setResetMsg] = useState('')
  const [pw1, setPw1] = useState('')
  const [pw2, setPw2] = useState('')
  // Two-step sign-in (Settings → Sign-in): after the password or Google, a code by SMS or email.
  const [two, setTwo] = useState<TwoStep | null>(null)
  const [twoCode, setTwoCode] = useState('')
  useEffect(() => {
    api.get<{ otp: boolean; google_web_client_id?: string | null }>('/auth/options').then((r) => {
      setOtpOn(r.data.otp); if (!r.data.otp) setMode('password')
      if (r.data.google_web_client_id) setClientId(r.data.google_web_client_id)
    }).catch(() => null)
  }, [])
  // Google client ID: Settings → Google sign-in (read from the server); the build value is the fallback.
  const [clientId, setClientId] = useState<string | undefined>(import.meta.env.VITE_GOOGLE_CLIENT_ID)

  async function finish(t: string, user: Me) {
    if (!user.permissions.includes('admin.access')) {
      token.set(t)
      await api.post('/auth/logout').catch(() => null)
      token.clear()
      throw new ApiError(403, 'NO_ADMIN_ROLE', 'This account has no admin role. Ask your state or district office to assign one.')
    }
    signIn(t, user)
  }

  /** A sign-in reply: either signed in, or the second step (code) is needed. */
  async function handle(r: SignInReply) {
    if (r.two_step && r.challenge) { setTwo({ challenge: r.challenge, via: r.via ?? 'sms', sent_to: r.sent_to ?? '', channels: r.channels ?? [], message: r.message ?? '' }); setTwoCode(''); return }
    if (r.token && r.user) await finish(r.token, r.user)
  }

  async function verifyTwo(e: FormEvent) {
    e.preventDefault()
    if (!two) return
    setBusy(true); setError(null)
    try {
      const r = await api.post<{ token: string; user: Me }>('/auth/two-step', { challenge: two.challenge, code: twoCode, device_name: 'admin-web' })
      await finish(r.data.token, r.data.user)
    } catch (err) { setError(err) } finally { setBusy(false) }
  }

  async function resendTwo(via?: 'sms' | 'email') {
    if (!two) return
    setBusy(true); setError(null)
    try {
      const r = await api.post<{ via: 'sms' | 'email'; sent_to: string; channels: ('sms' | 'email')[]; message: string }>('/auth/two-step/resend', { challenge: two.challenge, via })
      setTwo({ ...two, ...r.data })
    } catch (err) { setError(err) } finally { setBusy(false) }
  }

  // Google Identity Services button, when a client ID is configured.
  useEffect(() => {
    if (!clientId || link || sentTo) return
    const onCredential = async ({ credential }: { credential: string }) => {
      setBusy(true); setError(null)
      try {
        const r = await api.post<SignInReply & { linked: boolean; link_token?: string; email?: string }>('/auth/google', { id_token: credential, device_name: 'admin-web' })
        if (r.data.linked) await handle(r.data)
        else if (r.data.link_token) setLink({ token: r.data.link_token, email: r.data.email ?? '' })
      } catch (err) { setError(err) } finally { setBusy(false) }
    }
    const render = () => {
      if (!window.google || !gBox.current) return
      window.google.accounts.id.initialize({ client_id: clientId, callback: onCredential })
      window.google.accounts.id.renderButton(gBox.current, { theme: 'outline', size: 'large', shape: 'pill', width: 316, text: 'continue_with' })
    }
    if (window.google) { render(); return }
    const s = document.createElement('script')
    s.src = 'https://accounts.google.com/gsi/client'
    s.async = true
    s.onload = render
    document.head.appendChild(s)
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [clientId, link, sentTo])

  async function send(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setError(null)
    try {
      const r = await api.post<{ mobile: string }>('/auth/send-otp', { mobile })
      setSentTo(r.data.mobile)
    } catch (err) { setError(err) } finally { setBusy(false) }
  }

  async function passwordLogin(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setError(null)
    try {
      const r = await api.post<SignInReply>('/auth/password', { login: mobile, password, device_name: 'admin-web' })
      await handle(r.data)
    } catch (err) { setError(err) } finally { setBusy(false) }
  }

  async function askReset(e: FormEvent) {
    e.preventDefault(); setBusy(true); setError(null)
    try { setResetMsg((await api.post<{ message: string }>('/auth/forgot-password', { login: mobile })).data.message); setReset('code') }
    catch (err) { setError(err) } finally { setBusy(false) }
  }
  async function doReset(e: FormEvent) {
    e.preventDefault(); setBusy(true); setError(null)
    try {
      const r = await api.post<{ token: string; user: Me }>('/auth/reset-password', { login: mobile, code, password: pw1, password_confirmation: pw2, device_name: 'admin-web' })
      await finish(r.data.token, r.data.user)
    } catch (err) { setError(err) } finally { setBusy(false) }
  }

  async function verify(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setError(null)
    try {
      const r = await api.post<{ token: string; user: Me }>('/auth/verify-otp', { mobile, code, device_name: 'admin-web', google_link_token: link?.token })
      await finish(r.data.token, r.data.user)
    } catch (err) { setError(err) } finally { setBusy(false) }
  }

  return (
    <main className="login">
      <section className="brand-panel" aria-hidden="true">
        <img src="/abvp-logo.png?v=3" alt="" className="brand-panel-logo" />
        <h2>ABVP Connect</h2>
        <p>Membership, Vibhags, meetings, events and event-day operations for every office, in one place.</p>
        <p style={{ fontSize: 14 }}>एक सदस्य · एक पहचान · हर कार्यक्रम</p>
      </section>
      <div className="form-side">
      <div className="box">
        <img src="/abvp-emblem-r.png?v=3" alt="ABVP" width={64} height={64} style={{ borderRadius: '50%', boxShadow: '0 8px 20px -8px rgba(19,35,91,.45)' }} />
        <div style={{ display: 'grid', gap: 4 }}>
          <h1>ABVP Connect Admin</h1>
          <p className="muted">Sign in with the mobile number your admin role is linked to.</p>
        </div>
        <ErrorBox error={error} />
        {link && <div className="notice" role="status">Google account {link.email} is new here. Verify your mobile once to link it – next time Google signs you straight in.</div>}
        {note && !link && <div className="hint-box" role="status">{note}</div>}
        {!sentTo && !link && otpOn && !reset && !two && (
          <div className="login-tabs" role="tablist" aria-label="How to sign in">
            <button type="button" role="tab" aria-selected={mode === 'password'} className={mode === 'password' ? 'on' : ''} onClick={() => { setMode('password'); setError(null) }}>Password</button>
            <button type="button" role="tab" aria-selected={mode === 'code'} className={mode === 'code' ? 'on' : ''} onClick={() => { setMode('code'); setError(null) }}>Code on mobile</button>
          </div>
        )}
        {two ? (
          <form onSubmit={verifyTwo} style={{ display: 'grid', gap: 12 }}>
            <h3 style={{ margin: 0 }}>Two-step sign-in</h3>
            <div className="hint-box" role="status">{two.message || `Enter the 6-digit code sent to ${two.sent_to}.`}</div>
            <div className="field">
              <label htmlFor="tc">Code</label>
              <input id="tc" className="input mono" inputMode="numeric" autoComplete="one-time-code" maxLength={6} autoFocus
                style={{ fontSize: 22, letterSpacing: 8, textAlign: 'center' }} value={twoCode} onChange={(e) => setTwoCode(e.target.value.replace(/\D/g, ''))} required />
            </div>
            <button className="btn primary" disabled={busy || twoCode.length !== 6}>{busy ? 'Checking…' : 'Verify and sign in'}</button>
            <div style={{ display: 'flex', gap: 14, justifyContent: 'center', flexWrap: 'wrap', fontSize: 14, fontWeight: 600 }}>
              <a href="#" onClick={(e) => { e.preventDefault(); if (!busy) resendTwo(two.via) }}>Send again</a>
              {two.channels.includes('email') && two.via !== 'email' && <a href="#" onClick={(e) => { e.preventDefault(); if (!busy) resendTwo('email') }}>Send by email instead</a>}
              {two.channels.includes('sms') && two.via !== 'sms' && <a href="#" onClick={(e) => { e.preventDefault(); if (!busy) resendTwo('sms') }}>Send by SMS instead</a>}
              <a href="#" onClick={(e) => { e.preventDefault(); setTwo(null); setError(null) }}>Cancel</a>
            </div>
          </form>
        ) : reset === 'ask' ? (
          <form onSubmit={askReset} style={{ display: 'grid', gap: 12 }}>
            <h3 style={{ margin: 0 }}>Reset your password</h3>
            <div className="field">
              <label htmlFor="rl">Mobile number or email</label>
              <input id="rl" className="input" autoComplete="username" placeholder="98480 12345" value={mobile} onChange={(e) => setMobile(e.target.value)} required />
              <small className="muted">We send a 6-digit code to the mobile number of your account.</small>
            </div>
            <button className="btn primary" disabled={busy}>{busy ? 'Sending…' : 'Send code'}</button>
            <button type="button" className="btn" onClick={() => { setReset(null); setError(null) }}>Back to sign in</button>
          </form>
        ) : reset === 'code' ? (
          <form onSubmit={doReset} style={{ display: 'grid', gap: 12 }}>
            <div className="hint-box" role="status">{resetMsg}</div>
            <div className="field">
              <label htmlFor="rc">Code</label>
              <input id="rc" className="input otp" inputMode="numeric" autoComplete="one-time-code" maxLength={6} value={code} onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))} required autoFocus />
            </div>
            <div className="field">
              <label htmlFor="rp1">New password</label>
              <input id="rp1" className="input" type="password" autoComplete="new-password" minLength={8} value={pw1} onChange={(e) => setPw1(e.target.value)} required />
            </div>
            <div className="field">
              <label htmlFor="rp2">Type it again</label>
              <input id="rp2" className="input" type="password" autoComplete="new-password" value={pw2} onChange={(e) => setPw2(e.target.value)} required />
              {pw2 && pw1 !== pw2 && <small style={{ color: 'var(--danger, #c62828)' }}>The two passwords don't match.</small>}
            </div>
            <button className="btn primary" disabled={busy || code.length !== 6 || pw1.length < 8 || pw1 !== pw2}>{busy ? 'Saving…' : 'Save and sign in'}</button>
            <button type="button" className="btn" onClick={() => { setReset('ask'); setCode(''); setError(null) }}>Send a new code</button>
          </form>
        ) : mode === 'password' && !sentTo && !link ? (
          <form onSubmit={passwordLogin} style={{ display: 'grid', gap: 12 }}>
            <div className="field">
              <label htmlFor="login">Mobile number</label>
              <input id="login" className="input" inputMode="tel" autoComplete="username" placeholder="98480 12345"
                value={mobile} onChange={(e) => setMobile(e.target.value)} required />
            </div>
            <div className="field">
              <label htmlFor="password">Password</label>
              <input id="password" className="input" type="password" autoComplete="current-password"
                value={password} onChange={(e) => setPassword(e.target.value)} required />
            </div>
            <button className="btn primary" disabled={busy}>{busy ? 'Signing in…' : 'Sign in'}</button>
            <a href="#" style={{ justifySelf: 'center', fontWeight: 600, fontSize: 14 }} onClick={(e) => { e.preventDefault(); setReset('ask'); setError(null) }}>Forgot password?</a>
            {otpOn
              ? <small className="muted">No password yet? Sign in once with <a href="#" onClick={(e) => { e.preventDefault(); setMode('code') }}>a code on your mobile</a>, then set one under My account.</small>
              : <small className="muted">If the code does not reach you, ask your super admin to set a new password for you.</small>}
          </form>
        ) : !sentTo ? (
          <form onSubmit={send} style={{ display: 'grid', gap: 12 }}>
            <div className="field">
              <label htmlFor="mobile">Mobile number</label>
              <input id="mobile" className="input" inputMode="tel" autoComplete="tel" placeholder="98480 12345"
                value={mobile} onChange={(e) => setMobile(e.target.value)} required />
            </div>
            <button className="btn primary" disabled={busy}>{busy ? 'Sending…' : 'Send code'}</button>
            {!link && (
              <>
                <div className="or"><span>or</span></div>
                {clientId ? <div ref={gBox} className="gsi" /> : (
                  <button type="button" className="btn google-btn" onClick={() => setNote('Google sign-in is not switched on for this panel yet. Your technical team sets VITE_GOOGLE_CLIENT_ID (admin) and GOOGLE_CLIENT_IDS (API) – see docs/deploy-hostinger.md.')}>
                    <GoogleG /> Continue with Google
                  </button>
                )}
              </>
            )}
          </form>
        ) : (
          <form onSubmit={verify} style={{ display: 'grid', gap: 12 }}>
            <div className="field">
              <label htmlFor="code">6-digit code sent to {sentTo}</label>
              <input id="code" className="input otp" inputMode="numeric" autoComplete="one-time-code" maxLength={6}
                value={code} onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))} required autoFocus />
            </div>
            <button className="btn primary" disabled={busy || code.length !== 6}>{busy ? 'Checking…' : 'Verify and sign in'}</button>
            <button type="button" className="btn" onClick={() => { setSentTo(null); setCode('') }}>Use a different number</button>
          </form>
        )}
      </div>
      </div>
    </main>
  )
}

function GoogleG() {
  return (
    <svg width="18" height="18" viewBox="0 0 48 48" aria-hidden="true">
      <path fill="#FFC107" d="M43.6 20.5H42V20H24v8h11.3C33.7 32.7 29.2 36 24 36c-6.6 0-12-5.4-12-12s5.4-12 12-12c3.1 0 5.8 1.2 7.9 3l5.7-5.7C34 6.1 29.3 4 24 4 12.9 4 4 12.9 4 24s8.9 20 20 20 20-8.9 20-20c0-1.3-.1-2.4-.4-3.5z" />
      <path fill="#FF3D00" d="M6.3 14.7l6.6 4.8C14.7 15.1 19 12 24 12c3.1 0 5.8 1.2 7.9 3l5.7-5.7C34 6.1 29.3 4 24 4 16.3 4 9.7 8.3 6.3 14.7z" />
      <path fill="#4CAF50" d="M24 44c5.2 0 9.9-2 13.4-5.2l-6.2-5.2C29.2 35.1 26.7 36 24 36c-5.2 0-9.6-3.3-11.3-7.9l-6.5 5C9.5 39.6 16.2 44 24 44z" />
      <path fill="#1976D2" d="M43.6 20.5H42V20H24v8h11.3c-.8 2.2-2.2 4.2-4.1 5.6l6.2 5.2C37 39.2 44 34 44 24c0-1.3-.1-2.4-.4-3.5z" />
    </svg>
  )
}
