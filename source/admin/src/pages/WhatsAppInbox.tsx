import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import { Link } from 'react-router-dom'
import { api, qs } from '../api'
import { Avatar, Empty, ErrorBox, Skeleton } from '../components/ui'
import { fmtTime } from '../format'

interface Member { user_id: number; name: string | null; member_id: string | null; prant: string | null }
interface Chat {
  id: number; mobile: string; name: string | null; member: Member | null
  preview: string | null; unread: number; last_at: string | null
  window_open: boolean; window_ends_at: string | null
}
interface Msg {
  id: number | string; direction: 'in' | 'out'; type: string; body: string | null
  status: string; error: string | null; at: string | null; by: string | null; announcement?: boolean
  media: { url: string | null; mime: string | null; name: string | null; pending?: boolean } | null
}
interface List { ready: boolean; receiving: boolean; keep_days: number; unread: number; chats: Chat[]; more: boolean }
interface Slot { key: string; where: 'header' | 'body' | 'button'; param: string; label: string }
interface Template { name: string; language: string; category: string; header: { format: string; text: string | null } | null; body: string; slots: Slot[] }

function ago(iso: string | null): string {
  if (!iso) return ''
  const m = Math.max(0, Math.round((Date.now() - new Date(iso).getTime()) / 60000))
  if (m < 1) return 'now'
  if (m < 60) return `${m} min`
  const h = Math.round(m / 60)
  if (h < 24) return `${h} h`
  return `${Math.round(h / 24)} d`
}

function left(iso: string | null): string {
  if (!iso) return ''
  const m = Math.max(0, Math.round((new Date(iso).getTime() - Date.now()) / 60000))
  return m >= 60 ? `${Math.floor(m / 60)} h ${m % 60} min` : `${m} min`
}

const who = (c: Chat) => c.member?.name || c.name || c.mobile

