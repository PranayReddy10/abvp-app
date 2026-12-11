import { useEffect, useMemo, useRef, useState, type FormEvent } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { api, qs } from '../api'
import { VerifiedBadge } from '../components/icons'
import { Avatar, Empty, ErrorBox, Skeleton } from '../components/ui'
import { fmtTime } from '../format'
import { useFetch } from '../useFetch'

interface Row {
  id: number; ticket_no: string; event: { id: number; title: string }; category: string; category_label: string; status: string
  raised_by: string | null; photo_url: string | null; guest: boolean; last: string; last_from_team: boolean; replies: number
  handled_by: string | null; at: string; updated_at: string; waiting_minutes: number | null
}
interface Ticket {
  id: number; ticket_no: string; event: { id: number; title: string }; category: string; category_label: string; message: string
  location: string | null; status: string; closed: boolean; raised_by: string | null; guest: boolean; at: string; resolved_at: string | null
  handled_by: string | null
  replies: { id: number; mine: boolean; by: string | null; from_team: boolean; body: string; at: string }[]
  person: {
    user_id: number | null; name: string | null; member_id: string | null; verified: boolean; photo_url: string | null; mobile: string | null
    email: string | null; place: string | null; guest: boolean; joined: string | null; registration: { status: string } | null; tickets_total: number
  }
  history: { id: number; ticket_no: string; category_label: string; status: string; message: string; event: string; at: string }[]
}
interface Meta {
  counts?: { open: number; in_progress: number; resolved: number }
  events?: { id: number; title: string }[]
  categories?: { key: string; label: string }[]
}

const HELP_STATUS: Record<string, { label: string; tone: string }> = {
  open: { label: 'New', tone: 'warn' },
  in_progress: { label: 'Being handled', tone: 'info' },
  resolved: { label: 'Closed', tone: 'ok' },
}

const VIEWS: [string, string][] = [['active', 'To do'], ['open', 'New'], ['in_progress', 'Being handled'], ['resolved', 'Closed'], ['all', 'All']]

function ago(iso: string): string {
  const m = Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000))
  if (m < 1) return 'now'
  if (m < 60) return `${m} min`
  const h = Math.round(m / 60)
  if (h < 24) return `${h} h`
  return `${Math.round(h / 24)} d`
}

function waText(mobile: string) {
  return `https://wa.me/${mobile.replace(/\D/g, '')}`
}

/**
 * The help desk on its own page: every ticket from every event this admin coordinates, as an
 * inbox. Pick a ticket to read and answer it; the person who raised it and their earlier tickets
 * are on the right.
 */
