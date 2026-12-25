import { useEffect, useRef, useState, type FormEvent } from 'react'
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
  history: { id: number; title: string; body: string; image_url: string | null; link: string | null; group: string; area: string; recipients: number; pushed: number | null; push_failed: number | null; sent_by: string | null; at: string }[]
}
interface Preview { people: number; with_app: number }

/** Pages a tapped notification can open (the app opens its own screen; the website its page). */
const PAGES: { path: string; label: string }[] = [
  { path: '/community', label: '🏠 Community feed' },
  { path: '/reels', label: '🎬 Reels' },
  { path: '/live', label: '🔴 Live stream' },
  { path: '/events', label: '📅 Events' },
  { path: '/community/new', label: '✍️ New post / upload a reel' },
  { path: '/me/edit', label: '📝 Edit profile' },
  { path: '/me/journey', label: '🧭 ABVP journey form' },
  { path: '/me/qr', label: '▦ My QR code' },
]
type Opens = 'inbox' | 'page' | 'link'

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
  const [opens, setOpens] = useState<Opens>('inbox')
  const [page, setPage] = useState(PAGES[0].path)
  const [link, setLink] = useState('')
  const [image, setImage] = useState<File | null>(null)
  const [preview, setPreview] = useState<string | null>(null)
  const pickRef = useRef<HTMLInputElement>(null)
  const pick = (x?: File) => {
    if (!x) return
    if (x.size > 8 * 1024 * 1024) { setErr(new Error('The picture can be up to 8 MB.')); return }
    setImage(x); setPreview(URL.createObjectURL(x))
  }
  const target = opens === 'page' ? page : opens === 'link' ? link.trim() : ''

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
      const form = new FormData()
      form.append('group', f.group)
      if (f.area) form.append('org_unit_id', f.area)
      form.append('title', f.title.trim())
      form.append('body', f.body.trim())
      if (target) form.append('link', target)
      if (image) form.append('image', image)
      const r = await api.post<{ recipients: number }>('/admin/broadcasts', form)
      setMsg(`Sent to ${fmtNum(r.data.recipients)} people.${data?.push_on ? ' Phones get it within a minute.' : ''}`)
      setF({ ...f, title: '', body: '' }); setImage(null); setPreview(null); setLink(''); setOpens('inbox')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  if (!data) return <main className="content"><h1>Send notification</h1><ErrorBox error={error} />{!error && <section className="card"><Skeleton rows={5} /></section>}</main>
  const ready = f.title.trim().length >= 3 && f.body.trim().length >= 3 && !!count && count.people > 0 && (opens !== 'link' || link.trim().length > 3)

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

          <div className="field">
            <label>Picture <span className="muted">(optional · shows in the notification on Android and in the app)</span></label>
            <input ref={pickRef} type="file" accept="image/jpeg,image/png,image/webp" hidden onChange={(e) => { pick(e.target.files?.[0]); e.target.value = '' }} />
            <div className="toolbar" style={{ margin: 0 }}>
              <button type="button" className="btn" onClick={() => pickRef.current?.click()}>{image ? 'Change picture' : 'Add picture'}</button>
              {image && <button type="button" className="btn" onClick={() => { setImage(null); setPreview(null) }}>Remove</button>}
              {image && <span className="muted" style={{ fontSize: 12.5 }}>{image.name}</span>}
            </div>
          </div>
          <div className="field">
            <label>When tapped, open</label>
            <div className="chips">
              <button type="button" className={`chip ${opens === 'inbox' ? 'on' : ''}`} onClick={() => setOpens('inbox')}>🔔 Notifications list</button>
              <button type="button" className={`chip ${opens === 'page' ? 'on' : ''}`} onClick={() => setOpens('page')}>📱 A page in the app</button>
              <button type="button" className={`chip ${opens === 'link' ? 'on' : ''}`} onClick={() => setOpens('link')}>🔗 A post, profile, guide page or link</button>
            </div>
            {opens === 'page' && (
              <select className="input" aria-label="Page" value={page} onChange={(e) => setPage(e.target.value)} style={{ marginTop: 8 }}>
                {PAGES.map((p) => <option key={p.path} value={p.path}>{p.label}</option>)}
              </select>
            )}
            {opens === 'link' && (
              <>
                <input className="input" aria-label="Link" style={{ marginTop: 8 }} value={link} placeholder="https://abvpconnect.org/community/post/123" onChange={(e) => setLink(e.target.value)} />
                <small className="muted">Copy the link from the website or the app's Share button. A post (…/community/post/123), a member (…/@username), an event (…/events/5) or a guide page (…/guide/1/food) opens straight in the app. Any other https link opens in the browser.</small>
              </>
            )}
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
                {preview && <img className="notify-pic" src={preview} alt="" />}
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
              {h.image_url && <img className="notify-hist-pic" src={h.image_url} alt="" loading="lazy" />}
              {h.link && <div className="muted" style={{ fontSize: 12.5, wordBreak: 'break-all' }}>Opens: {h.link.replace('https://abvpconnect.org', '') || '/'}</div>}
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