/** WhatsApp inbox: what people write to the ABVP Connect WhatsApp number, and the replies. */
export default function WhatsAppInbox() {
  const [filter, setFilter] = useState<'all' | 'unread'>('all')
  const [q, setQ] = useState('')
  const [search, setSearch] = useState('')
  const [list, setList] = useState<List | null>(null)
  const [error, setError] = useState<unknown>(null)
  const [selected, setSelected] = useState<number | null>(null)
  const [starting, setStarting] = useState(false)
  const [checking, setChecking] = useState(false)

  const load = useCallback(async () => {
    try {
      const r = await api.get<List>(`/admin/whatsapp-inbox${qs({ filter, q: search })}`)
      setList(r.data); setError(null)
    } catch (e) { setError(e) }
  }, [filter, search])

  useEffect(() => { load() }, [load])
  // New messages arrive all the time: refresh every 15 seconds while the tab is open.
  useEffect(() => {
    const t = window.setInterval(() => { if (!document.hidden) load() }, 15_000)
    return () => window.clearInterval(t)
  }, [load])

  function find(e: FormEvent) { e.preventDefault(); setSearch(q.trim()) }

  const changed = () => { load(); window.dispatchEvent(new Event('abvp:queue-changed')) }

  return (
    <main className={`content hd ${selected || starting ? 'has-ticket' : ''}`}>
      <div className="page-head">
        <div>
          <h1>WhatsApp inbox</h1>
          <p className="muted" style={{ margin: 0 }}>Messages people send to the ABVP Connect WhatsApp number. Kept {list?.keep_days ?? 90} days, then deleted.</p>
        </div>
        <div className="toolbar">
          <button className="btn" onClick={() => setChecking(!checking)}>{checking ? 'Hide connection check' : 'Check connection'}</button>
          <Link className="btn" to="/whatsapp">Send to many · Usage &amp; cost</Link>
          <button className="btn primary" onClick={() => { setSelected(null); setStarting(true) }}>New chat</button>
        </div>
      </div>

      {list && !list.ready && <div className="notice warn">WhatsApp is not set up yet. Add it in <Link to="/settings">Settings → Sign-in &amp; members → WhatsApp</Link>.</div>}
      {list?.ready && !list.receiving && <div className="notice warn">Replies can’t arrive here yet: add the <b>App secret</b> and the webhook in <Link to="/settings">Settings → Sign-in &amp; members → WhatsApp</Link>.</div>}
      <ErrorBox error={error} />
      {(checking || (list && list.chats.length === 0 && !search && filter === 'all')) && <ConnectionCheck />}

      <div className="hd-filters">
        <div className="chips" role="tablist">
          <button role="tab" aria-selected={filter === 'all'} className={`chip ${filter === 'all' ? 'on' : ''}`} onClick={() => setFilter('all')}>All</button>
          <button role="tab" aria-selected={filter === 'unread'} className={`chip ${filter === 'unread' ? 'on' : ''}`} onClick={() => setFilter('unread')}>Unread<span className="hd-chipn">{list?.unread ?? 0}</span></button>
        </div>
        <form onSubmit={find} className="hd-search">
          <input className="input" type="search" placeholder="Name, member ID or number" value={q} onChange={(e) => { setQ(e.target.value); if (!e.target.value) setSearch('') }} aria-label="Search chats" />
        </form>
      </div>

      <div className="hd-body wa-body">
        <section className="hd-list card" aria-label="Chats">
          {!list && !error && <Skeleton rows={6} />}
          {list?.chats.length === 0 && <Empty>{filter === 'unread' ? 'All read.' : search ? 'No chats match.' : 'No messages yet. When someone replies on WhatsApp, it shows up here.'}</Empty>}
          {list?.chats.map((c) => (
            <button key={c.id} className={`hd-row ${selected === c.id ? 'on' : ''}`} onClick={() => { setStarting(false); setSelected(c.id) }}>
              <Avatar name={who(c)} size={40} />
              <span className="hd-row-main">
                <span className="hd-row-top">
                  <b className="hd-name">{who(c)}</b>
                  <span className="hd-time" title={c.last_at ? fmtTime(c.last_at) : ''}>{ago(c.last_at)}</span>
                </span>
                <span className="hd-row-meta">
                  {c.member?.member_id ? <span className="mono">{c.member.member_id}</span> : <span className="mono muted">{c.mobile}</span>}
                  {!c.member && <span className="pill mute">Not a member</span>}
                  {c.unread > 0 && <span className="pill warn">{c.unread} new</span>}
                </span>
                <span className={`hd-last ${c.unread > 0 ? 'them' : ''}`}>{c.preview}</span>
              </span>
            </button>
          ))}
        </section>

        {starting ? <StartChat onClose={() => setStarting(false)} onStarted={(id) => { setStarting(false); setSelected(id); changed() }} />
          : selected ? <ChatView key={selected} id={selected} onClose={() => setSelected(null)} onChanged={changed} onDeleted={() => { setSelected(null); changed() }} />
            : <section className="hd-empty card"><div><b>Pick a chat</b><p className="muted">Their messages, photos and files open here, with your replies.</p></div></section>}
      </div>
    </main>
  )
}

