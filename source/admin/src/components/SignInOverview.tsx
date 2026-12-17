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
  whatsapp?: { enabled: boolean; ready: boolean }
  membership_needs_approval: boolean
}

type Key = 'otp_enabled' | 'verify_signup' | 'admin_two_step' | 'forgot_enabled' | 'verify_contacts' | 'welcome_email'
interface Row { key: Key; title: string; what: string; on: boolean; def: boolean; via: string; viaOk: boolean; locked?: string; blocked?: string }

const SMS_NAME: Record<string, string> = { msg91: 'MSG91', twofactor: '2Factor', smsalert: 'SMS Alert' }

function mailName(host: string | null): string {
  if (!host) return ''
  if (host.includes('amazonaws')) return 'Amazon SES'
  if (host.includes('brevo') || host.includes('sendinblue')) return 'Brevo'
  if (host.includes('hostinger')) return 'Hostinger mail'
  return host
}

const go = (id: string) => document.getElementById(id)?.scrollIntoView({ behavior: 'smooth', block: 'start' })

/**
 * Settings → Sign-in & members, at the top: how codes reach people (WhatsApp, SMS, email), then every
 * sign-in switch in three groups, each saying in one line where its code goes.
 */
export default function SignInOverview({ onChange }: { onChange?: () => void }) {
  const { me } = useAuth()
  const { data, error, reload } = useFetch<S>('/admin/settings/sign-in')
  const [busy, setBusy] = useState<Key | null>(null)
  const [err, setErr] = useState<unknown>(null)

  if (!data) return <section className="card settings-card"><h3 style={{ margin: 0 }}>Sign-in at a glance</h3><ErrorBox error={error} />{!error && <Skeleton rows={6} />}</section>

  const wa = !!data.whatsapp?.ready
  const sms = data.sms_driver !== 'log'
  const mail = data.mail_ready
  const smsName = SMS_NAME[data.sms_driver] ?? data.sms_driver
  const mailProv = mailName(data.mail_provider)

  // Where a code for a mobile number goes, in plain words.
  const mobileVia = wa ? (sms ? 'WhatsApp (SMS if it fails)' : 'WhatsApp') : sms ? `SMS (${smsName})` : 'nothing set up'
  const mobileOk = wa || sms
  const join = (parts: [string, boolean][]) => {
    const ok = parts.filter(([, o]) => o).map(([l]) => l)
    return { via: ok.length ? ok.join(' or ') : 'nothing set up', viaOk: ok.length > 0 }
  }

  const groups: { title: string; rows: Row[] }[] = [
    {
      title: 'Signing in',
      rows: [{
        key: 'otp_enabled', title: 'Sign in with a code (OTP)', def: true, on: data.otp_enabled,
        what: 'Type a mobile number (or email) and get a 6-digit code instead of a password.',
        ...join([[mobileVia, mobileOk], ['email', mail]]),
        blocked: !data.otp_enabled || me?.has_password ? undefined : 'Set your own password under My account before switching this off.',
      }],
    },
    {
      title: 'Checks',
      rows: [
        {
          key: 'verify_signup', title: 'Verify the mobile at sign-up', def: false, on: data.otp_enabled || !!data.verify_signup,
          what: 'New accounts (also Google and Apple) confirm their mobile with a code.',
          via: mobileVia, viaOk: mobileOk,
          locked: data.otp_enabled ? 'Always on while sign-in with a code is on.' : undefined,
        },
        {
          key: 'verify_contacts', title: 'Verify mobile and email in the profile', def: false, on: data.verify_contacts,
          what: 'Edit profile shows “Verify” next to the mobile and email, then a ✓.',
          ...join([[mobileVia, mobileOk], ['email', mail]]),
        },
        {
          key: 'admin_two_step', title: 'Two-step sign-in for admins', def: false, on: data.admin_two_step,
          what: 'Admins also type a code after their password or Google.',
          ...join([[mobileVia, mobileOk && data.two_step_channels.sms], ['email', data.two_step_channels.email]]),
          blocked: !data.admin_two_step && !data.two_step_channels.sms && !data.two_step_channels.email ? 'Set up WhatsApp, SMS or email first.' : undefined,
        },
      ],
    },
    {
      title: 'Recovery and emails',
      rows: [
        {
          key: 'forgot_enabled', title: 'Forgot password', def: true, on: data.forgot_enabled,
          what: '“Forgot password?” sends a code to set a new password.',
          ...join([[mobileVia, mobileOk && data.password_reset.sms], ['email', data.password_reset.email]]),
        },
        {
          key: 'welcome_email', title: 'Welcome email', def: true, on: data.welcome_email,
          what: 'Sent once when a membership is approved and the account has an email.',
          via: mail ? 'email' : 'nothing set up', viaOk: mail,
        },
      ],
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

  const channels: { icon: string; name: string; state: string; tone: 'ok' | 'warn' | 'mute'; note: string; target: string }[] = [
    {
      icon: '💬', name: 'WhatsApp', target: 'si-whatsapp',
      state: wa ? 'In use' : data.whatsapp?.enabled ? 'Incomplete' : 'Off', tone: wa ? 'ok' : data.whatsapp?.enabled ? 'warn' : 'mute',
      note: wa ? 'Codes for mobile numbers go here first.' : 'Optional. No DLT needed.',
    },
    {
      icon: '📱', name: 'SMS', target: 'si-sms',
      state: sms ? (wa ? 'Backup' : 'In use') : 'Not set up', tone: sms ? 'ok' : wa ? 'mute' : 'warn',
      note: sms ? smsName : wa ? 'Optional while WhatsApp is on.' : 'Testing only: codes go to the server log.',
    },
    {
      icon: '✉️', name: 'Email', target: 'si-mail',
      state: mail ? 'In use' : 'Not set up', tone: mail ? 'ok' : 'warn',
      note: mail ? mailProv || 'SMTP' : 'Needed for email codes and the welcome email.',
    },
  ]

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Sign-in at a glance</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>First how codes reach people, then each switch and where its code goes.</p>
        </div>
      </div>

      <div className="si-sub">How codes reach people</div>
      <div className="si-channels">
        {channels.map((c) => (
          <button key={c.name} type="button" className="si-channel" onClick={() => go(c.target)}>
            <span className="si-ch-top"><span className="si-ch-icon" aria-hidden>{c.icon}</span><b>{c.name}</b><span className={`pill ${c.tone}`}>{c.state}</span></span>
            <small className="muted">{c.note}</small>
            <span className="si-ch-go">Set up ↓</span>
          </button>
        ))}
      </div>
      <p className="muted si-order">Codes to a mobile number go by <b>{mobileOk ? mobileVia : '– nothing set up yet'}</b>. Codes to an email go by <b>{mail ? 'email' : '– nothing set up yet'}</b>.</p>

      {groups.map((g) => (
        <div key={g.title}>
          <div className="si-sub">{g.title}</div>
          <div className="si-list">
            {g.rows.map((r) => (
              <div key={r.key} className="si-row">
                <div className="si-main">
                  <div className="si-title"><b>{r.title}</b>{r.on !== r.def && <span className="si-changed" title={`Default: ${r.def ? 'On' : 'Off'}`}>changed</span>}</div>
                  <p className="muted">{r.what}</p>
                  <div className="si-uses"><span className={r.viaOk ? 'si-via' : 'si-via bad'}>{r.viaOk ? `➜ ${r.key === 'welcome_email' ? 'Sent by' : 'Code goes by'} ${r.via}` : `⚠ Nothing is set up to send ${r.key === 'welcome_email' ? 'it' : 'the code'}`}</span></div>
                  {(r.locked || r.blocked) && <small className="muted">{r.locked ?? r.blocked}</small>}
                </div>
                <div className="si-toggle">
                  <span className={`pill ${r.on ? 'ok' : 'mute'}`}>{r.on ? 'On' : 'Off'}</span>
                  <button type="button" role="switch" aria-checked={r.on} aria-label={r.title} disabled={!!busy || !!r.locked || !!r.blocked}
                    className={`switch ${r.on ? 'on' : ''}`} onClick={() => flip(r.key, r.on)}><i /></button>
                </div>
              </div>
            ))}
          </div>
        </div>
      ))}

      <div className="si-sub">Other ways in</div>
      <div className="si-others">
        <span className="pill ok">Password: always on</span>
        <button type="button" className={`pill ${data.google_enabled ? 'ok' : 'mute'}`} onClick={() => go('si-google')}>Google: {data.google_enabled ? 'on' : 'off'}</button>
        <button type="button" className={`pill ${data.apple_enabled ? 'ok' : 'mute'}`} onClick={() => go('si-apple')}>Apple (iPhone): {data.apple_enabled ? 'on' : 'off'}</button>
        <span className="pill info">New memberships: {data.membership_needs_approval ? 'need approval' : 'approved at once'}</span>
      </div>
      <ErrorBox error={err} />
    </section>
  )
}
