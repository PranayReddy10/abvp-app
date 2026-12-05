import { useEffect, useState, type FormEvent } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface M {
  host: string | null; port: number; username: string | null; has_password: boolean; encryption: 'tls' | 'ssl' | 'none'
  from_address: string | null; from_name: string | null; configured: boolean; from_env: boolean
}

/** Settings → Email (SMTP): password-reset codes and other emails go out through this server. */
export default function MailSettings() {
  const { data, error, reload } = useFetch<M>('/admin/settings/mail')
  const [f, setF] = useState({ host: '', port: '465', username: '', password: '', encryption: 'ssl', from_address: '', from_name: 'ABVP Connect' })
  const [to, setTo] = useState('')
  const [busy, setBusy] = useState<'save' | 'test' | 'off' | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')
  useEffect(() => {
    if (data?.configured) setF({ host: data.host ?? '', port: String(data.port), username: data.username ?? '', password: '', encryption: data.encryption, from_address: data.from_address ?? '', from_name: data.from_name ?? '' })
  }, [data])
  if (!data) return <section className="card settings-card"><h3 style={{ margin: 0 }}>Email (SMTP)</h3><ErrorBox error={error} />{!error && <Skeleton rows={4} />}</section>

  const set = (k: keyof typeof f) => (e: { target: { value: string } }) => setF({ ...f, [k]: e.target.value })
  const body = () => ({ ...f, port: Number(f.port) || 587, password: f.password || undefined })

  async function save(e: FormEvent) {
    e.preventDefault()
    setBusy('save'); setErr(null); setMsg('')
    try { await api.put('/admin/settings/mail', body()); setF({ ...f, password: '' }); setMsg('Saved. Password-reset codes can now be sent by email.'); reload() } catch (x) { setErr(x) } finally { setBusy(null) }
  }
  async function test() {
    setBusy('test'); setErr(null); setMsg('')
    try { const r = await api.post<{ message: string }>('/admin/settings/mail/test', { ...body(), to }); setMsg(r.data.message) } catch (x) { setErr(x) } finally { setBusy(null) }
  }
  async function off() {
    if (!confirm('Switch off email sending from these settings?')) return
    setBusy('off'); setErr(null); setMsg('')
    try { await api.put('/admin/settings/mail', { host: null, from_address: null }); setMsg('Email settings removed.'); reload() } catch (x) { setErr(x) } finally { setBusy(null) }
  }

  return (
    <form className="card settings-card" onSubmit={save}>
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Email (SMTP)</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Sends password-reset codes to members who type their email under “Forgot password?”.</p>
        </div>
        <span className={`pill ${data.configured || data.from_env ? 'ok' : 'warn'}`}>{data.configured ? 'On' : data.from_env ? 'On (server .env)' : 'Off'}</span>
      </div>
      <div className="settings-fields">
        <div className="field"><label htmlFor="mh">SMTP server</label>
          <input id="mh" className="input mono" placeholder="smtp.hostinger.com" value={f.host} onChange={set('host')} autoComplete="off" />
        </div>
        <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
          <div className="field"><label htmlFor="mp">Port</label>
            <input id="mp" className="input" inputMode="numeric" value={f.port} onChange={set('port')} />
          </div>
          <div className="field"><label htmlFor="me">Security</label>
            <select id="me" className="input" value={f.encryption} onChange={(e) => setF({ ...f, encryption: e.target.value, port: e.target.value === 'ssl' ? '465' : e.target.value === 'tls' ? '587' : f.port })}>
              <option value="ssl">SSL (port 465)</option>
              <option value="tls">TLS / STARTTLS (port 587)</option>
              <option value="none">None</option>
            </select>
          </div>
        </div>
        <div className="field"><label htmlFor="mu">Username</label>
          <input id="mu" className="input" placeholder="no-reply@abvpconnect.org" value={f.username} onChange={set('username')} autoComplete="off" />
        </div>
        <div className="field"><label htmlFor="mpw">Password</label>
          <input id="mpw" className="input" type="password" autoComplete="new-password" value={f.password} onChange={set('password')}
            placeholder={data.has_password ? 'Saved – type only to replace' : 'The mailbox password'} />
        </div>
        <div className="field"><label htmlFor="mf">From email</label>
          <input id="mf" className="input" type="email" placeholder="no-reply@abvpconnect.org" value={f.from_address} onChange={set('from_address')} />
        </div>
        <div className="field"><label htmlFor="mn">From name</label>
          <input id="mn" className="input" value={f.from_name} onChange={set('from_name')} />
        </div>
        <div className="field"><label htmlFor="mt">Send a test email to</label>
          <div style={{ display: 'flex', gap: 8 }}>
            <input id="mt" className="input" type="email" placeholder="you@example.com" value={to} onChange={(e) => setTo(e.target.value)} />
            <button type="button" className="btn" disabled={!!busy || !to.includes('@') || !f.host || !f.from_address} onClick={test}>{busy === 'test' ? 'Sending…' : 'Send test'}</button>
          </div>
        </div>
      </div>
      <details>
        <summary style={{ cursor: 'pointer', fontWeight: 600 }}>Hostinger email</summary>
        <p className="muted" style={{ fontSize: 13.5, margin: '8px 0 0' }}>hPanel → Emails → create a mailbox such as no-reply@abvpconnect.org. Server <code>smtp.hostinger.com</code>, port 465 with SSL, username = the full email address, password = the mailbox password.</p>
      </details>
      {msg && <div className="notice" role="status">{msg}</div>}
      <ErrorBox error={err} />
      <div className="toolbar">
        <button className="btn primary" disabled={!!busy}>{busy === 'save' ? 'Saving…' : 'Save'}</button>
        {data.configured && <button type="button" className="btn" disabled={!!busy} onClick={off}>Switch off</button>}
      </div>
    </form>
  )
}