function ChatView({ id, onClose, onChanged, onDeleted }: { id: number; onClose: () => void; onChanged: () => void; onDeleted: () => void }) {
  const [chat, setChat] = useState<Chat | null>(null)
  const [msgs, setMsgs] = useState<Msg[]>([])
  const [error, setError] = useState<unknown>(null)
  const [err, setErr] = useState<unknown>(null)
  const [text, setText] = useState('')
  const [busy, setBusy] = useState(false)
  const end = useRef<HTMLDivElement>(null)
  const count = useRef(0)

  const load = useCallback(async (first = false) => {
    try {
      const r = await api.get<{ chat: Chat; messages: Msg[] }>(`/admin/whatsapp-inbox/${id}`)
      setChat(r.data.chat); setMsgs(r.data.messages); setError(null)
      if (first) onChanged()
    } catch (e) { setError(e) }
  }, [id]) // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => { load(true) }, [load])
  useEffect(() => {
    const t = window.setInterval(() => { if (!document.hidden) load() }, 10_000)
    return () => window.clearInterval(t)
  }, [load])
  useEffect(() => {
    if (msgs.length !== count.current) { count.current = msgs.length; end.current?.scrollIntoView({ block: 'end' }) }
  }, [msgs])

  async function send(e?: FormEvent) {
    e?.preventDefault()
    if (!text.trim() || busy) return
    setBusy(true); setErr(null)
    try {
      const r = await api.post<{ message: Msg; chat: Chat }>(`/admin/whatsapp-inbox/${id}/reply`, { text: text.trim() })
      setMsgs((m) => [...m, r.data.message]); setChat(r.data.chat); setText('')
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  async function remove() {
    if (!chat || !window.confirm(`Delete the whole chat with ${who(chat)}? Their messages, photos and files are removed from the inbox. This cannot be undone.`)) return
    try { await api.del(`/admin/whatsapp-inbox/${id}`); onDeleted() } catch (x) { setErr(x) }
  }

  if (!chat) return <section className="hd-ticket card">{error ? <ErrorBox error={error} /> : <Skeleton rows={6} />}</section>

  return (
    <>
      <section className="hd-ticket card" aria-label={`Chat with ${who(chat)}`}>
        <div className="hd-ticket-head">
          <button className="btn small ghost hd-back" onClick={onClose} aria-label="Back to chats">←</button>
          <div className="hd-ticket-title">
            <h3>{who(chat)}</h3>
            <span className="hd-ticket-sub">
              <span className="mono muted">{chat.mobile}</span>
              {chat.window_open
                ? <span className="pill ok" title="WhatsApp allows free replies for 24 hours after their last message">Free reply for {left(chat.window_ends_at)}</span>
                : <span className="pill mute">Template only</span>}
            </span>
          </div>
          <div className="toolbar">
            <a className="btn small" href={`https://wa.me/${chat.mobile.replace(/\D/g, '')}`} target="_blank" rel="noreferrer">Open in WhatsApp</a>
            <button className="btn small ghost" onClick={remove}>Delete chat</button>
          </div>
        </div>

        <div className="hd-thread">
          <div className="chat">
            {msgs.length === 0 && <p className="muted" style={{ textAlign: 'center' }}>No messages in the last 90 days.</p>}
            {msgs.map((m) => <Bubble key={m.id} m={m} name={who(chat)} />)}
            <div ref={end} />
          </div>
        </div>

        <ErrorBox error={err} />
        {chat.window_open ? (
          <form className="hd-compose" onSubmit={send}>
            <div className="hd-compose-row">
              <textarea className="input" rows={2} maxLength={4000} placeholder={`Reply to ${who(chat)}…`} value={text}
                onChange={(e) => setText(e.target.value)}
                onKeyDown={(e) => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); send() } }} aria-label="Reply" />
              <button className="btn primary" disabled={!text.trim() || busy}>Send</button>
            </div>
            <small className="muted">Free to send. Enter to send · Shift + Enter for a new line. Goes from the ABVP Connect WhatsApp number.</small>
          </form>
        ) : (
          <div className="hd-compose">
            <span className="muted" style={{ fontSize: 13 }}>It’s more than 24 hours since their last message, so WhatsApp only allows an approved template. When they reply, you can type freely again.</span>
            <TemplateForm path={`/admin/whatsapp-inbox/${id}/template`} onSent={(r) => { setMsgs((m) => [...m, r.message]); setChat(r.chat) }} />
          </div>
        )}
      </section>

      <aside className="hd-person card" aria-label="Person">
        <div className="hd-person-top">
          <Avatar name={who(chat)} size={64} />
          <div>
            <b className="hd-person-name">{who(chat)}</b>
            {chat.member?.member_id && <span className="mono muted">{chat.member.member_id}</span>}
            {!chat.member && <span className="pill mute">Not a member</span>}
          </div>
        </div>
        <dl className="hd-facts">
          <dt>WhatsApp</dt><dd><a className="mono" href={`tel:${chat.mobile}`}>{chat.mobile}</a></dd>
          {chat.name && <><dt>WhatsApp name</dt><dd>{chat.name}</dd></>}
          {chat.member?.prant && <><dt>Prant</dt><dd>{chat.member.prant}</dd></>}
        </dl>
        {chat.member && <Link className="btn small" to={`/people/${chat.member.user_id}`}>Open full profile</Link>}
        <p className="muted" style={{ fontSize: 12.5, margin: 0 }}>Replies within 24 hours of their last message are free. After that, an approved template is needed (Meta charges about ₹0.12–0.86 each).</p>
      </aside>
    </>
  )
}

