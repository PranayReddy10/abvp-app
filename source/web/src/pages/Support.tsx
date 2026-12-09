import { AnimatePresence, motion } from 'framer-motion'
import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import { api, ApiError } from '../api'
import { useAuth } from '../auth'
import { ErrorBox, Icon, Orbs, ago, fmtTime, grad } from '../components/ui'
import type { Help, Hub } from '../types'
import { useSeo } from '../seo'
import { track } from '../analytics'
import { useFetch } from '../useFetch'

const CATS: [string, string][] = [['chat', 'General question'], ['stay', 'Stay'], ['food', 'Food'], ['transport', 'Transport'], ['venue', 'Venue or directions'], ['registration', 'Registration'], ['lost', 'Lost and found'], ['medical', 'Medical'], ['other', 'Something else']]
/** Tickets raised without signing in: kept in this browser so the person can come back to them. */
interface GuestTicket { id: number; token: string; eventId: string }
const GUEST_KEY = 'abvp.help.guest'
const GUEST_ME = 'abvp.help.me'
function guestTickets(): GuestTicket[] { try { return JSON.parse(localStorage.getItem(GUEST_KEY) ?? '[]') } catch { return [] } }
function saveGuestTicket(t: GuestTicket) { try { localStorage.setItem(GUEST_KEY, JSON.stringify([t, ...guestTickets().filter((x) => x.id !== t.id)].slice(0, 20))) } catch { /* private mode */ } }
function guestMe(): { name: string; mobile: string; email: string } { try { return { name: '', mobile: '', email: '', ...JSON.parse(localStorage.getItem(GUEST_ME) ?? '{}') } } catch { return { name: '', mobile: '', email: '' } } }

const STATUS: Record<string, [string, string]> = { open: ['New', 'var(--deep)'], in_progress: ['Being handled', 'var(--info)'], resolved: ['Closed', 'var(--muted)'], closed: ['Closed', 'var(--muted)'] }
const isClosed = (h: Help) => h.closed ?? h.status === 'resolved'
const errCode = (x: unknown) => (x instanceof ApiError ? x.code : undefined)