export default function HelpDesk() {
  const [params, setParams] = useSearchParams()
  const view = params.get('view') ?? 'active'
  const eventId = params.get('event') ?? ''
  const category = params.get('category') ?? ''
  const selected = Number(params.get('id')) || null
  const [q, setQ] = useState(params.get('q') ?? '')

  const set = (k: string, v: string | number | null) => {
    const next = new URLSearchParams(params)
    if (v === null || v === '') next.delete(k)
    else next.set(k, String(v))
    setParams(next, { replace: k !== 'id' })
  }

  const listPath = `/admin/help${qs({ status: view, event_id: eventId || undefined, category: category || undefined, q: params.get('q') || undefined })}`
  const { data: rows, meta, error, reload, loading } = useFetch<Row[]>(listPath)
  const m = meta as Meta

  // New tickets and replies arrive while the desk watches.
  useEffect(() => {
    const t = window.setInterval(reload, 10000)
    return () => window.clearInterval(t)
  }, [reload])

  function search(e: FormEvent) {
    e.preventDefault()
    set('q', q.trim())
  }

  const counts = m.counts ?? { open: 0, in_progress: 0, resolved: 0 }
  const countOf = (v: string) => v === 'active' ? counts.open + counts.in_progress
    : v === 'all' ? counts.open + counts.in_progress + counts.resolved
    : counts[v as keyof typeof counts] ?? 0

  return (
    <main className={`content hd ${selected ? 'has-ticket' : ''}`}>
      <div className="page-head">
        <div>
          <h1>Help desk</h1>
          <p className="muted" style={{ margin: 0 }}>Tickets from delegates and visitors, across all your events. Updates every 10 seconds.</p>
        </div>
      </div>

      <div className="hd-kpis">
        <button className={`hd-kpi warn ${view === 'open' ? 'on' : ''}`} onClick={() => set('view', 'open')}><b>{counts.open}</b><span>New – nobody has answered</span></button>
        <button className={`hd-kpi info ${view === 'in_progress' ? 'on' : ''}`} onClick={() => set('view', 'in_progress')}><b>{counts.in_progress}</b><span>Being handled</span></button>
        <button className={`hd-kpi ok ${view === 'resolved' ? 'on' : ''}`} onClick={() => set('view', 'resolved')}><b>{counts.resolved}</b><span>Closed</span></button>
      </div>

      <div className="hd-filters">
        <div className="chips" role="tablist">
          {VIEWS.map(([k, l]) => (
            <button key={k} role="tab" aria-selected={view === k} className={`chip ${view === k ? 'on' : ''}`} onClick={() => set('view', k)}>
              {l}<span className="hd-chipn">{countOf(k)}</span>
            </button>
          ))}
        </div>
        <div className="hd-tools">
          {(m.events?.length ?? 0) > 1 && (
            <select className="input" value={eventId} onChange={(e) => set('event', e.target.value)} aria-label="Event">
              <option value="">All events</option>
              {m.events!.map((ev) => <option key={ev.id} value={ev.id}>{ev.title}</option>)}
            </select>
          )}
          <select className="input" value={category} onChange={(e) => set('category', e.target.value)} aria-label="Topic">
            <option value="">All topics</option>
            {m.categories?.map((c) => <option key={c.key} value={c.key}>{c.label}</option>)}
          </select>
          <form onSubmit={search} className="hd-search">
            <input className="input" type="search" placeholder="Ticket no., name, phone or words" value={q} onChange={(e) => { setQ(e.target.value); if (!e.target.value) set('q', '') }} aria-label="Search tickets" />
          </form>
        </div>
      </div>

      <ErrorBox error={error} />

      <div className="hd-body">
        <section className="hd-list card" aria-label="Tickets">
          {loading && !rows && <Skeleton rows={6} />}
          {rows?.length === 0 && <Empty>{view === 'active' ? 'All caught up – no tickets waiting.' : 'No tickets here.'}</Empty>}
          {rows?.map((r) => {
            const urgent = r.category === 'medical' && r.status !== 'resolved'
            return (
              <button key={r.id} className={`hd-row ${selected === r.id ? 'on' : ''} ${urgent ? 'urgent' : ''}`} onClick={() => set('id', r.id)}>
                <Avatar name={r.raised_by} src={r.photo_url} size={40} />
                <span className="hd-row-main">
                  <span className="hd-row-top">
                    <b className="hd-name">{r.raised_by ?? 'Someone'}</b>
                    <span className="hd-time" title={fmtTime(r.updated_at)}>{ago(r.updated_at)}</span>
                  </span>
                  <span className="hd-row-meta">
                    <span className="mono">{r.ticket_no}</span>
                    <span className={`pill ${urgent ? 'bad' : 'mute'}`}>{r.category_label}</span>
                    <span className={`pill ${HELP_STATUS[r.status]?.tone}`}>{HELP_STATUS[r.status]?.label ?? r.status}</span>
                    {r.guest && <span className="pill warn" title="Raised without signing in">No account</span>}
                  </span>
                  <span className={`hd-last ${r.last_from_team ? '' : 'them'}`}>{r.last_from_team ? 'You: ' : ''}{r.last}</span>
                  {r.waiting_minutes !== null && r.status === 'open' && r.waiting_minutes >= 15 && <span className="hd-wait">Waiting {ago(r.at)}</span>}
                </span>
              </button>
            )
          })}
        </section>

        {selected ? <TicketView key={selected} id={selected} onClose={() => set('id', null)} onChanged={reload} onOpen={(id) => set('id', id)} />
          : <section className="hd-empty card"><div><b>Pick a ticket</b><p className="muted">The conversation, the person and their earlier tickets open here.</p></div></section>}
      </div>
    </main>
  )
}

