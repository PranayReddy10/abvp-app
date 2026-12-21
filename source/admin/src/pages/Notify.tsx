import { useEffect, useState, type FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import AreaPicker from '../components/AreaPicker'
import { Empty, ErrorBox, Skeleton } from '../components/ui'
import { fmtNum, fmtTime } from '../format'
import { useFetch } from '../useFetch'

interface Info {
  groups: { key: string; label: string }[]
  national: boolean
  push_on: boolean
  history: { id: number; title: string; body: string; group: string; area: string; recipients: number; pushed: number | null; push_failed: number | null; sent_by: string | null; at: string }[]
}
interface Preview { people: number; with_app: number }

const HINTS: Record<string, string> = {
  everyone: 'Every active account in the area.',
  verified: 'Only members with the blue tick.',
  delegates: 'Confirmed delegates of the current conference.',
  volunteers: 'Conference teams, ghats and event staff.',
  admins: 'People with a role or responsibility in the admin panel.',
}

/** Send notification: a message to a group in your area, on their phone and in the app. */
export default function Notify() {
  const { data, error, reload } = useFetch<Info>('/admin/broadcasts')
  const { me } = useAuth()
  const [f, setF] = useState({ group: 'everyone', area: me?.roles[0]?.org_unit ? String(me.roles[0].org_unit.id) : '', title: '', body: '' })
  const [count, setCount] = useState<Preview | null>(null)
  const [counting, setCounting] = useState(false)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')

  // Count who it reaches whenever the choice changes.
  useEffect(() => {
    let stop = false
    setCounting(true)
    const t = setTimeout(async () => {
      try {
        const r = await api.post<Preview>('/admin/broadcasts/preview', { group: f.group, org_unit_id: f.area ? Number(f.area) : null })
        if (!stop) { setCount(r.data); setErr(null) }
      } catch (x) { if (!stop) { setCount(null); setErr(x) } } finally { if (!stop) setCounting(false) }
    }, 250)
    return () => { stop = true; clearTimeout(t) }
  }, [f.group, f.area])

  async function send(e: FormEvent) {
    e.preventDefault()
    if (!count || count.people === 0) return
    if (!window.confirm(`Send "${f.title.trim()}" to ${fmtNum(count.people)} ${count.people === 1 ? 'person' : 'people'}? It cannot be taken back.`)) return
    setBusy(true); setErr(null); setMsg('')
    try {
      const r = await api.post<{ recipients: number }>('/admin/broadcasts', { group: f.group, org_unit_id: f.area ? Number(f.area) : null, title: f.title.trim(), body: f.body.trim() })
      setMsg(`Sent to ${fmtNum(r.data.recipients)} people.${data?.push_on ? ' Phones get it within a minute.' : ''}`)
      setF({ ...f, title: '', body: '' })
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  if (!data) return <main className="content"><h1>Send notification</h1><ErrorBox error={error} />{!error && <section className="card"><Skeleton rows={5} /></section>}</main>
  const ready = f.title.trim().length >= 3 && f.body.trim().length >= 3 && !!count && count.people > 0

  return (
    <main className="content">
      <div className="page-head">
        <div>
          <h1>Send notification</h1>
          <p className="muted" style={{ margin: '4px 0 0' }}>A message to a group of people{data.national ? '' : ' in your area'}. It shows on their phone and in the app’s notifications.</p>
        </div>
      </div>

      {!data.push_on && (
        <div className="card notify-warn">
          Phone push is not switched on yet, so people will see this only inside the app.
          {' '}<Link to="/settings#status">Set up push in Settings →</Link>
        </div>
      )}

      <div className="notify-grid">
        <form className="card notify-form" onSubmit={send}>
          <div className="field">
            <label>Send to</label>
            <div className="notify-groups" role="radiogroup" aria-label="Who gets it">
              {data.groups.map((g) => (
                <button type="button" role="radio" aria-checked={f.group === g.key} key={g.key} className={`notify-group ${f.group === g.key ? 'on' : ''}`} onClick={() => setF({ ...f, group: g.key })}>
                  <b>{g.label}</b><small>{HINTS[g.key]}</small>
                </button>
              ))}
            </div>
          </div>
          <div className="field">
            <label htmlFor="nt-area">Area</label>
            <AreaPicker id="nt-area" value={f.area} onChange={(v) => setF({ ...f, area: v })} />
          </div>
          <div className="field">
            <label htmlFor="nt-title">Title</label>
            <input id="nt-title" className="input" required minLength={3} maxLength={120} value={f.title} placeholder="e.g. Rally tomorrow at 10 am" onChange={(e) => setF({ ...f, title: e.target.value })} />
          </div>
          <div className="field">
            <label htmlFor="nt-body">Message <span className="muted">({f.body.length}/1000)</span></label>
            <textarea id="nt-body" className="input" required minLength={3} maxLength={1000} rows={5} value={f.body} placeholder="What should people know or do?" onChange={(e) => setF({ ...f, body: e.target.value })} />
          </div>

          <div className="notify-reach" aria-live="polite">
            {counting ? <span className="muted">Counting…</span> : count && (
              <>
                <b>{fmtNum(count.people)}</b> {count.people === 1 ? 'person' : 'people'} will get it
                <span className="muted"> · {fmtNum(count.with_app)} with the app and notifications on</span>
              </>
            )}
          </div>
          <ErrorBox error={err} />
          {msg && <div className="notice" role="status">{msg}</div>}
          <div><button className="btn primary" disabled={!ready || busy || counting}>{busy ? 'Sending…' : `Send to ${count ? fmtNum(count.people) : '…'}`}</button></div>
        </form>

        <aside className="card notify-preview" aria-label="Preview">
          <span className="muted" style={{ fontSize: 12, fontWeight: 600 }}>How it looks on a phone</span>
          <div className="notify-phone">
            <div className="notify-bubble">
              <img src="/abvp-emblem-r.png?v=3" alt="" width={34} height={34} />
              <div>
                <small>ABVP Connect · now</small>
                <b>{f.title.trim() || 'Title'}</b>
                <p>{f.body.trim() || 'Your message appears here.'}</p>
              </div>
            </div>
          </div>
        </aside>
      </div>

      <section className="card" style={{ marginTop: 18 }}>
        <h3 style={{ margin: '0 0 10px' }}>Sent before</h3>
        {data.history.length === 0 && <Empty>Nothing sent yet.</Empty>}
        <div className="notify-history">
          {data.history.map((h) => (
            <article key={h.id}>
              <div className="toolbar" style={{ justifyContent: 'space-between' }}>
                <b>{h.title}</b>
                <span className="muted" style={{ fontSize: 12.5 }}>{fmtTime(h.at)}{h.sent_by ? ` · ${h.sent_by}` : ''}</span>
              </div>
              <p style={{ margin: '4px 0', whiteSpace: 'pre-wrap' }}>{h.body}</p>
              <div className="toolbar">
                <span className="pill info">{h.group}</span>
                <span className="pill mute">{h.area}</span>
                <span className="pill ok">{fmtNum(h.recipients)} people</span>
                {h.pushed !== null && <span className="pill mute">📱 {fmtNum(h.pushed)} phones{h.push_failed ? ` · ${h.push_failed} failed` : ''}</span>}
              </div>
            </article>
          ))}
        </div>
      </section>
    </main>
  )
}