function Chat({ helpId, token, onBack, onNew }: { helpId: number; token?: string; onBack: () => void; onNew?: () => void }) {
  const id = helpId
  const [reopening, setReopening] = useState(false)
  const [h, setH] = useState<Help | null>(null)
  const [text, setText] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const end = useRef<HTMLDivElement>(null)

  const load = useCallback(async () => {
    if (!id) return
    try { setH((await api.get<Help>(token ? `/public/help/${id}?token=${encodeURIComponent(token)}` : `/help/${id}`)).data) } catch { /* next poll retries */ }
  }, [id, token])
  useEffect(() => { load(); const t = setInterval(() => { if (!document.hidden) load() }, 10000); return () => clearInterval(t) }, [load])
  useEffect(() => { end.current?.scrollIntoView({ behavior: 'smooth' }) }, [h?.replies.length])

  async function send(e: FormEvent) {
    e.preventDefault()
    if (!text.trim()) return
    setBusy(true); setErr(null)
    try {
      const r = await api.post<Help>(token ? `/public/help/${id}/reply` : `/help/${id}/reply`, token ? { token, body: text.trim() } : { body: text.trim() })
      setH(r.data); setText('')
    } catch (x) {
      // Closed while the page was open: show the closed view instead of an error.
      if (errCode(x) === 'TICKET_CLOSED') load(); else setErr(x)
    } finally { setBusy(false) }
  }

  async function reopen(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setErr(null)
    try {
      const body = text.trim() || null
      const r = await api.post<Help>(token ? `/public/help/${id}/reopen` : `/help/${id}/reopen`, token ? { token, body } : { body })
      setH(r.data); setText(''); setReopening(false)
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  const closed = h ? isClosed(h) : false

  const msgs = h ? [{ id: 0, mine: true, by: null, body: h.message, at: h.at, from_team: false }, ...h.replies] : []
  return (
    <div className="chat">
      <div className="chat-head">
        <button className="icon-btn" onClick={onBack} aria-label="Back"><Icon name="back" /></button>
        <span style={{ width: 44, height: 44, borderRadius: 22, display: 'grid', placeItems: 'center', color: '#fff', background: grad('support') }}><Icon name="support" /></span>
        <div style={{ minWidth: 0 }}>
          <b>{h?.ticket_no ? `${h.ticket_no}  ·  ${h.category_label}` : 'Help desk'}</b>
          {h && <div style={{ fontSize: 13, color: STATUS[h.status]?.[1] }}>{STATUS[h.status]?.[0]}</div>}
        </div>
      </div>
      <div className="chat-body">
        {!h && <p className="muted" style={{ margin: 'auto' }}>Loading…</p>}
        <AnimatePresence initial={false}>
          {msgs.map((m) => (
            <motion.div key={`${m.id}-${m.at}`} className={`bubble ${m.mine ? 'me' : 'them'}`} initial={{ opacity: 0, x: m.mine ? 20 : -20 }} animate={{ opacity: 1, x: 0 }}>
              {m.from_team && <span className="by">{m.by}</span>}
              {m.body}<small>{fmtTime(m.at)}</small>
            </motion.div>
          ))}
        </AnimatePresence>
        {!closed && msgs.length > 0 && msgs.every((m) => m.mine) && <p className="muted" style={{ textAlign: 'center', fontSize: 13 }}>Sent. A volunteer will reply here soon{token ? ' – or call you on the number you gave' : ''}.</p>}
        <div ref={end} />
      </div>
      {h && closed ? (
        reopening ? (
          <form className="chat-closed" onSubmit={reopen}>
            <ErrorBox error={err} />
            <b>Reopen {h.ticket_no ?? 'this ticket'}</b>
            <span className="muted">Tell the help desk what is still wrong (optional).</span>
            <textarea className="input" rows={3} maxLength={1000} value={text} onChange={(e) => setText(e.target.value)} aria-label="Why reopen" placeholder="It is still not sorted because…" />
            <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end' }}>
              <button type="button" className="btn ghost sm" onClick={() => { setReopening(false); setErr(null) }}>Cancel</button>
              <button className="btn primary sm" disabled={busy}>{busy ? 'Reopening…' : 'Reopen ticket'}</button>
            </div>
          </form>
        ) : (
          <div className="chat-closed">
            <ErrorBox error={err} />
            <b><Icon name="check" size={16} /> This ticket is closed</b>
            <span className="muted">{h.can_reopen
              ? 'The help desk marked it as sorted. Still need help with the same thing? Reopen it. For something new, raise a new ticket.'
              : 'It was closed more than a week ago, so it can no longer be reopened. Raise a new ticket if you still need help.'}</span>
            <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
              {h.can_reopen && <button className="btn primary sm" onClick={() => setReopening(true)}>Reopen ticket</button>}
              {onNew && <button className={`btn sm ${h.can_reopen ? 'ghost' : 'primary'}`} onClick={onNew}>Raise a new ticket</button>}
            </div>
          </div>
        )
      ) : (
        <form className="chat-input" onSubmit={send}>
          <ErrorBox error={err} />
          <input className="input" placeholder="Type a message" value={text} onChange={(e) => setText(e.target.value)} maxLength={1000} aria-label="Message" disabled={!h} />
          <button className="btn primary" disabled={busy || !text.trim()} aria-label="Send"><Icon name="send" size={18} /></button>
        </form>
      )}
    </div>
  )
}

function Ticket({ eventId, guest, startCat = 'chat', onDone, onBack }: { eventId: string; guest: boolean; startCat?: string; onDone: (id: number, token?: string) => void; onBack: () => void }) {
  const [cat, setCat] = useState(startCat)
  const [who, setWho] = useState(guestMe)
  const [msg, setMsg] = useState('')
  const [where, setWhere] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  return (
    <motion.form className="card" style={{ display: 'grid', gap: 16, maxWidth: 680 }} initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }}
      onSubmit={async (e) => {
        e.preventDefault(); setBusy(true); setErr(null)
        try {
          if (guest) {
            const r = await api.post<Help & { token: string }>(`/public/events/${eventId}/help`, { name: who.name, mobile: who.mobile, email: who.email || null, category: cat, message: msg, location: where || null })
            try { localStorage.setItem(GUEST_ME, JSON.stringify(who)) } catch { /* private mode */ }
            saveGuestTicket({ id: r.data.id, token: r.data.token, eventId })
            track('help_request', { type: 'ticket', category: cat, guest: true })
            onDone(r.data.id, r.data.token)
          } else {
            const r = await api.post<Help>(`/events/${eventId}/help`, { category: cat, message: msg, location: where || null }); track('help_request', { type: 'ticket', category: cat }); onDone(r.data.id)
          }
        } catch (x) { setErr(x) } finally { setBusy(false) }
      }}>
      <div style={{ display: 'flex', gap: 10, alignItems: 'center' }}><button type="button" className="icon-btn" onClick={onBack} aria-label="Back"><Icon name="back" /></button><h2 style={{ fontSize: 24, fontWeight: 800 }}>Ask the help desk</h2></div>
      <span className="muted" style={{ marginTop: -8 }}>Every question gets a ticket number, so you and the help desk can follow it until it is sorted.</span>
      <ErrorBox error={err} />
      {guest && (
        <fieldset className="guest-fields">
          <legend>Your details – so the help desk can reach you</legend>
          <div className="field"><label htmlFor="g-name">Your name *</label><input id="g-name" className="input" required minLength={2} maxLength={100} autoComplete="name" value={who.name} onChange={(e) => setWho({ ...who, name: e.target.value })} /></div>
          <div className="row2">
            <div className="field"><label htmlFor="g-mob">Mobile number *</label><input id="g-mob" className="input" required inputMode="tel" autoComplete="tel" placeholder="98480 12345" maxLength={16} value={who.mobile} onChange={(e) => setWho({ ...who, mobile: e.target.value })} /></div>
            <div className="field"><label htmlFor="g-mail">Email (optional)</label><input id="g-mail" className="input" type="email" autoComplete="email" maxLength={190} value={who.email} onChange={(e) => setWho({ ...who, email: e.target.value })} /></div>
          </div>
          <small className="muted">No account needed. Only the help desk sees your number.</small>
        </fieldset>
      )}
      <div className="field"><label>Topic</label><div className="chips">{CATS.map(([k, l]) => <button type="button" key={k} className={`chip-btn ${cat === k ? 'on' : ''}`} onClick={() => setCat(k)}>{l}</button>)}</div></div>
      {cat === 'medical' && <div className="error" style={{ display: 'flex', gap: 12, alignItems: 'center' }}>For a medical emergency call 108 now. This also alerts the event team.<a className="btn sm" href="tel:108" style={{ marginLeft: 'auto' }}>Call 108</a></div>}
      <div className="field"><label htmlFor="msg">What do you need? *</label><textarea id="msg" className="input" required minLength={5} maxLength={1000} value={msg} onChange={(e) => setMsg(e.target.value)} /></div>
      <div className="field"><label htmlFor="where">Where are you? (optional)</label><input id="where" className="input" maxLength={160} value={where} onChange={(e) => setWhere(e.target.value)} /></div>
      <button className="btn primary" disabled={busy || msg.trim().length < 5 || (guest && (who.name.trim().length < 2 || who.mobile.replace(/\D/g, '').length < 10))}>{busy ? 'Sending…' : 'Send to the help desk'}</button>
    </motion.form>
  )
}