function Bubble({ m, name }: { m: Msg; name: string }) {
  const tick = m.direction === 'out'
    ? m.status === 'read' ? <span className="wa-tick read" title="Read">✓✓</span>
      : m.status === 'delivered' ? <span className="wa-tick" title="Delivered">✓✓</span>
        : m.status === 'failed' ? <span className="wa-tick failed" title={m.error ?? 'Failed'}>Not delivered</span>
          : <span className="wa-tick" title="Sent">✓</span>
    : null
  const media = m.media
  const mime = media?.mime ?? ''
  return (
    <div className={`bubble ${m.direction === 'out' ? 'us' : 'them'}`}>
      <small className="by">{m.direction === 'in' ? name : m.announcement ? 'Announcement' : m.type === 'template' ? `Template${m.by ? ` · ${m.by}` : ''}` : (m.by ?? 'You')}</small>
      {media && (media.pending ? <span className="muted">{label(m.type)} · saving…</span>
        : !media.url ? <span className="muted">{label(m.type)} not available{m.error ? ` (${m.error})` : ''}</span>
          : m.type === 'image' || m.type === 'sticker' ? <a href={media.url} target="_blank" rel="noreferrer"><img className="wa-media" src={media.url} alt={m.body ?? 'Photo'} loading="lazy" /></a>
            : m.type === 'video' ? <video className="wa-media" src={media.url} controls preload="metadata" />
              : m.type === 'audio' ? <audio src={media.url} controls preload="metadata" />
                : <a href={media.url} target="_blank" rel="noreferrer">📄 {media.name ?? (mime.includes('pdf') ? 'PDF document' : 'Document')}</a>)}
      {m.body && <span className="wa-text">{m.body}</span>}
      <small>{m.at ? fmtTime(m.at) : ''} {tick}</small>
    </div>
  )
}

function label(type: string) {
  return ({ image: '📷 Photo', video: '🎥 Video', audio: '🎤 Voice note', document: '📄 Document', sticker: 'Sticker' } as Record<string, string>)[type] ?? 'File'
}

