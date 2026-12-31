import { useEffect, useState, type FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import AreaPicker from '../components/AreaPicker'
import DirectEmail from '../components/DirectEmail'
import { Empty, ErrorBox, Skeleton } from '../components/ui'
import { fmtNum, fmtTime } from '../format'
import { useFetch } from '../useFetch'

interface Campaign {
  id: number; subject: string; body: string; button_label: string | null; button_url: string | null
  group: string; area: string; status: 'sending' | 'sent' | 'cancelled'
  recipients: number; sent: number; failed: number; skipped: number; sent_by: string | null; at: string; finished_at: string | null
}
interface Info {
  groups: { key: string; label: string }[]
  national: boolean
  mail_ready: boolean
  opted_in: number
  with_email: number
  welcome: boolean
  digest: boolean
  history: Campaign[]
}
interface Preview { people: number; opted_in: number }

const STATUS: Record<Campaign['status'], [string, string]> = {
  sending: ['warn', 'Sending'], sent: ['ok', 'Sent'], cancelled: ['mute', 'Cancelled'],
}

/** Email announcements: news and events by email, only to members who switched on “Email me updates”. */
export default function EmailUpdates() {
  const { data, error, reload } = useFetch<Info>('/admin/email-campaigns')
  const { me, can } = useAuth()
  const empty = { subject: '', body: '', button_label: '', button_url: '' }
  const [f, setF] = useState({ group: 'everyone', area: me?.roles[0]?.org_unit ? String(me.roles[0].org_unit.id) : '', ...empty })
  const [count, setCount] = useState<Preview | null>(null)
  const [counting, setCounting] = useState(false)
  const [busy, setBusy] = useState<'send' | 'test' | 'welcome' | 'digest' | number | null>(null)
  const [testTo, setTestTo] = useState('')
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')
  const [mode, setMode] = useState<'group' | 'people'>(() => (new URLSearchParams(window.location.search).get('to') === 'people' ? 'people' : 'group'))

  useEffect(() => {
    let stop = false
    setCounting(true)
    const t = setTimeout(async () => {
      try {
        const r = await api.post<Preview>('/admin/email-campaigns/preview', { group: f.group, org_unit_id: f.area ? Number(f.area) : null })
        if (!stop) setCount(r.data)
      } catch (x) { if (!stop) { setCount(null); setErr(x) } } finally { if (!stop) setCounting(false) }
    }, 250)
    return () => { stop = true; clearTimeout(t) }
  }, [f.group, f.area])

  // While something is sending, refresh the numbers every 20 seconds.
  const sending = data?.history.some((h) => h.status === 'sending')
  useEffect(() => {
    if (!sending) return
    const t = setInterval(reload, 20000)
    return () => clearInterval(t)
  }, [sending, reload])

  const payload = () => ({
    group: f.group, org_unit_id: f.area ? Number(f.area) : null,
    subject: f.subject.trim(), body: f.body.trim(),
    button_label: f.button_url.trim() ? (f.button_label.trim() || 'Open') : null,
    button_url: f.button_url.trim() || null,
  })

  async function send(e: FormEvent) {
    e.preventDefault()
    if (!count || count.opted_in === 0) return
    if (!window.confirm(`Email "${f.subject.trim()}" to ${fmtNum(count.opted_in)} ${count.opted_in === 1 ? 'member' : 'members'}? It cannot be taken back once sent.`)) return
    setBusy('send'); setErr(null); setMsg('')
    try {
      const r = await api.post<Campaign>('/admin/email-campaigns', payload())
      setMsg(`Sending to ${fmtNum(r.data.recipients)} members. About 100 emails go out every minute.`)
      setF({ ...f, ...empty })
      reload()
    } catch (x) { setErr(x) } finally { setBusy(null) }
  }
  async function test() {
    setBusy('test'); setErr(null); setMsg('')
    try { setMsg((await api.post<{ message: string }>('/admin/email-campaigns/test', { ...payload(), to: testTo.trim() || null })).data.message) } catch (x) { setErr(x) } finally { setBusy(null) }
  }
  async function cancel(c: Campaign) {
    if (!window.confirm(`Stop sending "${c.subject}"? Emails already sent cannot be taken back.`)) return
    setBusy(c.id); setErr(null)
    try { await api.post(`/admin/email-campaigns/${c.id}/cancel`); reload() } catch (x) { setErr(x) } finally { setBusy(null) }
  }
  async function digest(on: boolean) {
    setBusy('digest'); setErr(null)
    try { await api.put('/admin/email-campaigns/digest', { on }); reload() } catch (x) { setErr(x) } finally { setBusy(null) }
  }

  async function welcome(on: boolean) {
    setBusy('welcome'); setErr(null)
    try { await api.put('/admin/email-campaigns/welcome', { on }); reload() } catch (x) { setErr(x) } finally { setBusy(null) }
  }

  if (!data) return <main className="content"><h1>Email announcements</h1><ErrorBox error={error} />{!error && <section className="card"><Skeleton rows={5} /></section>}</main>
  const ready = data.mail_ready && f.subject.trim().length >= 3 && f.body.trim().length >= 10 && !!count && count.opted_in > 0
  const paras = f.body.trim() ? f.body.trim().split(/\n{2,}/) : ['Your message appears here. Leave an empty line between paragraphs.']

  return (
    <main className="content">
      <div className="page-head">
        <div>
          <h1>Email announcements</h1>
          <p className="muted" style={{ margin: '4px 0 0' }}>{mode === 'people' ? 'A message to the members you pick or the email addresses you type, sent straight away.' : <>News and events by email. Only members with <b>“Email me updates”</b> on get them, and every email has an unsubscribe link.</>}</p>
        </div>
      </div>

      {!data.mail_ready && (
        <div className="card notify-warn">Email is not set up yet, so nothing can be sent. <Link to="/settings">Set up email in Settings → Sign-in & members →</Link></div>
      )}

      <div className="chips" role="tablist" style={{ marginBottom: 16 }}>
        <button type="button" role="tab" aria-selected={mode === 'group'} className={`chip ${mode === 'group' ? 'on' : ''}`} onClick={() => setMode('group')}>📣 Announcement to a group</button>
        <button type="button" role="tab" aria-selected={mode === 'people'} className={`chip ${mode === 'people' ? 'on' : ''}`} onClick={() => setMode('people')}>✉ Email specific people</button>
      </div>

      {mode === 'people' ? <DirectEmail /> : <>
      <div className="stats-row" style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(180px, 1fr))', gap: 12, marginBottom: 16 }}>
        <div className="card"><span className="muted" style={{ fontSize: 13 }}>Members opted in</span><div style={{ fontSize: 26, fontWeight: 800 }}>{fmtNum(data.opted_in)}</div></div>
        <div className="card"><span className="muted" style={{ fontSize: 13 }}>Accounts with an email</span><div style={{ fontSize: 26, fontWeight: 800 }}>{fmtNum(data.with_email)}</div></div>
        {can('settings.manage') && <div className="card">
          <span className="muted" style={{ fontSize: 13 }}>Welcome email</span>
          <label className="toolbar" style={{ marginTop: 6, gap: 10, cursor: 'pointer' }}>
            <input type="checkbox" style={{ width: 18, height: 18, accentColor: '#E8650C' }} checked={data.welcome} disabled={busy === 'welcome'} onChange={(e) => welcome(e.target.checked)} />
            <span style={{ fontSize: 14 }}>Send once when a membership is approved</span>
          </label>
        </div>}
        {can('settings.manage') && <div className="card">
          <span className="muted" style={{ fontSize: 13 }}>Weekly digest</span>
          <label className="toolbar" style={{ marginTop: 6, gap: 10, cursor: 'pointer' }}>
            <input type="checkbox" style={{ width: 18, height: 18, accentColor: '#E8650C' }} checked={data.digest} disabled={busy === 'digest'} onChange={(e) => digest(e.target.checked)} />
            <span style={{ fontSize: 14 }}>Every Sunday 9 AM: top posts and new circulars from each member's prant</span>
          </label>
        </div>}
      </div>

      <div className="notify-grid">
        <form className="card notify-form" onSubmit={send}>
          <div className="field">
            <label>Send to</label>
            <div className="notify-groups" role="radiogroup" aria-label="Who gets it">
              {data.groups.map((g) => (
                <button type="button" role="radio" aria-checked={f.group === g.key} key={g.key} className={`notify-group ${f.group === g.key ? 'on' : ''}`} onClick={() => setF({ ...f, group: g.key })}>
                  <b>{g.label}</b>
                </button>
              ))}
            </div>
          </div>
          <div className="field">
            <label htmlFor="em-area">Area</label>
            <AreaPicker id="em-area" value={f.area} onChange={(v) => setF({ ...f, area: v })} />
          </div>
          <div className="field">
            <label htmlFor="em-subject">Subject</label>
            <input id="em-subject" className="input" required minLength={3} maxLength={150} value={f.subject} placeholder="e.g. Registrations open for the 72nd Rashtriya Adhiveshan" onChange={(e) => setF({ ...f, subject: e.target.value })} />
          </div>
          <div className="field">
            <label htmlFor="em-body">Message <span className="muted">({f.body.length}/5000 · empty line = new paragraph)</span></label>
            <textarea id="em-body" className="input" required minLength={10} maxLength={5000} rows={8} value={f.body} placeholder="Write your announcement. Links like https://abvpconnect.org become clickable." onChange={(e) => setF({ ...f, body: e.target.value })} />
          </div>
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 2fr', gap: 12 }}>
            <div className="field">
              <label htmlFor="em-bl">Button text <span className="muted">(optional)</span></label>
              <input id="em-bl" className="input" maxLength={40} value={f.button_label} placeholder="Register now" onChange={(e) => setF({ ...f, button_label: e.target.value })} />
            </div>
            <div className="field">
              <label htmlFor="em-bu">Button link</label>
              <input id="em-bu" className="input" type="url" maxLength={500} value={f.button_url} placeholder="https://abvpconnect.org/events" onChange={(e) => setF({ ...f, button_url: e.target.value })} />
            </div>
          </div>

          <div className="field">
            <label htmlFor="em-test">Send a test first</label>
            <div style={{ display: 'flex', gap: 8 }}>
              <input id="em-test" className="input" type="email" placeholder={me?.email ? `${me.email} (your email)` : 'you@example.com'} value={testTo} onChange={(e) => setTestTo(e.target.value)} />
              <button type="button" className="btn" disabled={!!busy || !data.mail_ready || f.subject.trim().length < 3 || f.body.trim().length < 10 || (!testTo.includes('@') && !me?.email)} onClick={test}>{busy === 'test' ? 'Sending…' : 'Send test'}</button>
            </div>
          </div>

          <div className="notify-reach" aria-live="polite">
            {counting ? <span className="muted">Counting…</span> : count && (
              <>
                <b>{fmtNum(count.opted_in)}</b> {count.opted_in === 1 ? 'member' : 'members'} will get it
                <span className="muted"> · {fmtNum(count.people)} in this group, the rest have not switched on email updates</span>
              </>
            )}
          </div>
          <ErrorBox error={err} />
          {msg && <div className="notice" role="status">{msg}</div>}
          <div><button className="btn primary" disabled={!ready || !!busy || counting}>{busy === 'send' ? 'Starting…' : `Email ${count ? fmtNum(count.opted_in) : '…'} ${count?.opted_in === 1 ? 'member' : 'members'}`}</button></div>
        </form>

        <aside className="card notify-preview" aria-label="Preview">
          <span className="muted" style={{ fontSize: 12, fontWeight: 600 }}>How the email looks</span>
          <div className="email-preview">
            <div className="email-head"><img src="/abvp-emblem-r.png?v=3" alt="" width={34} height={34} /><div><b>ABVP Connect</b><small>Akhil Bharatiya Vidyarthi Parishad</small></div></div>
            <div className="email-body">
              <div className="email-subject">{f.subject.trim() || 'Subject'}</div>
              <p>Namaste {me?.name?.split(' ')[0] || 'Karyakarta'} 🙏</p>
              {paras.map((p, i) => <p key={i} style={{ whiteSpace: 'pre-wrap' }}>{p}</p>)}
              {f.button_url.trim() && <span className="email-btn">{f.button_label.trim() || 'Open'}</span>}
              <small className="muted" style={{ display: 'block' }}>You get this email because you switched on “Email me updates”. <u>Unsubscribe</u></small>
            </div>
          </div>
        </aside>
      </div>

      <section className="card" style={{ marginTop: 18 }}>
        <h3 style={{ margin: '0 0 10px' }}>Sent before</h3>
        {data.history.length === 0 && <Empty>No email announcements yet.</Empty>}
        <div className="notify-history">
          {data.history.map((h) => {
            const [tone, label] = STATUS[h.status]
            const done = h.sent + h.failed + h.skipped
            return (
              <article key={h.id}>
                <div className="toolbar" style={{ justifyContent: 'space-between' }}>
                  <b>{h.subject}</b>
                  <span className="muted" style={{ fontSize: 12.5 }}>{fmtTime(h.at)}{h.sent_by ? ` · ${h.sent_by}` : ''}</span>
                </div>
                <p style={{ margin: '4px 0', whiteSpace: 'pre-wrap' }}>{h.body.length > 280 ? h.body.slice(0, 280) + '…' : h.body}</p>
                <div className="toolbar">
                  <span className={`pill ${tone}`}>{label}{h.status === 'sending' ? ` · ${fmtNum(done)} / ${fmtNum(h.recipients)}` : ''}</span>
                  <span className="pill info">{h.group}</span>
                  <span className="pill mute">{h.area}</span>
                  <span className="pill ok">✉ {fmtNum(h.sent)} sent</span>
                  {h.failed > 0 && <span className="pill warn">{fmtNum(h.failed)} failed</span>}
                  {h.skipped > 0 && <span className="pill mute">{fmtNum(h.skipped)} skipped</span>}
                  {h.status === 'sending' && <button type="button" className="btn" style={{ marginLeft: 'auto' }} disabled={busy === h.id} onClick={() => cancel(h)}>Stop sending</button>}
                </div>
              </article>
            )
          })}
        </div>
      </section>
      </>}
    </main>
  )
}
