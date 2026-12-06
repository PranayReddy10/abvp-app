import { useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface T { admin_two_step: boolean; two_step_channels: { sms: boolean; email: boolean } }

/** Settings → Sign-in → Two-step sign-in for admins: password or Google, then a code by SMS or email. */
export default function TwoStepSettings() {
  const { data, error, reload } = useFetch<T>('/admin/settings/sign-in')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')
  if (!data) return <section className="card settings-card"><h3 style={{ margin: 0 }}>Two-step sign-in for admins</h3><ErrorBox error={error} />{!error && <Skeleton rows={2} />}</section>

  const ch = data.two_step_channels
  const ready = ch.sms || ch.email
  async function toggle() {
    const on = !data!.admin_two_step
    if (!on && !confirm('Switch off two-step sign-in? Admins will sign in with only their password or Google.')) return
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/settings/sign-in', { admin_two_step: on })
      setMsg(on ? 'On. Next time admins sign in with a password or Google, they also enter a code.' : 'Off.')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Two-step sign-in for admins</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Anyone with an admin role who signs in to this panel with a password or Google also types a 6-digit code sent by SMS or email.</p>
        </div>
        <span className={`pill ${data.admin_two_step ? 'ok' : 'mute'}`}>{data.admin_two_step ? 'On' : 'Off'}</span>
      </div>
      <div className="toggle-row">
        <div>
          <b>Ask admins for a code</b>
          <p className="muted" style={{ margin: '2px 0 0', fontSize: 13.5 }}>
            Code goes by {[ch.sms ? 'SMS' : null, ch.email ? 'email' : null].filter(Boolean).join(' or ') || '– nothing set up yet'}.
            Signing in with a code on mobile already proves the phone, so it needs no second code.
          </p>
        </div>
        <button type="button" role="switch" aria-checked={data.admin_two_step} aria-label="Ask admins for a code" disabled={busy || (!ready && !data.admin_two_step)}
          className={`switch ${data.admin_two_step ? 'on' : ''}`} onClick={toggle}><i /></button>
      </div>
      {!ready && <div className="hint-box">Set up SMS (above) or Email (SMTP) first, so the code can reach admins.</div>}
      {msg && <div className="notice" role="status">{msg}</div>}
      <ErrorBox error={err} />
    </section>
  )
}