/** Pick an approved template and fill its blanks. */
function TemplateForm({ path, extra, onSent }: { path: string; extra?: () => Record<string, unknown> | null; onSent: (r: { message: Msg; chat: Chat }) => void }) {
  const [templates, setTemplates] = useState<Template[] | null>(null)
  const [key, setKey] = useState('')
  const [values, setValues] = useState<Record<string, string>>({})
  const [headerUrl, setHeaderUrl] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)

  useEffect(() => { api.get<Template[]>('/admin/whatsapp-campaigns/templates').then((r) => setTemplates(r.data)).catch(setErr) }, [])
  const tpl = templates?.find((t) => `${t.name}|${t.language}` === key) ?? null
  const media = tpl?.header && ['IMAGE', 'VIDEO', 'DOCUMENT'].includes(tpl.header.format) ? tpl.header.format.toLowerCase() : null

  useEffect(() => {
    if (!tpl) return
    const v: Record<string, string> = {}
    tpl.slots.forEach((s, i) => {
      v[s.key] = s.where === 'body' && i === tpl.slots.findIndex((x) => x.where === 'body') && /namaste|dear|hello|\bhi\b/i.test(tpl.body) ? '{first_name}' : ''
    })
    setValues(v); setHeaderUrl('')
  }, [key]) // eslint-disable-line react-hooks/exhaustive-deps

  async function send(e: FormEvent) {
    e.preventDefault()
    if (!tpl || busy) return
    const more = extra ? extra() : {}
    if (more === null) return
    setBusy(true); setErr(null)
    try {
      const r = await api.post<{ message: Msg; chat: Chat }>(path, { ...more, template: tpl.name, language: tpl.language, values, header_url: headerUrl.trim() || null })
      onSent(r.data); setKey('')
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <form onSubmit={send} style={{ display: 'grid', gap: 8 }}>
      <select className="input" value={key} onChange={(e) => setKey(e.target.value)} aria-label="Template">
        <option value="">{templates ? (templates.length ? 'Choose an approved template…' : 'No approved templates in WhatsApp Manager') : 'Loading templates…'}</option>
        {templates?.map((t) => <option key={`${t.name}|${t.language}`} value={`${t.name}|${t.language}`}>{t.name} · {t.language} · {t.category.toLowerCase()}</option>)}
      </select>
      {tpl && <div className="wa-preview">{tpl.body}</div>}
      {media && <input className="input" type="url" placeholder={`Public https link to the ${media === 'document' ? 'PDF' : media}`} value={headerUrl} onChange={(e) => setHeaderUrl(e.target.value)} />}
      {tpl?.slots.map((s) => (
        <div key={s.key} style={{ display: 'grid', gridTemplateColumns: 'minmax(90px, 140px) 1fr', gap: 8, alignItems: 'center' }}>
          <span className="mono" style={{ fontSize: 13 }}>{s.label}</span>
          <input className="input" maxLength={500} value={values[s.key] ?? ''} placeholder={s.where === 'button' ? 'e.g. guide/1' : 'Text, or {first_name}'} onChange={(e) => setValues({ ...values, [s.key]: e.target.value })} />
        </div>
      ))}
      <ErrorBox error={err} />
      {tpl && <div><button className="btn primary" disabled={busy}>{busy ? 'Sending…' : 'Send template'}</button></div>}
    </form>
  )
}

function StartChat({ onClose, onStarted }: { onClose: () => void; onStarted: (id: number) => void }) {
  const [mobile, setMobile] = useState('')
  return (
    <section className="hd-ticket card" aria-label="New chat">
      <div className="hd-ticket-head">
        <button className="btn small ghost hd-back" onClick={onClose} aria-label="Back to chats">←</button>
        <div className="hd-ticket-title"><h3>New chat</h3><span className="muted" style={{ fontSize: 13 }}>WhatsApp only lets a business start a chat with an approved template.</span></div>
        <button className="btn small ghost" onClick={onClose}>Cancel</button>
      </div>
      <div className="hd-compose" style={{ borderTop: 0 }}>
        <div className="field">
          <label htmlFor="wa-new">Mobile number</label>
          <input id="wa-new" className="input" inputMode="tel" maxLength={20} placeholder="10-digit mobile number" value={mobile} onChange={(e) => setMobile(e.target.value)} />
        </div>
        <TemplateForm path="/admin/whatsapp-inbox/start" extra={() => (mobile.replace(/\D/g, '').length >= 10 ? { mobile } : (window.alert('Type a 10-digit mobile number.'), null))}
          onSent={(r) => onStarted(r.chat.id)} />
      </div>
    </section>
  )
}

interface Health {
  callback_url: string; token_set: boolean; waba_set: boolean; app_secret_set: boolean; verify_token_set: boolean
  subscribed_apps: string[] | null; subscribed_error: string | null
  last_call: string | null; last_ok: string | null; last_message: string | null
  last_bad_signature: string | null; last_unsigned: string | null; last_no_secret: string | null
}

