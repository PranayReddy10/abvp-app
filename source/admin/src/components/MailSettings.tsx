import { useEffect, useState, type FormEvent } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface M {
  host: string | null; port: number; username: string | null; has_password: boolean; encryption: 'tls' | 'ssl' | 'none'
  from_address: string | null; from_name: string | null; configured: boolean; from_env: boolean
}

type Provider = 'hostinger' | 'brevo' | 'ses' | 'other'
const SES_REGIONS: [string, string][] = [
  ['ap-south-1', 'Mumbai (ap-south-1)'], ['ap-south-2', 'Hyderabad (ap-south-2)'], ['ap-southeast-1', 'Singapore (ap-southeast-1)'],
  ['us-east-1', 'N. Virginia (us-east-1)'], ['eu-west-1', 'Ireland (eu-west-1)'],
]
const sesHost = (r: string) => `email-smtp.${r}.amazonaws.com`
function providerOf(host: string): Provider {
  if (!host) return 'ses'
  if (host === 'smtp.hostinger.com') return 'hostinger'
  if (host === 'smtp-relay.brevo.com') return 'brevo'
  if (/^email-smtp\.[a-z0-9-]+\.amazonaws\.com$/.test(host)) return 'ses'
  return 'other'
}

/** Settings → Email (SMTP): password-reset codes and other emails go out through this server. */
export default function MailSettings() {
  const { data, error, reload } = useFetch<M>('/admin/settings/mail')
  const [f, setF] = useState({ host: '', port: '465', username: '', password: '', encryption: 'ssl', from_address: '', from_name: 'ABVP Connect' })
  const [to, setTo] = useState('')
  const [prov, setProv] = useState<Provider>('ses')
  const [region, setRegion] = useState('ap-south-1')
  const [busy, setBusy] = useState<'save' | 'test' | 'off' | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')
  useEffect(() => {
    if (data?.configured) {
      setF({ host: data.host ?? '', port: String(data.port), username: data.username ?? '', password: '', encryption: data.encryption, from_address: data.from_address ?? '', from_name: data.from_name ?? '' })
      setProv(providerOf(data.host ?? ''))
      const m = (data.host ?? '').match(/^email-smtp\.([a-z0-9-]+)\.amazonaws\.com$/)
      if (m) setRegion(m[1])
    } else {
      setF((x) => x.host ? x : { ...x, host: sesHost('ap-south-1'), port: '587', encryption: 'tls' })
    }
  }, [data])
  if (!data) return <section className="card settings-card"><h3 style={{ margin: 0 }}>Email (SMTP)</h3><ErrorBox error={error} />{!error && <Skeleton rows={4} />}</section>

  function pick(p: Provider, r = region) {
    setProv(p); setRegion(r)
    if (p === 'ses') setF({ ...f, host: sesHost(r), port: '587', encryption: 'tls' })
    if (p === 'brevo') setF({ ...f, host: 'smtp-relay.brevo.com', port: '587', encryption: 'tls' })
    if (p === 'hostinger') setF({ ...f, host: 'smtp.hostinger.com', port: '465', encryption: 'ssl' })
    if (p === 'other' && prov !== 'other') setF({ ...f, host: '' })
  }
  const userHint = prov === 'ses' ? 'SMTP username from SES (starts with AKIA…)' : prov === 'brevo' ? 'SMTP login, e.g. 8a1b2c001@smtp-brevo.com' : 'no-reply@abvpconnect.org'
  const passHint = prov === 'ses' ? 'SMTP password from SES' : prov === 'brevo' ? 'SMTP key (not your Brevo password)' : 'The mailbox password'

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
      <div className="field"><label>Email provider</label>
        <div className="seg-row" role="radiogroup" aria-label="Email provider">
          {([['ses', 'Amazon SES'], ['brevo', 'Brevo'], ['hostinger', 'Hostinger mail'], ['other', 'Other SMTP']] as [Provider, string][]).map(([k, l]) => (
            <button key={k} type="button" role="radio" aria-checked={prov === k} className={`seg-btn${prov === k ? ' on' : ''}`} onClick={() => pick(k)}>{l}</button>
          ))}
        </div>
      </div>
      <div className="settings-fields">
        {prov === 'ses' && <div className="field"><label htmlFor="mr">SES region</label>
          <select id="mr" className="input" value={region} onChange={(e) => pick('ses', e.target.value)}>
            {SES_REGIONS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}
          </select>
        </div>}
        <div className="field"><label htmlFor="mh">SMTP server</label>
          <input id="mh" className="input mono" placeholder="smtp.example.com" value={f.host} onChange={set('host')} autoComplete="off" readOnly={prov !== 'other'} />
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
          <input id="mu" className="input mono" placeholder={userHint} value={f.username} onChange={set('username')} autoComplete="off" />
        </div>
        <div className="field"><label htmlFor="mpw">Password</label>
          <input id="mpw" className="input" type="password" autoComplete="new-password" value={f.password} onChange={set('password')}
            placeholder={data.has_password ? 'Saved – type only to replace' : passHint} />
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
      {prov === 'ses' && <div className="help-box">
        <b>Set up Amazon SES</b>
        <ol>
          <li>AWS console → <b>Amazon SES</b>, in the region chosen above → <b>Identities → Create identity → Domain</b>: <code>abvpconnect.org</code>. Add the 3 DKIM (CNAME) records it shows in Hostinger → DNS. It turns “Verified” within an hour.</li>
          <li><b>Account dashboard → Request production access</b>. Use case: “Password-reset and sign-in codes for members of our app”. Until approved, SES only sends to email addresses you have verified yourself.</li>
          <li><b>SMTP settings → Create SMTP credentials</b>. Copy the SMTP username and password into the boxes above (they are not your AWS login).</li>
          <li>From email: any address on the verified domain, e.g. <code>no-reply@abvpconnect.org</code>. Save, then send a test.</li>
        </ol>
        <p className="muted" style={{ margin: 0 }}>About $0.10 per 1,000 emails, no monthly fee.</p>
      </div>}
      {prov === 'brevo' && <div className="help-box">
        <b>Set up Brevo</b>
        <ol>
          <li>Brevo → <b>Senders, Domains &amp; Dedicated IPs → Domains</b>: add <code>abvpconnect.org</code> and the DNS records it shows in Hostinger → DNS.</li>
          <li><b>SMTP &amp; API → SMTP</b>: copy the SMTP login and create an SMTP key. Paste them above.</li>
          <li>From email: e.g. <code>no-reply@abvpconnect.org</code>. Save, then send a test.</li>
        </ol>
        <p className="muted" style={{ margin: 0 }}>Free plan: 300 emails a day.</p>
      </div>}
      {prov === 'hostinger' && <div className="help-box">
        <b>Hostinger email</b>
        <p style={{ margin: '6px 0 0' }}>hPanel → Emails → create a mailbox such as no-reply@abvpconnect.org. Username = the full email address, password = the mailbox password.</p>
      </div>}
      {msg && <div className="notice" role="status">{msg}</div>}
      <ErrorBox error={err} />
      <div className="toolbar">
        <button className="btn primary" disabled={!!busy}>{busy === 'save' ? 'Saving…' : 'Save'}</button>
        {data.configured && <button type="button" className="btn" disabled={!!busy} onClick={off}>Switch off</button>}
      </div>
    </form>
  )
}
