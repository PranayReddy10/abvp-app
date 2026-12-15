import { useState } from 'react'
import { api } from '../api'
import { useAuth } from '../auth'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface S {
  otp_enabled: boolean
  verify_signup?: boolean
  sms_driver: string
  admin_two_step: boolean
  two_step_channels: { sms: boolean; email: boolean }
  password_reset: { sms: boolean; email: boolean }
  forgot_enabled: boolean
  verify_contacts: boolean
  welcome_email: boolean
  mail_ready: boolean
  mail_provider: string | null
  google_enabled: boolean
  apple_enabled: boolean
  membership_needs_approval: boolean
}

type Key = 'otp_enabled' | 'verify_signup' | 'admin_two_step' | 'forgot_enabled' | 'verify_contacts' | 'welcome_email'

const SMS: Record<string, string> = { msg91: 'SMS · MSG91', twofactor: 'SMS · 2Factor', smsalert: 'SMS · SMS Alert', log: 'Testing (server log, no SMS)' }

function mailName(host: string | null): string {
  if (!host) return 'Email · not set up'
  if (host.includes('amazonaws')) return 'Email · Amazon SES'
  if (host.includes('brevo') || host.includes('sendinblue')) return 'Email · Brevo'
  if (host.includes('hostinger')) return 'Email · Hostinger'
  return `Email · ${host}`
}

/**
 * Settings → Sign-in & members: every sign-in switch in one place – whether it is on, what it was by
 * default, and which SMS or email service it uses. The detailed set-up cards follow below.
 */
export default function SignInOverview({ onChange }: { onChange?: () => void }) {
  const { me } = useAuth()
  const { data, error, reload } = useFetch<S>('/admin/settings/sign-in')
  const [busy, setBusy] = useState<Key | null>(null)
  const [err, setErr] = useState<unknown>(null)

  if (!data) return <section className="card settings-card"><h3 style={{ margin: 0 }}>Sign-in at a glance</h3><ErrorBox error={error} />{!error && <Skeleton rows={6} />}</section>

  const sms = SMS[data.sms_driver] ?? data.sms_driver
  const smsReal = data.sms_driver !== 'log'
  const mail = mailName(data.mail_ready ? data.mail_provider ?? 'SMTP' : null)
  const verifySignupOn = data.otp_enabled || !!data.verify_signup

  const rows: { key: Key; title: string; what: string; on: boolean; def: boolean; uses: { label: string; ok: boolean }[]; locked?: string; blocked?: string }[] = [
    {
      key: 'otp_enabled', title: 'Sign in with a code (OTP)', def: true, on: data.otp_enabled,
      what: 'Members type their mobile number (or email) and get a 6-digit code instead of using a password.',
      uses: [{ label: sms, ok: smsReal }, { label: mail + ' (when they type an email)', ok: data.mail_ready }],
      blocked: !data.otp_enabled || me?.has_password ? undefined : 'Set your own password under My account before switching this off.',
    },
    {
      key: 'verify_signup', title: 'Verify the mobile number at sign-up', def: false, on: verifySignupOn,
      what: 'New accounts – also with Google or Apple – confirm their mobile with an SMS code before the account is made.',
      uses: [{ label: sms, ok: smsReal }],
      locked: data.otp_enabled ? 'Always on while sign-in with a code is on.' : undefined,
    },
    {
      key: 'verify_contacts', title: 'Verify mobile and email in the profile', def: false, on: data.verify_contacts,
      what: 'Edit profile shows “Verify” next to the mobile number and email. Members type the code there and get a ✓. Emails from Google or Apple count as verified.',
      uses: [{ label: sms, ok: smsReal }, { label: mail, ok: data.mail_ready }],
    },
    {
      key: 'forgot_enabled', title: 'Forgot password', def: true, on: data.forgot_enabled,
      what: '“Forgot password?” on the sign-in screens sends a code to reset the password.',
      uses: [{ label: sms, ok: data.password_reset.sms && smsReal }, { label: mail, ok: data.password_reset.email }],
    },
    {
      key: 'admin_two_step', title: 'Two-step sign-in for admins', def: false, on: data.admin_two_step,
      what: 'Admins who sign in to this panel with a password or Google also type a code.',
      uses: [{ label: sms, ok: data.two_step_channels.sms && smsReal }, { label: mail, ok: data.two_step_channels.email }],
      blocked: !data.admin_two_step && !data.two_step_channels.sms && !data.two_step_channels.email ? 'Set up SMS or email first.' : undefined,
    },
    {
      key: 'welcome_email', title: 'Welcome email', def: true, on: data.welcome_email,
      what: 'Sent once when a membership is approved and the account has an email.',
      uses: [{ label: mail, ok: data.mail_ready }],
    },
  ]

  async function flip(k: Key, now: boolean) {
    if (k === 'admin_two_step' && now && !confirm('Switch off two-step sign-in? Admins will sign in with only their password or Google.')) return
    if (k === 'otp_enabled' && now && !confirm('Switch off sign-in with a code? Members without a password will not be able to sign in.')) return
    setBusy(k); setErr(null)
    try {
      await api.put('/admin/settings/sign-in', { [k]: !now })
      reload(); onChange?.()
    } catch (x) { setErr(x) } finally { setBusy(null) }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Sign-in at a glance</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Each switch, whether it is on now, how it starts, and which service sends its codes. SMS and email are set up in the cards below.</p>
        </div>
      </div>
      <div className="si-list">
        {rows.map((r) => (
          <div key={r.key} className="si-row">
            <div className="si-main">
              <div className="si-title"><b>{r.title}</b> <span className={`pill ${r.on ? 'ok' : 'mute'}`}>{r.on ? 'On' : 'Off'}</span></div>
              <p className="muted">{r.what}</p>
              <div className="si-uses">
                <span className="muted">Uses:</span>
                {r.uses.map((u) => <span key={u.label} className={`pill ${u.ok ? 'info' : 'warn'}`} title={u.ok ? 'Ready' : 'Not set up'}>{u.ok ? '' : '⚠ '}{u.label}</span>)}
                <span className="muted si-def">Default: {r.def ? 'On' : 'Off'}{r.on !== r.def ? ' · changed' : ''}</span>
              </div>
              {(r.locked || r.blocked) && <small className="muted">{r.locked ?? r.blocked}</small>}
            </div>
            <button type="button" role="switch" aria-checked={r.on} aria-label={r.title} disabled={!!busy || !!r.locked || (!!r.blocked)}
              className={`switch ${r.on ? 'on' : ''}`} onClick={() => flip(r.key, r.on)}><i /></button>
          </div>
        ))}
      </div>
      <div className="si-foot muted">
        Always available: <b>password sign-in</b>. Google sign-in: <b>{data.google_enabled ? 'on' : 'off'}</b>. Apple sign-in (iPhone): <b>{data.apple_enabled ? 'on' : 'off'}</b>. New memberships: <b>{data.membership_needs_approval ? 'need approval' : 'approved at once'}</b>.
      </div>
      <ErrorBox error={err} />
    </section>
  )
}