/** Step by step: why replies are (not) arriving, with the fix for each step. */
function ConnectionCheck() {
  const [h, setH] = useState<Health | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [busy, setBusy] = useState(false)
  const [done, setDone] = useState('')

  const load = useCallback(async () => {
    try { const r = await api.get<Health>('/admin/whatsapp-inbox/health'); setH(r.data); setErr(null) } catch (e) { setErr(e) }
  }, [])
  useEffect(() => { load() }, [load])

  async function subscribe() {
    setBusy(true); setErr(null)
    try { await api.post('/admin/whatsapp-inbox/subscribe', {}); setDone('Done. Meta now sends this account’s messages to your webhook. Send a test message from your phone to the WhatsApp number.'); load() } catch (e) { setErr(e) } finally { setBusy(false) }
  }

  if (!h) return <section className="card">{err ? <ErrorBox error={err} /> : <Skeleton rows={3} />}</section>
  const newer = (a: string | null, b: string | null) => !!a && (!b || new Date(a) > new Date(b))
  const refused = newer(h.last_bad_signature, h.last_ok) || newer(h.last_unsigned, h.last_ok)
  const when = (iso: string | null) => (iso ? `${fmtTime(iso)} (${ago(iso)} ago)` : 'never')

  const steps: { ok: boolean | null; title: string; detail: React.ReactNode }[] = [
    { ok: h.token_set && h.waba_set, title: 'Token and WhatsApp Business Account ID saved',
      detail: <>In <Link to="/settings">Settings → Sign-in &amp; members → WhatsApp</Link>.</> },
    { ok: h.app_secret_set && h.verify_token_set, title: 'App secret and verify token saved',
      detail: <>The <b>App secret</b> is in Meta for Developers → your app → App settings → Basic. Without it, replies are ignored for safety.</> },
    { ok: h.subscribed_apps === null ? null : h.subscribed_apps.length > 0, title: 'Your WhatsApp account sends messages to the app',
      detail: h.subscribed_error ? <>Could not check: {h.subscribed_error}</>
        : h.subscribed_apps?.length ? <>Connected app: {h.subscribed_apps.join(', ')}.</>
          : <>Not connected, so Meta sends nothing. <button className="btn small primary" disabled={busy} onClick={subscribe}>{busy ? 'Connecting…' : 'Connect now'}</button></> },
    { ok: !!h.last_call, title: 'Meta has called your webhook',
      detail: <>Last call: {when(h.last_call)}. In Meta for Developers → your app → WhatsApp → Configuration, the <b>Callback URL</b> must be <span className="mono">{h.callback_url}</span> with your verify token, and under <b>Webhook fields</b> <b>messages</b> must be subscribed.</> },
    { ok: h.last_call ? !refused : null, title: 'Meta’s calls are accepted',
      detail: refused ? <>Refused at {when(h.last_bad_signature ?? h.last_unsigned)}: the <b>App secret</b> saved here is not the secret of the app the webhook belongs to. Copy it again from that app’s Basic settings.</>
        : h.last_ok ? <>Last accepted: {when(h.last_ok)}.</> : <>No calls yet.</> },
    { ok: h.last_message ? true : h.last_ok ? false : null, title: 'A reply from someone has arrived',
      detail: h.last_message ? <>Last reply: {when(h.last_message)}.</>
        : <>None yet. Reply to one of your WhatsApp messages from your own phone, then press Check again. If delivery reports arrive but replies don’t, the app may still be in <b>Development</b> mode: switch it to <b>Live</b> in Meta for Developers (needs a privacy policy link: https://abvpconnect.org/privacy).</> },
  ]

  return (
    <section className="card" style={{ display: 'grid', gap: 10 }} aria-label="WhatsApp connection check">
      <div className="hd-row-top"><h3 style={{ margin: 0 }}>Connection check</h3><button className="btn small" onClick={load}>Check again</button></div>
      <ol className="wa-steps">
        {steps.map((s) => (
          <li key={s.title} className={s.ok === true ? 'ok' : s.ok === false ? 'bad' : 'wait'}>
            <b>{s.ok === true ? '✓' : s.ok === false ? '✗' : '…'} {s.title}</b>
            <span>{s.detail}</span>
          </li>
        ))}
      </ol>
      {done && <div className="notice">{done}</div>}
      <ErrorBox error={err} />
    </section>
  )
}