export default function Support() {
  useSeo({ title: 'Help and emergency', description: 'Emergency numbers (108, 112, 181), the conference helpline and the help desk – ask a question and follow your ticket.' })
  const { id = '' } = useParams()
  const { me, loading } = useAuth()
  const [qs] = useSearchParams()
  const hub = useFetch<Hub>(`/events/${id}/guide`)
  const list = useFetch<Help[]>(me ? '/me/help' : null)
  // A ticket link (?ticket=12&token=…) opens that conversation, signed in or not.
  const linked = qs.get('ticket') && qs.get('token') ? { id: Number(qs.get('ticket')), token: qs.get('token')! } : null
  const [view, setView] = useState<{ t: 'list' } | { t: 'chat'; id: number; token?: string } | { t: 'ticket'; cat?: string }>(linked ? { t: 'chat', id: linked.id, token: linked.token } : { t: 'list' })
  const guest = !me && !loading
  const [guestList, setGuestList] = useState<Help[] | null>(null)
  useEffect(() => {
    if (!guest) return
    if (linked) saveGuestTicket({ id: linked.id, token: linked.token, eventId: id })
    const mineHere = guestTickets().filter((t) => t.eventId === id)
    Promise.all(mineHere.map((t) => api.get<Help>(`/public/help/${t.id}?token=${encodeURIComponent(t.token)}`).then((r) => ({ ...r.data, token: t.token })).catch(() => null)))
      .then((rows) => setGuestList(rows.filter(Boolean) as Help[]))
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [guest, id, view.t])
  const mine = guest ? (guestList ?? []) : (list.data ?? []).filter((h) => String(h.event.id) === id)
  const open = mine.filter((h) => !isClosed(h))
  const done = mine.filter(isClosed)
  const [allClosed, setAllClosed] = useState(false)
  const tokenOf = (hid: number) => guestTickets().find((t) => t.id === hid)?.token
  const helpline = hub.data?.event.helpline

  return (
    <div className="page wrap" style={{ maxWidth: 900 }}>
      <div className="banner" style={{ background: 'linear-gradient(135deg, #F6A04D, #E3620C 50%, #B84C04)' }}>
        <Orbs />
        <div style={{ position: 'relative', zIndex: 2 }}>
          <button onClick={() => history.length > 1 ? history.back() : undefined} className="btn glass sm" style={{ marginBottom: 14 }}><Icon name="back" size={16} /> Back</button>
          <div className="hi" style={{ fontSize: 20, opacity: .85 }}>सहायता · आपातकाल</div>
          <h1>Help and emergency</h1>
          <p style={{ opacity: .9 }}>{hub.data?.event.title}</p>
        </div>
      </div>
      <div className="sos-card">
        <span className="ic"><Icon name="emergency" size={28} /></span>
        <div style={{ flex: 1, minWidth: 200 }}><b>Emergency – call now</b><span>Ambulance 108 · Police 112 · Women helpline 181{helpline ? ` · Helpline ${helpline}` : ''}</span></div>
        <div className="sos-btns">
          <a className="btn" href="tel:108"><Icon name="phone" size={16} /> 108</a>
          {helpline && <a className="btn" href={`tel:${helpline}`}><Icon name="phone" size={16} /> Helpline</a>}
          {me && <Link className="btn ghost" to={`/guide/${id}/emergency`}>Leads by hall</Link>}
        </div>
      </div>
      {view.t === 'chat' ? (
        <>
          {view.token && view.id && <TicketLink eventId={id} helpId={view.id} token={view.token} />}
          <Chat key={view.id} helpId={view.id} token={view.token} onBack={() => { setView({ t: 'list' }); list.reload() }} onNew={() => setView({ t: 'ticket' })} />
        </>
      ) : view.t === 'ticket' ? <Ticket eventId={id} guest={guest} startCat={view.cat} onBack={() => setView({ t: 'list' })} onDone={(hid, token) => setView({ t: 'chat', id: hid, token })} />
          : (
            <div style={{ display: 'grid', gap: 14 }}>
              {guest && <div className="hint">No account needed – leave your name and mobile number and the help desk will reply here or call you. <Link to={`/login?next=/support/${id}`} style={{ fontWeight: 700 }}>Sign in</Link> to keep all your conversations in one place.</div>}
              <motion.button className="card" whileHover={{ y: -3 }} onClick={() => setView({ t: 'ticket' })} style={{ border: 0, display: 'flex', gap: 16, alignItems: 'center', color: '#fff', background: grad('support'), cursor: 'pointer', textAlign: 'left' }}>
                <span style={{ width: 52, height: 52, borderRadius: 18, display: 'grid', placeItems: 'center', background: 'rgba(255,255,255,.22)' }}><Icon name="chat" /></span>
                <span style={{ flex: 1 }}><b style={{ fontSize: 18, display: 'block' }}>Ask the help desk</b><span style={{ opacity: .85 }}>Any question or problem – stay, food, transport, lost and found, medical. You get a ticket number and a volunteer replies here.</span></span><Icon name="arrow" />
              </motion.button>
              <h2 style={{ fontSize: 24, fontWeight: 800, marginTop: 14 }}>Open tickets</h2>
              {open.length === 0 && <p className="muted">Nothing open. If you need anything, ask the help desk above.</p>}
              {open.map((h, i) => <TicketRow key={h.id} h={h} i={i} onOpen={() => setView({ t: 'chat', id: h.id, token: guest ? tokenOf(h.id) : undefined })} />)}
              {done.length > 0 && <>
                <h2 style={{ fontSize: 20, fontWeight: 800, marginTop: 14 }}>Closed tickets</h2>
                {(allClosed ? done : done.slice(0, 3)).map((h, i) => <TicketRow key={h.id} h={h} i={i} onOpen={() => setView({ t: 'chat', id: h.id, token: guest ? tokenOf(h.id) : undefined })} />)}
                {done.length > 3 && !allClosed && <button className="btn ghost" style={{ justifySelf: 'start' }} onClick={() => setAllClosed(true)}>Show all {done.length}</button>}
              </>}
            </div>
          )}
    </div>
  )
}

function TicketRow({ h, i, onOpen }: { h: Help; i: number; onOpen: () => void }) {
  const last = h.replies[h.replies.length - 1]
  const closed = isClosed(h)
  return (
    <motion.button className="card" initial={{ opacity: 0, y: 10 }} animate={{ opacity: closed ? .78 : 1, y: 0 }} transition={{ delay: i * .05 }} onClick={onOpen}
      style={{ border: 0, display: 'grid', gap: 4, textAlign: 'left', cursor: 'pointer', padding: 18 }}>
      <span style={{ display: 'flex', justifyContent: 'space-between', gap: 10 }}><b>{h.ticket_no ? `${h.ticket_no}  ·  ` : ''}{h.category_label}</b><span className="muted" style={{ fontSize: 13, whiteSpace: 'nowrap' }}>{ago(h.at)}</span></span>
      <span className={last?.from_team ? '' : 'muted'} style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{last?.from_team ? `Help desk: ${last.body}` : (last?.body ?? h.message)}</span>
      <span className="chip" style={{ justifySelf: 'start', color: STATUS[h.status]?.[1] }}>{STATUS[h.status]?.[0]}</span>
    </motion.button>
  )
}

/** For a ticket raised without signing in: the private link to come back to it from any device. */
function TicketLink({ eventId, helpId, token }: { eventId: string; helpId: number; token: string }) {
  const [copied, setCopied] = useState(false)
  const url = `${window.location.origin}/support/${eventId}?ticket=${helpId}&token=${encodeURIComponent(token)}`
  return (
    <div className="hint" style={{ display: 'flex', gap: 10, alignItems: 'center', flexWrap: 'wrap', marginBottom: 12 }}>
      <span style={{ flex: 1, minWidth: 220 }}>Ticket HD-{String(helpId).padStart(4, '0')}. Save this private link to check replies later, on any phone or computer.</span>
      <button className="btn sm" onClick={async () => { try { await navigator.clipboard.writeText(url); setCopied(true) } catch { window.prompt('Copy this link', url) } }}>{copied ? 'Copied ✓' : 'Copy link'}</button>
    </div>
  )
}