function TicketView({ id, onClose, onChanged, onOpen }: { id: number; onClose: () => void; onChanged: () => void; onOpen: (id: number) => void }) {
  const { data: t, error, reload } = useFetch<Ticket>(`/admin/help/${id}`)
  const [text, setText] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const end = useRef<HTMLDivElement>(null)

  useEffect(() => {
    const timer = window.setInterval(reload, 10000)
    return () => window.clearInterval(timer)
  }, [reload])

  const count = t?.replies.length ?? 0
  useEffect(() => { end.current?.scrollIntoView({ block: 'end' }) }, [count])

  const quick = useMemo(() => [
    'We are looking into it and will update you shortly.',
    'A volunteer is on the way to you.',
    'Please come to the help desk near the main gate.',
  ], [])

  async function send(e?: FormEvent) {
    e?.preventDefault()
    if (!text.trim() || busy) return
    setBusy(true)
    try {
      await api.post(`/help/${id}/reply`, { body: text.trim() })
      setText('')
      setErr(null)
      await reload()
      onChanged()
      window.dispatchEvent(new Event('abvp:queue-changed'))
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  async function status(s: string) {
    setBusy(true)
    try {
      await api.patch(`/admin/help/${id}`, { status: s })
      setErr(null)
      await reload()
      onChanged()
      window.dispatchEvent(new Event('abvp:queue-changed'))
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  if (!t) return <section className="hd-ticket card">{error ? <ErrorBox error={error} /> : <Skeleton rows={6} />}</section>
  const p = t.person
  const st = HELP_STATUS[t.status]

  return (
    <>
      <section className="hd-ticket card" aria-label={`Ticket ${t.ticket_no}`}>
        <div className="hd-ticket-head">
          <button className="btn small ghost hd-back" onClick={onClose} aria-label="Back to tickets">←</button>
          <div className="hd-ticket-title">
            <span className="muted"><span className="mono">{t.ticket_no}</span> · {t.event.title}</span>
            <h3>{t.category_label}</h3>
            <span className="hd-ticket-sub">
              <span className={`pill ${st?.tone}`}>{st?.label ?? t.status}</span>
              <span className="muted">Raised {fmtTime(t.at)}{t.handled_by ? ` · handled by ${t.handled_by}` : ''}{t.resolved_at ? ` · closed ${fmtTime(t.resolved_at)}` : ''}</span>
            </span>
          </div>
          <div className="toolbar">
            {t.status === 'open' && <button className="btn small" disabled={busy} onClick={() => status('in_progress')}>I'm on it</button>}
            {t.status !== 'resolved'
              ? <button className="btn small good" disabled={busy} onClick={() => status('resolved')}>Close ticket</button>
              : <button className="btn small" disabled={busy} onClick={() => status('open')}>Reopen</button>}
          </div>
        </div>

        <div className="hd-thread">
          <div className="chat">
            <div className="bubble them">
              <small className="by">{t.raised_by}</small>
              <span>{t.message}</span>
              {t.location && <small>📍 {t.location}</small>}
              <small>{fmtTime(t.at)}</small>
            </div>
            {t.replies.map((r) => (
              <div key={r.id} className={`bubble ${r.from_team ? 'us' : 'them'}`}>
                {r.from_team && <small className="by">{r.mine ? 'You' : r.by}</small>}
                <span>{r.body}</span>
                <small>{fmtTime(r.at)}</small>
              </div>
            ))}
            {t.closed && <div className="hd-closed">Ticket closed{t.resolved_at ? ` ${fmtTime(t.resolved_at)}` : ''}. The person can reopen it for a week.</div>}
            <div ref={end} />
          </div>
        </div>

        <ErrorBox error={err} />
        {t.closed ? (
          <div className="hd-compose closed">
            <span className="muted">This ticket is closed. Reopen it to send a message.</span>
            <button className="btn small" disabled={busy} onClick={() => status('open')}>Reopen</button>
          </div>
        ) : (
          <form className="hd-compose" onSubmit={send}>
            <div className="hd-quick">
              {quick.map((s) => <button type="button" key={s} className="chip" onClick={() => setText(s)}>{s}</button>)}
            </div>
            <div className="hd-compose-row">
              <textarea className="input" rows={2} maxLength={1000} placeholder={`Reply to ${p.name ?? 'them'}…`} value={text}
                onChange={(e) => setText(e.target.value)}
                onKeyDown={(e) => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); send() } }} aria-label="Reply" />
              <button className="btn primary" disabled={!text.trim() || busy}>Send</button>
            </div>
            <small className="muted">Enter to send · Shift + Enter for a new line. They get a phone alert.</small>
          </form>
        )}
      </section>

      <aside className="hd-person card" aria-label="Person">
        <div className="hd-person-top">
          <Avatar name={p.name} src={p.photo_url} size={64} />
          <div>
            <b className="hd-person-name">{p.name}{p.verified && <VerifiedBadge />}</b>
            {p.member_id && <span className="mono muted">{p.member_id}</span>}
            {p.guest && <span className="pill warn">No account</span>}
          </div>
        </div>
        <dl className="hd-facts">
          {p.mobile && <><dt>Phone</dt><dd><a className="mono" href={`tel:${p.mobile}`}>{p.mobile}</a> · <a href={waText(p.mobile)} target="_blank" rel="noreferrer">WhatsApp</a></dd></>}
          {p.email && <><dt>Email</dt><dd><a href={`mailto:${p.email}`}>{p.email}</a></dd></>}
          {p.place && <><dt>Unit</dt><dd>{p.place}</dd></>}
          {!p.guest && <><dt>Delegate</dt><dd>{p.registration ? <span className={`pill ${p.registration.status === 'registered' ? 'ok' : 'mute'}`}>{p.registration.status === 'registered' ? 'Registered' : p.registration.status}</span> : <span className="muted">Not registered for this event</span>}</dd></>}
          {p.joined && <><dt>On the app since</dt><dd>{new Date(p.joined).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' })}</dd></>}
        </dl>
        {p.user_id && <Link className="btn small" to={`/people/${p.user_id}`}>Open full profile</Link>}

        <h4 className="hd-h4">Tickets from {p.guest ? 'this number' : 'this person'} <span className="muted">· {p.tickets_total}</span></h4>
        {t.history.length === 0 && <p className="muted" style={{ margin: 0 }}>This is their first ticket.</p>}
        <div className="hd-history">
          {t.history.map((h) => (
            <button key={h.id} className="hd-hist" onClick={() => onOpen(h.id)}>
              <span className="hd-row-top"><span className="mono">{h.ticket_no}</span><span className={`pill ${HELP_STATUS[h.status]?.tone}`}>{HELP_STATUS[h.status]?.label}</span></span>
              <b>{h.category_label}</b>
              <span className="muted">{h.message}</span>
              <small className="muted">{fmtTime(h.at)} · {h.event}</small>
            </button>
          ))}
        </div>
      </aside>
    </>
  )
}
