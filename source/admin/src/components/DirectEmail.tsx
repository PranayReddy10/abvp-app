import { useEffect, useState, type FormEvent, type KeyboardEvent } from 'react'
import { api } from '../api'
import { Empty, ErrorBox, Skeleton } from './ui'
import { fmtTime } from '../format'
import { useFetch } from '../useFetch'

interface Person { user_id: number; name: string; member_id: string | null; username: string | null; email: string }
interface Sent { id: number; to: string; subject: string; body: string; status: 'sent' | 'failed'; error: string | null; sent_by: string | null; at: string }
interface Info { mail_ready: boolean; max: number; history: Sent[] }

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/

/** Email → Email specific people: pick members or type addresses, write a message, send now. */
export default function DirectEmail() {
  const { data, error, reload } = useFetch<Info>('/admin/direct-emails')
  const [picked, setPicked] = useState<Person[]>([])
  const [emails, setEmails] = useState<string[]>([])
  const [q, setQ] = useState('')
  const [found, setFound] = useState<Person[]>([])
  const [f, setF] = useState({ subject: '', body: '', button_label: '', button_url: '' })
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')

  // Search members as the admin types (not when it is an email address).
  useEffect(() => {
    const t = q.trim()
    if (t.length < 2 || t.includes('@') && EMAIL.test(t)) { setFound([]); return }
    let stop = false
    const h = setTimeout(async () => {
      try {
        const r = await api.get<Person[]>(`/admin/direct-emails/people?q=${encodeURIComponent(t)}`)
        if (!stop) setFound(r.data)
      } catch { if (!stop) setFound([]) }
    }, 250)
    return () => { stop = true; clearTimeout(h) }
  }, [q])

  if (!data) return <><ErrorBox error={error} />{!error && <section className="card"><Skeleton rows={5} /></section>}</>

  const total = picked.length + emails.length
  const full = total >= data.max
  const addEmail = () => {
    const e = q.trim().toLowerCase()
    if (!EMAIL.test(e) || full) return false
    if (!emails.includes(e)) setEmails([...emails, e])
    setQ(''); setFound([])
    return true
  }
  const onKey = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'Enter' || e.key === ',') { e.preventDefault(); if (!addEmail() && found[0] && !full) pick(found[0]) }
  }
  const pick = (p: Person) => {
    if (!picked.some((x) => x.user_id === p.user_id) && !full) setPicked([...picked, p])
    setQ(''); setFound([])
  }
  const ready = data.mail_ready && total > 0 && f.subject.trim().length >= 3 && f.body.trim().length >= 2 && (!f.button_url || !!f.button_label.trim())

  async function send(e: FormEvent) {
    e.preventDefault()
    if (!ready || busy) return
    if (!window.confirm(`Send “${f.subject.trim()}” to ${total} ${total === 1 ? 'person' : 'people'} now?`)) return
    setBusy(true); setErr(null); setMsg('')
    try {
      const r = await api.post<{ message: string }>('/admin/direct-emails', {
        user_ids: picked.map((p) => p.user_id), emails,
        subject: f.subject, body: f.body,
        button_label: f.button_label.trim() || null, button_url: f.button_url.trim() || null,
      })
      setMsg(r.data.message); setPicked([]); setEmails([]); setF({ subject: '', body: '', button_label: '', button_url: '' }); reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <>
      <form className="card notify-form" onSubmit={send} style={{ display: 'grid', gap: 14 }}>
        <div className="field">
          <label htmlFor="de-to">To <span className="muted" style={{ fontWeight: 500 }}>({total}/{data.max})</span></label>
          <div className="de-to">
            {picked.map((p) => (
              <span key={p.user_id} className="de-chip">👤 {p.name}<small>{p.member_id ?? p.email}</small>
                <button type="button" aria-label={`Remove ${p.name}`} onClick={() => setPicked(picked.filter((x) => x.user_id !== p.user_id))}>×</button></span>
            ))}
            {emails.map((m) => (
              <span key={m} className="de-chip">✉ {m}
                <button type="button" aria-label={`Remove ${m}`} onClick={() => setEmails(emails.filter((x) => x !== m))}>×</button></span>
            ))}
            <input id="de-to" value={q} onChange={(e) => setQ(e.target.value)} onKeyDown={onKey} onBlur={() => { addEmail() }} disabled={full}
              placeholder={full ? `At most ${data.max} at a time` : 'Search a member, or type an email and press Enter'} />
          </div>
          {found.length > 0 && (
            <div className="de-found" role="listbox">
              {found.map((p) => (
                <button key={p.user_id} type="button" role="option" aria-selected={false} onMouseDown={(e) => e.preventDefault()} onClick={() => pick(p)}>
                  <b>{p.name}</b><span className="muted">{[p.member_id, p.username ? '@' + p.username : null, p.email].filter(Boolean).join(' · ')}</span>
                </button>
              ))}
            </div>
          )}
          {q.trim().length >= 2 && found.length === 0 && !EMAIL.test(q.trim()) && !q.includes('@') && <small className="muted">No member with an email matches “{q.trim()}”.</small>}
          <small className="muted">Members only appear if they have an email address. You can also type any email address, even for someone not on ABVP Connect.</small>
        </div>
        <div className="field"><label htmlFor="de-sub">Subject</label>
          <input id="de-sub" className="input" maxLength={150} value={f.subject} onChange={(e) => setF({ ...f, subject: e.target.value })} placeholder="Your stay details for the Adhiveshan" /></div>
        <div className="field"><label htmlFor="de-body">Message</label>
          <textarea id="de-body" className="input" rows={7} maxLength={5000} value={f.body} onChange={(e) => setF({ ...f, body: e.target.value })} placeholder={'Write your message. Leave an empty line between paragraphs.\nLinks become clickable.'} /></div>
        <div className="row2">
          <div className="field"><label htmlFor="de-bl">Button text <span className="muted" style={{ fontWeight: 500 }}>(optional)</span></label>
            <input id="de-bl" className="input" maxLength={40} value={f.button_label} onChange={(e) => setF({ ...f, button_label: e.target.value })} placeholder="Open the guide" /></div>
          <div className="field"><label htmlFor="de-bu">Button link</label>
            <input id="de-bu" className="input" value={f.button_url} onChange={(e) => setF({ ...f, button_url: e.target.value })} placeholder="https://abvpconnect.org/…" /></div>
        </div>
        <p className="muted" style={{ margin: 0, fontSize: 13 }}>It starts with “Namaste {'{name}'} 🙏” for members, comes in the ABVP Connect design, and replies go to your own email address.</p>
        <ErrorBox error={err} />
        {msg && <div className="pill ok" style={{ justifySelf: 'start' }}>{msg}</div>}
        <div><button className="btn primary" disabled={!ready || busy}>{busy ? 'Sending…' : `Send to ${total || '…'} ${total === 1 ? 'person' : 'people'}`}</button></div>
      </form>

      <section className="card" style={{ marginTop: 18 }}>
        <h3 style={{ margin: '0 0 10px' }}>Sent before</h3>
        {data.history.length === 0 && <Empty>No emails sent to specific people yet.</Empty>}
        <div className="notify-history">
          {data.history.map((h) => (
            <article key={h.id}>
              <div className="toolbar" style={{ justifyContent: 'space-between' }}>
                <b>{h.subject}</b>
                <span className="muted" style={{ fontSize: 12.5 }}>{fmtTime(h.at)}{h.sent_by ? ` · ${h.sent_by}` : ''}</span>
              </div>
              <p style={{ margin: '4px 0', whiteSpace: 'pre-wrap' }}>{h.body.length > 200 ? h.body.slice(0, 200) + '…' : h.body}</p>
              <div className="toolbar">
                <span className="pill mute">To {h.to}</span>
                {h.status === 'sent' ? <span className="pill ok">✉ Sent</span> : <span className="pill warn" title={h.error ?? ''}>Failed</span>}
              </div>
            </article>
          ))}
        </div>
      </section>
    </>
  )
}
