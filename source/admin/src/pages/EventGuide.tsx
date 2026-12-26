import { useEffect, useMemo, useState, type FormEvent } from 'react'
import { createPortal } from 'react-dom'
import { api } from '../api'
import { ErrorBox, Skeleton } from '../components/ui'
import CampusMapEditor, { type CampusMap } from '../components/CampusMapEditor'
import { useFetch } from '../useFetch'

interface Contact { id?: number; name: string; role: string | null; phone: string | null; is_lead: boolean; member_id: string | null; verified?: boolean }
interface Item {
  id: number; kind: string; variant?: string | null; title: string; subtitle: string | null; region: string | null; description: string | null
  location: string | null; landmark: string | null; color: string | null; timings: string | null; tags: string[]; steps: string[]
  map_url: string | null; lat: number | null; lng: number | null; distance_km: number | null; distance_is_road: boolean
  travel_time: string | null; photo_urls: string[]; contacts: Contact[]
  videos?: Video[]
  stay_id?: number | null; stay?: { name: string; for_gender: string; prants: string[]; rooms: number; beds: number }; regions?: string[]; meals?: { name: string; starts_at: string; ends_at: string }[]
  starts_at?: string | null; ends_at?: string | null; speakers?: Speaker[]
}
interface Speaker { name: string; role: string | null }
interface Video { url: string | null; title: string | null; kind: 'file' | 'youtube' | 'link'; thumb_url: string | null }
interface Kind { kind: string; title: string; hindi: string }
interface Guide {
  settings: { guide_enabled: boolean; delegate_registration_open?: boolean; return_form_open?: boolean; guide_open_first?: boolean; venue_lat: number | null; venue_lng: number | null; helpline_phone: string | null; starts_at?: string; ends_at?: string }
  kinds: Kind[]; prants: string[]; items: Item[]
  campus_map: CampusMap | null
}

const EMOJI: Record<string, string> = { stay: '🛏️', arrival: '🚌', food: '🍛', office: '🏢', session: '🎤', samiti: '👥', exhibit: '🖼️', facility: '🅿️', tourist: '🛕', emergency: '🚑', gallery: '📷', magazine: '📰' }
const HINT: Record<string, string> = {
  stay: 'Hostels added under Logistics → Stay appear here by themselves. Open each one to add its prant, Pramukh, photos and map.',
  arrival: 'Airport, stations and bus stands: the desk, its lead and how to reach the venue.',
  food: 'Halls and stalls with a colour and a landmark so people can spot them.',
  office: 'Which office handles what, and where it is.',
  session: 'The programme: what happens when and where.',
  samiti: 'The main team running the conference: add each person with their responsibility (Program Head, Co-Program Head…). Use ↑ ↓ to set the order delegates see.',
  exhibit: 'Digital showcase: history, pictures and stories.',
  facility: 'Parking, washrooms, water, cloak room. The campus map above shows every place of the guide.',
  tourist: 'Places to visit nearby.',
  magazine: 'Chhatra Shakti: add one article each day – headline, date, photos and the story. The newest shows first in the app and website.',
  gallery: 'Event gallery: add an album (title + photos) for each day or programme. Delegates see it in the guide.',
  emergency: 'Emergency numbers (108, 112…: put the number as the contact phone) and each hall with its emergency lead members – write the hall in “Where exactly”.',
}

/** Sanchalan Samiti: one card per person, in the order delegates see it. */
function SamitiList({ list, eventId, onOpen, onMoved }: { list: Item[]; eventId: number; onOpen: (i: Item) => void; onMoved: () => void }) {
  const [busy, setBusy] = useState(false)
  const move = async (from: number, to: number) => {
    if (to < 0 || to >= list.length) return
    const ids = list.map((i) => i.id)
    ;[ids[from], ids[to]] = [ids[to], ids[from]]
    setBusy(true)
    try { await api.post(`/admin/events/${eventId}/guide/reorder`, { ids }); onMoved() } finally { setBusy(false) }
  }
  return (
    <div className="samiti-list">
      {list.map((i, n) => (
        <div key={i.id} className="samiti-row">
          <span className="samiti-no">{n + 1}</span>
          <button className="samiti-main" onClick={() => onOpen(i)}>
            {i.photo_urls[0] ? <img src={i.photo_urls[0]} alt="" /> : <span className="samiti-ph">{i.title.trim()[0]?.toUpperCase() ?? '?'}</span>}
            <span className="samiti-text"><small>{i.subtitle || 'Add the responsibility'}</small><b>{i.title}</b>{i.contacts[0]?.phone && <span className="muted">📞 {i.contacts[0].phone}</span>}</span>
          </button>
          <span className="samiti-move">
            <button className="btn small ghost" disabled={busy || n === 0} onClick={() => move(n, n - 1)} aria-label={`Move ${i.title} up`}>↑</button>
            <button className="btn small ghost" disabled={busy || n === list.length - 1} onClick={() => move(n, n + 1)} aria-label={`Move ${i.title} down`}>↓</button>
          </span>
        </div>
      ))}
    </div>
  )
}

const EXHIBIT_TYPES: [string, string, string][] = [
  ['timeline', '📜 Timeline', 'A moment in our history, with its year'],
  ['martyr', '🪔 Martyr', 'A karyakarta who gave their life'],
  ['showcase', '🖼 Showcase', 'A stall, model or display in the hall'],
]
const EXHIBIT_LABEL: Record<string, string> = { timeline: '📜 Timeline', martyr: '🪔 Martyr', showcase: '🖼 Showcase' }

const TOURIST_TAGS = ['Temple', 'Heritage', 'Fort', 'Museum', 'Lake', 'Nature', 'Park', 'Shopping', 'Food', 'Family']

type Draft = Omit<Item, 'id' | 'photo_urls' | 'distance_is_road' | 'tags' | 'steps' | 'lat' | 'lng' | 'distance_km' | 'starts_at' | 'ends_at' | 'speakers'> & {
  tags: string; steps: string; lat: string; lng: string; distance_km: string
  /** Sessions: the day (YYYY-MM-DD) and the slot (HH:MM), all India time. */
  day: string; start: string; end: string; speakers: Speaker[]
}

// Every time in the programme is India time, whatever the computer's own time zone.
const IST = 'Asia/Kolkata'
const istDay = (iso: string) => new Intl.DateTimeFormat('en-CA', { timeZone: IST, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(iso))
const istTime = (iso: string) => new Intl.DateTimeFormat('en-GB', { timeZone: IST, hour: '2-digit', minute: '2-digit', hour12: false }).format(new Date(iso))
const niceTime = (iso: string) => new Intl.DateTimeFormat('en-IN', { timeZone: IST, hour: 'numeric', minute: '2-digit' }).format(new Date(iso))
const niceDay = (day: string) => new Intl.DateTimeFormat('en-IN', { timeZone: 'UTC', weekday: 'short', day: 'numeric', month: 'short' }).format(new Date(`${day}T00:00:00Z`))
/** The event's days as YYYY-MM-DD, for "Day 1, Day 2…". */
function eventDays(from?: string, to?: string): string[] {
  if (!from || !to) return []
  const out: string[] = []
  const d = new Date(`${istDay(from)}T00:00:00Z`)
  const last = istDay(to)
  for (let n = 0; n < 15; n++) { const s = d.toISOString().slice(0, 10); out.push(s); if (s >= last) break; d.setUTCDate(d.getUTCDate() + 1) }
  return out
}

const blank = (kind: string): Draft => ({
  kind, title: '', subtitle: '', region: '', description: '', location: '', landmark: '', color: null, timings: '', tags: '', steps: '',
  map_url: '', lat: '', lng: '', distance_km: '', travel_time: '', contacts: kind === 'session' || kind === 'samiti' ? [] : [{ name: '', role: 'Lead', phone: '', is_lead: true, member_id: '' }],
  day: kind === 'magazine' ? new Date(Date.now() + 5.5 * 3600e3).toISOString().slice(0, 10) : '', start: '', end: '', speakers: kind === 'session' ? [{ name: '', role: '' }] : [],
})

const toDraft = (i: Item): Draft => ({
  ...i, tags: i.tags.join(', '), steps: i.steps.join('\n'), lat: i.lat?.toString() ?? '', lng: i.lng?.toString() ?? '',
  distance_km: i.distance_is_road && i.distance_km !== null ? String(i.distance_km) : '',
  contacts: i.contacts.map((c) => ({ ...c, phone: c.member_id ? '' : c.phone })),
  day: i.starts_at ? istDay(i.starts_at) : '', start: i.starts_at ? istTime(i.starts_at) : '', end: i.ends_at ? istTime(i.ends_at) : '',
  speakers: i.speakers?.length ? i.speakers : i.kind === 'session' ? [{ name: '', role: '' }] : [],
})

/** Conference guide editor: everything delegates see in the app's guide. */
export default function GuideTab({ id }: { id: number }) {
  const { data, error, reload } = useFetch<Guide>(`/admin/events/${id}/guide`)
  const [kind, setKind] = useState('stay')
  const [q, setQ] = useState('')
  const [editing, setEditing] = useState<{ item: Item | null; draft: Draft } | null>(null)
  const [msg, setMsg] = useState('')

  const counts = useMemo(() => {
    const c: Record<string, number> = {}
    data?.items.forEach((i) => { c[i.kind] = (c[i.kind] ?? 0) + 1 })
    return c
  }, [data])
  const list = (data?.items ?? []).filter((i) => i.kind === kind && (!q || `${i.title} ${i.region ?? ''} ${i.location ?? ''}`.toLowerCase().includes(q.toLowerCase())))

  if (!data) return <section className="card"><ErrorBox error={error} />{!error && <Skeleton rows={6} />}</section>

  const k = data.kinds.find((x) => x.kind === kind) ?? data.kinds[0]
  const days = eventDays(data.settings.starts_at, data.settings.ends_at)
  return (
    <div className="guide-admin">
      <Settings guide={data} id={id} onSaved={(m) => { setMsg(m); reload() }} />
      {msg && <div className="notice" role="status">{msg}</div>}

      <div className="guide-kinds" role="tablist" aria-label="Guide sections">
        {data.kinds.map((x) => (
          <button key={x.kind} role="tab" aria-selected={kind === x.kind} className={`gk ${kind === x.kind ? 'on' : ''}`} onClick={() => { setKind(x.kind); setQ('') }}>
            <span className="gk-emoji" aria-hidden="true">{EMOJI[x.kind]}</span>
            <span className="gk-text"><b>{x.title}</b><small>{x.hindi}</small></span>
            <span className="gk-count">{counts[x.kind] ?? 0}</span>
          </button>
        ))}
      </div>

      {/* Campus: the map of the whole place, then parking, washrooms, water and the like. */}
      {kind === 'facility' && (
        <CampusMapEditor eventId={id} map={data.campus_map} places={data.items} kinds={data.kinds} onChanged={(m) => { setMsg(m); reload() }} />
      )}
      <section className="card">
        <div className="card-head">
          <div><h3>{EMOJI[kind]} {k.title} <span className="muted" style={{ fontWeight: 500 }}>· {k.hindi}</span></h3><p className="sub">{HINT[kind]}</p></div>
          <div className="toolbar">
            <input className="input" style={{ width: 220 }} placeholder={kind === 'stay' ? 'Search prant or place' : 'Search'} value={q} onChange={(e) => setQ(e.target.value)} aria-label="Search this section" />
            <button className="btn primary" onClick={() => setEditing({ item: null, draft: blank(kind) })}>+ Add {k.title.toLowerCase().replace(/s$/, '')}</button>
          </div>
        </div>
        {list.length === 0 ? (
          <div className="empty">Nothing here yet. Add the first one – delegates see it in the app straight away.</div>
        ) : kind === 'samiti' ? (
          <SamitiList list={list} eventId={id} onOpen={(i) => setEditing({ item: i, draft: toDraft(i) })} onMoved={reload} />
        ) : kind === 'session' ? (
          <SessionDays list={list} days={days} onOpen={(i) => setEditing({ item: i, draft: toDraft(i) })} />
        ) : kind === 'tourist' ? (
          <div className="tpa-grid">
            {[...list].sort((a, b) => (a.distance_km ?? 1e9) - (b.distance_km ?? 1e9)).map((i) => (
              <button key={i.id} className="tpa" onClick={() => setEditing({ item: i, draft: toDraft(i) })}>
                <span className="tpa-img">
                  {i.photo_urls[0] ? <img src={i.photo_urls[0]} alt="" loading="lazy" /> : <span className="tpa-none">🛕<small>Add a cover photo</small></span>}
                  {i.distance_km !== null && <span className="tpa-km">{i.distance_km} km</span>}
                  {i.photo_urls.length > 1 && <span className="tpa-count">📷 {i.photo_urls.length}</span>}
                  <span className="tpa-title"><b>{i.title}</b>{i.subtitle && <small>{i.subtitle}</small>}</span>
                </span>
                <span className="tpa-body">
                  {i.travel_time && <span>🚌 {i.travel_time}</span>}
                  {i.timings && <span>🕘 {i.timings}</span>}
                  {i.landmark && <span>🎟 {i.landmark}</span>}
                  {i.tags.length > 0 && <span className="tpa-tags">{i.tags.map((t) => <em key={t}>{t}</em>)}</span>}
                  <span className="tpa-warn">
                    {i.photo_urls.length === 0 && <span className="pill warn">No photo</span>}
                    {i.lat === null && !i.map_url && <span className="pill warn">No map pin</span>}
                    {!i.description && <span className="pill mute">No description</span>}
                  </span>
                </span>
              </button>
            ))}
          </div>
        ) : (
          <div className="gi-grid">
            {list.map((i) => (
              <button key={i.id} className="gi" onClick={() => setEditing({ item: i, draft: toDraft(i) })} style={{ ['--gi' as string]: i.color ?? 'var(--saffron)' }}>
                {i.photo_urls[0] ? <img src={i.photo_urls[0]} alt="" /> : <span className="gi-bar" />}
                <span className="gi-body">
                  {(i.stay ? i.stay.prants.length > 0 : !!i.region) && <span className="gi-region">{i.stay ? i.stay.prants.join(' · ') : i.region}</span>}
                  <b>{i.title}</b>
                  {i.subtitle && <span className="muted">{i.subtitle}</span>}
                  {i.location && <span className="gi-loc">📍 {i.location}</span>}
                  <span className="gi-meta">
                    {i.kind === 'exhibit' && <span className="pill info">{EXHIBIT_LABEL[i.variant || 'showcase']}</span>}
                    {i.stay && <span className="pill info" title="Rooms and beds are managed under Logistics → Stay">🔗 {i.stay.rooms} rooms · {i.stay.beds} beds</span>}
                    {i.kind === 'stay' && (i.stay ? i.stay.prants.length === 0 : !i.region) && <span className="pill warn">{i.stay ? 'Choose prants in Logistics → Stay' : 'Choose the prant'}</span>}
                    {(i.meals?.length ?? 0) > 0 && <span className="pill info" title="Meals are added under Logistics → Food">🔗 {i.meals!.length} meal{i.meals!.length === 1 ? '' : 's'}</span>}
                    {i.kind === 'stay' && !i.contacts.some((c) => c.is_lead) && <span className="pill warn">Add the Pramukh</span>}
                    {i.contacts.filter((c) => c.is_lead).map((c) => <span key={c.id} className="pill info">★ {c.name}</span>)}
                    {i.contacts.length > 0 && <span className="pill mute">{i.contacts.length} contact{i.contacts.length === 1 ? '' : 's'}</span>}
                    {i.distance_km !== null && <span className="pill mute">{i.distance_km} km</span>}
                    {i.photo_urls.length > 0 && <span className="pill mute">{i.photo_urls.length} photo{i.photo_urls.length === 1 ? '' : 's'}</span>}
                    {(i.videos?.length ?? 0) > 0 && <span className="pill mute">{i.videos!.length} video{i.videos!.length === 1 ? '' : 's'}</span>}
                  </span>
                </span>
              </button>
            ))}
          </div>
        )}
      </section>

      {editing && (
        <Editor eventId={id} kinds={data.kinds} prants={data.prants} days={days} item={editing.item} initial={editing.draft}
          onClose={() => setEditing(null)}
          onSaved={(m, keepOpen) => { setMsg(m); reload(); if (!keepOpen) setEditing(null) }} />
      )}
    </div>
  )
}

/** Pick opening and closing times with the clock; the text below can still be typed (e.g. "24 hours"). */
function TimeRange({ value, onChange }: { value: string; onChange: (v: string) => void }) {
  const parse = (t: string) => {
    const m = t.trim().match(/^(\d{1,2}):(\d{2})\s*(AM|PM)$/i)
    if (!m) return ''
    let h = Number(m[1]) % 12
    if (m[3].toUpperCase() === 'PM') h += 12
    return `${String(h).padStart(2, '0')}:${m[2]}`
  }
  const nice = (hm: string) => {
    if (!hm) return ''
    const [h, m] = hm.split(':').map(Number)
    return `${h % 12 || 12}:${String(m).padStart(2, '0')} ${h < 12 ? 'AM' : 'PM'}`
  }
  const [a, b] = value.split(/\s*[–-]\s*/)
  const from = parse(a ?? '')
  const to = parse(b ?? '')
  const put = (f: string, t: string) => onChange([nice(f), nice(t)].filter(Boolean).join(' – '))
  return (
    <div className="time-range">
      <input type="time" className="input" aria-label="Opens at" value={from} onChange={(e) => put(e.target.value, to)} />
      <span className="muted">to</span>
      <input type="time" className="input" aria-label="Closes at" value={to} onChange={(e) => put(from, e.target.value)} />
      <button type="button" className="btn small ghost" onClick={() => onChange('24 hours')}>24 hours</button>
    </div>
  )
}

interface Found { name: string; mobile: string | null; member_id: string | null; area: string | null }

/** Type a member ID or mobile, press Find, and the person is added to the contacts. */
function ContactFinder({ onFound }: { onFound: (f: Found) => void }) {
  const [q, setQ] = useState('')
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  async function find() {
    if (q.trim().length < 4) return
    setBusy(true); setMsg('')
    try {
      const r = await api.get<Found>(`/admin/people/lookup?q=${encodeURIComponent(q.trim())}`)
      onFound(r.data); setMsg(`Added ${r.data.name}${r.data.area ? ` · ${r.data.area}` : ''}`); setQ('')
    } catch (x) { setMsg(x instanceof Error ? x.message : 'Not found') } finally { setBusy(false) }
  }
  return (
    <div className="contact-finder">
      <input className="input" placeholder="Member ID or mobile – e.g. ABVP-TS-HYD-000123 or 98480 12345" value={q} onChange={(e) => setQ(e.target.value)}
        onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); find() } }} aria-label="Find a person by member ID or mobile" />
      <button type="button" className="btn small" disabled={busy || q.trim().length < 4} onClick={find}>{busy ? 'Finding…' : 'Find & add'}</button>
      {msg && <small className="muted" style={{ flexBasis: '100%' }}>{msg}</small>}
    </div>
  )
}

/** The programme as the organiser checks it: day by day, in time order, with the speakers. */
function SessionDays({ list, days, onOpen }: { list: Item[]; days: string[]; onOpen: (i: Item) => void }) {
  const sorted = [...list].sort((a, b) => (a.starts_at ?? '9999').localeCompare(b.starts_at ?? '9999'))
  const groups = new Map<string, Item[]>()
  sorted.forEach((i) => { const key = i.starts_at ? istDay(i.starts_at) : 'none'; groups.set(key, [...(groups.get(key) ?? []), i]) })
  return (
    <div className="sched">
      {[...groups.entries()].map(([day, items]) => (
        <div key={day} className="sched-day">
          <h4>{day === 'none' ? 'No time set yet' : `${days.indexOf(day) >= 0 ? `Day ${days.indexOf(day) + 1} · ` : ''}${niceDay(day)}`}</h4>
          {items.map((i) => (
            <button key={i.id} className="sched-row" onClick={() => onOpen(i)} style={{ ['--gi' as string]: i.color ?? 'var(--saffron)' }}>
              <span className="sched-time">{i.starts_at ? niceTime(i.starts_at) : '–'}{i.ends_at && <small>{niceTime(i.ends_at)}</small>}</span>
              <span className="sched-body">
                <b>{i.title}</b>
                {i.subtitle && <span className="muted">{i.subtitle}</span>}
                {(i.speakers?.length ?? 0) > 0 && <span className="sched-sp">🎤 {i.speakers!.map((x) => (x.role ? `${x.name} (${x.role})` : x.name)).join(', ')}</span>}
                {i.location && <span className="gi-loc">📍 {i.location}</span>}
              </span>
            </button>
          ))}
        </div>
      ))}
    </div>
  )
}

function Settings({ guide, id, onSaved }: { guide: Guide; id: number; onSaved: (m: string) => void }) {
  const [s, setS] = useState({ guide_enabled: guide.settings.guide_enabled, delegate_registration_open: !!guide.settings.delegate_registration_open, return_form_open: !!guide.settings.return_form_open, guide_open_first: guide.settings.guide_open_first !== false, venue_lat: guide.settings.venue_lat?.toString() ?? '', venue_lng: guide.settings.venue_lng?.toString() ?? '', helpline_phone: guide.settings.helpline_phone ?? '' })
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  async function save(e?: FormEvent, enabled = s.guide_enabled, delegates = s.delegate_registration_open, returns = s.return_form_open, first = s.guide_open_first) {
    e?.preventDefault()
    setBusy(true)
    setErr(null)
    try {
      await api.put(`/admin/events/${id}/guide/settings`, { guide_enabled: enabled, delegate_registration_open: delegates, return_form_open: returns, guide_open_first: first, venue_lat: s.venue_lat || null, venue_lng: s.venue_lng || null, helpline_phone: s.helpline_phone || null })
      onSaved(`${enabled ? 'Guide is on.' : 'Guide is off.'} Delegate form ${delegates ? 'on' : 'off'}, return travel form ${returns ? 'on' : 'off'}.${!delegates && !returns ? ' The whole guide is open to everyone without sign-in.' : ''}`)
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  return (
    <form className="card guide-settings" onSubmit={save}>
      <div className="gs-switch">
        <button type="button" role="switch" aria-checked={s.guide_enabled} className={`switch ${s.guide_enabled ? 'on' : ''}`} disabled={busy}
          onClick={() => { const v = !s.guide_enabled; setS({ ...s, guide_enabled: v }); save(undefined, v) }}><i /></button>
        <div><b>Conference guide {s.guide_enabled ? 'is on' : 'is off'}</b><span className="muted">{s.guide_enabled ? 'Everyone who opens the app sees it – no sign-in needed.' : 'Fill it in first; switch on when ready.'}</span></div>
      </div>
      <div className="gs-switch">
        <button type="button" role="switch" aria-checked={s.delegate_registration_open} className={`switch ${s.delegate_registration_open ? 'on' : ''}`} disabled={busy}
          onClick={() => { const v = !s.delegate_registration_open; setS({ ...s, delegate_registration_open: v }); save(undefined, s.guide_enabled, v) }}><i /></button>
        <div><b>Delegate form {s.delegate_registration_open ? 'is on' : 'is off'}</b><span className="muted">{s.delegate_registration_open ? 'People sign in and fill the delegate form before Accommodation and Transport open.' : 'No form: Accommodation and Transport are open to everyone.'}</span></div>
      </div>
      <div className="gs-switch">
        <button type="button" role="switch" aria-checked={s.return_form_open} className={`switch ${s.return_form_open ? 'on' : ''}`} disabled={busy}
          onClick={() => { const v = !s.return_form_open; setS({ ...s, return_form_open: v }); save(undefined, s.guide_enabled, s.delegate_registration_open, v) }}><i /></button>
        <div><b>Return travel form {s.return_form_open ? 'is on' : 'is off'}</b><span className="muted">{s.return_form_open ? 'People sign in and say when and how they go back, and if they need a drop. See Logistics → Return travel.' : 'Switch on near the end of the conference.'}</span></div>
      </div>
      <div className="gs-switch">
        <button type="button" role="switch" aria-checked={s.guide_open_first} className={`switch ${s.guide_open_first ? 'on' : ''}`} disabled={busy}
          onClick={() => { const v = !s.guide_open_first; setS({ ...s, guide_open_first: v }); save(undefined, s.guide_enabled, s.delegate_registration_open, s.return_form_open, v) }}><i /></button>
        <div><b>Open the guide first {s.guide_open_first ? 'is on' : 'is off'}</b><span className="muted">{s.guide_open_first ? 'From 2 days before until the end, the app opens on the guide for delegates who sent the delegate form. Everyone else opens the app as usual.' : 'The app always opens on the home screen.'}</span></div>
      </div>
      <p className="muted" style={{ gridColumn: '1 / -1', margin: 0 }}>{!s.delegate_registration_open && !s.return_form_open ? 'Both forms are off, so anyone can open the whole guide without signing in.' : 'Only the forms that are on are shown. Sign-in is needed only to fill a form.'}</p>
      <div className="field"><label htmlFor="g-hl">Helpline</label><input id="g-hl" className="input" placeholder="24x7 number" value={s.helpline_phone} onChange={(e) => setS({ ...s, helpline_phone: e.target.value })} /></div>
      <div className="field"><label htmlFor="g-lat">Venue latitude</label><input id="g-lat" className="input" inputMode="decimal" placeholder="17.385" value={s.venue_lat} onChange={(e) => setS({ ...s, venue_lat: e.target.value })} /></div>
      <div className="field"><label htmlFor="g-lng">Venue longitude</label><input id="g-lng" className="input" inputMode="decimal" placeholder="78.4867" value={s.venue_lng} onChange={(e) => setS({ ...s, venue_lng: e.target.value })} /></div>
      <button className="btn" disabled={busy}>Save</button>
      <ErrorBox error={err} />
    </form>
  )
}

function Editor({ eventId, kinds, prants, days = [], item: initialItem, initial, onClose, onSaved }: {
  eventId: number; kinds: Kind[]; prants: string[]; days?: string[]; item: Item | null; initial: Draft
  onClose: () => void; onSaved: (msg: string, keepOpen?: boolean) => void
}) {
  // After "Add", the drawer stays open on the new item so photos and videos can be added at once.
  const [item, setItem] = useState<Item | null>(initialItem)
  const [pending, setPending] = useState<File[]>([])
  const [d, setD] = useState<Draft>(initial)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [photos, setPhotos] = useState<string[]>(initialItem?.photo_urls ?? [])
  const [videos, setVideos] = useState<Video[]>(initialItem?.videos ?? [])
  const [vTitle, setVTitle] = useState('')
  const [vUrl, setVUrl] = useState('')
  const [progress, setProgress] = useState<string | null>(null)
  const gallery = d.kind === 'gallery'
  const maxPhotos = gallery ? 60 : d.kind === 'samiti' ? 1 : d.kind === 'magazine' ? 12 : 8
  const kindLabel = kinds.find((k) => k.kind === d.kind)?.title ?? d.kind
  const set = (patch: Partial<Draft>) => setD({ ...d, ...patch })
  const setContact = (i: number, patch: Partial<Contact>) => set({ contacts: d.contacts.map((c, j) => (j === i ? { ...c, ...patch } : c)) })

  useEffect(() => {
    const esc = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose() }
    window.addEventListener('keydown', esc)
    return () => window.removeEventListener('keydown', esc)
  }, [onClose])

  async function save(e: FormEvent) {
    e.preventDefault()
    setBusy(true)
    setErr(null)
    const body = {
      ...d,
      tags: d.tags.split(',').map((t) => t.trim()).filter(Boolean),
      steps: d.steps.split('\n').map((t) => t.trim()).filter(Boolean),
      lat: d.lat || null, lng: d.lng || null, distance_km: d.distance_km || null, color: d.color || null,
      contacts: d.kind === 'samiti'
        ? (d.contacts[0]?.phone || d.contacts[0]?.member_id ? [{ name: d.title, role: d.subtitle || null, phone: d.contacts[0].phone || null, member_id: d.contacts[0].member_id || null, is_lead: true }] : [])
        : d.contacts.filter((c) => c.name || c.member_id).map((c) => ({ name: c.name || null, role: c.role || null, phone: c.phone || null, member_id: c.member_id || null, is_lead: c.is_lead })),
      ...(d.kind === 'magazine' ? { starts_at: d.day ? `${d.day}T09:00` : null } : {}),
      ...(d.kind === 'session' ? {
        starts_at: d.day && d.start ? `${d.day}T${d.start}` : null,
        ends_at: d.day && d.end ? `${d.day}T${d.end}` : null,
        speakers: d.speakers.filter((x) => x.name.trim()).map((x) => ({ name: x.name.trim(), role: x.role?.trim() || null })),
      } : {}),
      day: undefined, start: undefined, end: undefined,
    }
    try {
      if (item) {
        await api.patch(`/admin/guide-items/${item.id}`, body)
        onSaved(`Saved “${d.title}”.`)
      } else {
        const r = await api.post<Item>(`/admin/events/${eventId}/guide/items`, body)
        setItem(r.data)
        if (pending.length) {
          const files = pending
          setPending([])
          await upload(files, r.data)
        }
        onSaved(d.kind === 'gallery' ? `Added album “${d.title}”. Add more photos and videos below.` : `Added “${d.title}”.`, true)
      }
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  async function upload(files: File[], target: Item | null = item) {
    if (!files.length) return
    if (!target) {
      // Not saved yet: keep the files and upload them right after "Add".
      setPending([...pending, ...files].slice(0, maxPhotos))
      return
    }
    setBusy(true); setErr(null)
    try {
      for (const [n, file] of files.slice(0, maxPhotos - photos.length).entries()) {
        setProgress(`Uploading photo ${n + 1} of ${files.length}…`)
        const form = new FormData()
        form.append('photo', file)
        const r = await api.post<Item>(`/admin/guide-items/${target.id}/photos`, form)
        setPhotos(r.data.photo_urls)
      }
      onSaved(files.length > 1 ? `${files.length} photos added.` : 'Photo added.', true)
    } catch (x) { setErr(x) } finally { setBusy(false); setProgress(null) }
  }
  async function addVideo(file?: File) {
    if (!item || (!file && !vUrl.trim())) return
    const form = new FormData()
    if (file) form.append('video', file)
    else form.append('url', vUrl.trim())
    if (vTitle.trim()) form.append('title', vTitle.trim())
    setBusy(true); setErr(null)
    if (file) setProgress(`Uploading ${file.name} (${Math.round(file.size / 1048576)} MB)… keep this window open.`)
    try {
      const r = await api.post<Item>(`/admin/guide-items/${item.id}/videos`, form)
      setVideos(r.data.videos ?? []); setVTitle(''); setVUrl('')
      onSaved('Video added.', true)
    } catch (x) { setErr(x) } finally { setBusy(false); setProgress(null) }
  }
  async function removeVideo(i: number) {
    if (!item || !confirm('Remove this video?')) return
    const r = await api.del<Item>(`/admin/guide-items/${item.id}/videos/${i}`)
    setVideos(r.data.videos ?? [])
    onSaved('Video removed.', true)
  }
  async function removePhoto(i: number) {
    if (!item) return
    const r = await api.del<Item>(`/admin/guide-items/${item.id}/photos/${i}`)
    setPhotos(r.data.photo_urls)
    onSaved('Photo removed.', true)
  }
  async function remove() {
    if (!item || !confirm(`Delete “${item.title}” from the guide?`)) return
    await api.del(`/admin/guide-items/${item.id}`)
    onSaved(`Deleted “${item.title}”.`)
  }

  const maps = ['arrival', 'stay', 'tourist', 'facility', 'office'].includes(d.kind)
  // Each section asks only what it needs.
  const k = d.kind
  const samiti = k === 'samiti'
  const mag = k === 'magazine'
  const show = {
    where: k !== 'gallery' && !samiti && !mag,
    timings: !['gallery', 'emergency', 'session', 'samiti', 'magazine'].includes(k),
    landmark: !['gallery', 'exhibit', 'session', 'emergency', 'samiti', 'magazine'].includes(k),
    color: ['food', 'office', 'facility', 'stay', 'exhibit', 'session'].includes(k),
    tags: !['gallery', 'exhibit', 'samiti', 'magazine'].includes(k),
    contacts: k !== 'gallery' && !samiti && !mag,
  }
  const samitiContact = d.contacts[0] ?? { name: '', role: '', phone: '', is_lead: true, member_id: '' }
  const setSamitiContact = (patch: Partial<Contact>) => set({ contacts: [{ ...samitiContact, ...patch }] })
  const tourist = k === 'tourist'
  const ev = k === 'exhibit' ? (d.variant || 'showcase') : null
  const photoFirst = k === 'gallery' || k === 'exhibit' || k === 'tourist' || mag
  const labels = {
    title: mag ? 'Headline *' : k === 'gallery' ? 'Album name *' : ev === 'martyr' ? 'Name *' : ev === 'timeline' ? 'What happened *' : k === 'exhibit' ? 'Exhibit / stall name *' : k === 'session' ? 'Programme *' : tourist ? 'Place name *' : 'Name *',
    sub: mag ? 'One line summary (optional)' : k === 'gallery' ? 'Date or programme' : ev === 'martyr' ? 'One line – where and why they gave their life' : ev === 'timeline' ? 'One line' : k === 'exhibit' ? 'Theme – one line' : tourist ? 'Why visit – one line' : 'Short line',
    about: mag ? 'The article *' : k === 'gallery' ? 'About this album' : ev === 'martyr' ? 'Their story' : ev === 'timeline' ? 'What happened – the story' : k === 'exhibit' ? 'What it is – the story visitors read' : tourist ? 'About the place – history, what to see' : 'About',
    where: k === 'exhibit' ? 'Hall and stall number' : k === 'session' ? 'Hall / stage' : tourist ? 'Area / address' : 'Where exactly',
  }
  const photoBlock = (
    <fieldset className="fs">
      <legend>{mag ? 'Photos – the first one is the cover (up to 12)' : k === 'gallery' ? 'Photos' : ev === 'martyr' ? 'Photo – a clear portrait first' : ev === 'timeline' ? 'Photos from that time' : k === 'exhibit' ? 'Pictures of the exhibit' : tourist ? 'Photos – the first one is the cover' : 'Photos'}</legend>
      <div className="ph-grid">
        {photos.map((u, i) => (
          <div key={u} className="ph"><img src={u} alt={`Photo ${i + 1}`} /><button type="button" onClick={() => removePhoto(i)} aria-label={`Remove photo ${i + 1}`}>✕</button></div>
        ))}
        {pending.map((f, i) => (
          <div key={`p${i}`} className="ph"><img src={URL.createObjectURL(f)} alt={f.name} /><button type="button" onClick={() => setPending(pending.filter((_, j) => j !== i))} aria-label={`Remove ${f.name}`}>✕</button></div>
        ))}
        {photos.length + pending.length < maxPhotos && <label className="ph add">+<input type="file" accept="image/jpeg,image/png,image/webp" multiple hidden onChange={(e) => { upload(Array.from(e.target.files ?? [])); e.target.value = '' }} /></label>}
      </div>
      {!item && pending.length > 0 && <small className="muted">{pending.length} photo{pending.length === 1 ? '' : 's'} will upload when you press “Add to guide”.</small>}
      {gallery && <small className="muted">Up to {maxPhotos} photos per album – pick many at once. {photos.length}/{maxPhotos}</small>}
      {progress && <div className="notice" role="status">{progress}</div>}
    </fieldset>
  )
  // Portal: the page wrapper animates with a transform, which would trap a fixed overlay inside it.
  return createPortal(
    <div className="drawer-wrap" onMouseDown={(e) => { if (e.target === e.currentTarget) onClose() }}>
      <form className="drawer" onSubmit={save} aria-label={`${item ? 'Edit' : 'Add'} ${kindLabel}`}>
        <header className="drawer-head">
          <div><small className="muted">{EMOJI[d.kind]} {kindLabel}</small><h2>{item ? 'Edit' : 'Add'} {d.title || kindLabel.toLowerCase()}</h2></div>
          <button type="button" className="icon-btn" onClick={onClose} aria-label="Close">✕</button>
        </header>
        <div className="drawer-body">
          <ErrorBox error={err} />
          {item?.stay && (
            <div className="notice" style={{ margin: 0 }}>
              🔗 Linked to <b>Logistics → Stay</b>: {item.stay.rooms} rooms, {item.stay.beds} beds{item.stay.for_gender !== 'any' ? ` (${item.stay.for_gender === 'female' ? 'women' : 'men'} only)` : ''}.
              Delegates given a bed here see this page as <b>Your stay</b>. Add the Pramukh, photos and map here; prants, rooms and beds are managed under Logistics.
            </div>
          )}
          {d.kind === 'stay' && item?.stay && (
            <div className="field"><label>Prants</label>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, alignItems: 'center' }}>
                {item.stay.prants.length ? item.stay.prants.map((p) => <span key={p} className="pill">{p}</span>) : <span className="pill warn">None chosen yet</span>}
                <span className="muted" style={{ fontSize: 12 }}>Chosen under Logistics → Stay</span>
              </div>
            </div>
          )}
          {d.kind === 'stay' && !item?.stay && (
            <div className="field"><label htmlFor="gi-region">Prant (state) *</label>
              <input id="gi-region" className="input" list="prants" required value={d.region ?? ''} onChange={(e) => set({ region: e.target.value })} placeholder="Konkan (Mumbai)" />
              <datalist id="prants">{prants.map((p) => <option key={p} value={p} />)}</datalist>
            </div>
          )}
          {ev && (
            <div className="field"><label>Type</label>
              <div className="ex-types" role="radiogroup" aria-label="Exhibition type">
                {EXHIBIT_TYPES.map(([v, l, hint]) => (
                  <button key={v} type="button" role="radio" aria-checked={ev === v} className={`ex-type ${ev === v ? 'on' : ''}`} onClick={() => set({ variant: v })}>
                    <b>{l}</b><small>{hint}</small>
                  </button>
                ))}
              </div>
            </div>
          )}
          {(ev === 'timeline' || ev === 'martyr') && (
            <div className="field"><label htmlFor="gi-year">{ev === 'timeline' ? 'Year *' : 'Life years'}</label>
              <input id="gi-year" className="input" required={ev === 'timeline'} maxLength={80} value={d.region ?? ''} onChange={(e) => set({ region: e.target.value })} placeholder={ev === 'timeline' ? '1949, or 1975 – 77' : '1950 – 1974'} />
              {ev === 'timeline' && <small className="muted">The timeline is put in order by this year, oldest first.</small>}
            </div>
          )}
          {samiti && (
            <div className="field"><label htmlFor="gi-role">Responsibility *</label>
              <input id="gi-role" className="input" required autoComplete="off" maxLength={160} value={d.subtitle ?? ''} onChange={(e) => set({ subtitle: e.target.value })} placeholder="Type it – e.g. Program Head" />
            </div>
          )}
          <div className="field"><label htmlFor="gi-title">{labels.title}</label><input id="gi-title" className="input" required value={d.title} onChange={(e) => set({ title: e.target.value })} placeholder={d.kind === 'stay' ? 'SVIT Engineering College' : d.kind === 'arrival' ? 'RGI Airport' : ev === 'timeline' ? 'ABVP is founded' : ev === 'martyr' ? 'Full name' : 'Name'} /></div>
          {!samiti && <div className="field"><label htmlFor="gi-sub">{labels.sub}</label><input id="gi-sub" className="input" value={d.subtitle ?? ''} onChange={(e) => set({ subtitle: e.target.value })} placeholder={k === 'food' ? 'What is served' : k === 'gallery' ? '24 Dec · Inauguration' : ev === 'martyr' ? 'Kerala · attacked while organising students' : ev === 'timeline' ? 'Students come together for national reconstruction' : k === 'exhibit' ? 'ABVP – 75 years of student movement' : tourist ? 'Iconic 16th-century monument' : 'One line under the name'} /></div>}
          {samiti && (
            <div className="row2">
              <div className="field"><label htmlFor="gi-sphone">Mobile (optional)</label><input id="gi-sphone" className="input" inputMode="tel" value={samitiContact.phone ?? ''} onChange={(e) => setSamitiContact({ phone: e.target.value })} placeholder="98480 12345" /><small className="muted">Shown with a Call button. Leave empty to show only the name.</small></div>
              <div className="field"><label htmlFor="gi-smember">Member ID (optional)</label><input id="gi-smember" className="input mono" value={samitiContact.member_id ?? ''} onChange={(e) => setSamitiContact({ member_id: e.target.value })} placeholder="ABVP-IN-000123" /><small className="muted">Links their profile and blue tick; their mobile is used if the box is empty.</small></div>
            </div>
          )}
          {k === 'session' && (
            <fieldset className="fs">
              <legend>Day and time</legend>
              {days.length > 0 && (
                <div className="chips" role="radiogroup" aria-label="Day" style={{ marginBottom: 10 }}>
                  {days.map((day, n) => (
                    <button key={day} type="button" role="radio" aria-checked={d.day === day} className={`chip ${d.day === day ? 'on' : ''}`} onClick={() => set({ day })}>
                      Day {n + 1} · {niceDay(day)}
                    </button>
                  ))}
                </div>
              )}
              <div className="row3">
                <div className="field"><label htmlFor="gi-day">Date *</label><input id="gi-day" type="date" className="input" required value={d.day} onChange={(e) => set({ day: e.target.value })} /></div>
                <div className="field"><label htmlFor="gi-start">Starts *</label><input id="gi-start" type="time" className="input" required value={d.start} onChange={(e) => set({ start: e.target.value })} /></div>
                <div className="field"><label htmlFor="gi-end">Ends</label><input id="gi-end" type="time" className="input" value={d.end} min={d.start || undefined} onChange={(e) => set({ end: e.target.value })} /></div>
              </div>
              <small className="muted">India time. The app and website show the programme day by day in this order.</small>
            </fieldset>
          )}
          {k === 'session' && (
            <fieldset className="fs">
              <legend>Who is addressing</legend>
              {d.speakers.map((sp, i) => (
                <div key={i} className="row2 speaker-row">
                  <input className="input" placeholder="Name – e.g. Shri Rajsharan Shahi" aria-label={`Speaker ${i + 1} name`} value={sp.name} onChange={(e) => set({ speakers: d.speakers.map((x, j) => (j === i ? { ...x, name: e.target.value } : x)) })} />
                  <div style={{ display: 'flex', gap: 6 }}>
                    <input className="input" placeholder="Role – National President" aria-label={`Speaker ${i + 1} role`} value={sp.role ?? ''} onChange={(e) => set({ speakers: d.speakers.map((x, j) => (j === i ? { ...x, role: e.target.value } : x)) })} />
                    <button type="button" className="btn small ghost" onClick={() => set({ speakers: d.speakers.filter((_, j) => j !== i) })} aria-label={`Remove speaker ${i + 1}`}>✕</button>
                  </div>
                </div>
              ))}
              <button type="button" className="btn small" onClick={() => set({ speakers: [...d.speakers, { name: '', role: '' }] })}>+ Add speaker</button>
            </fieldset>
          )}
          {mag && (
            <div className="field"><label htmlFor="gi-mday">Date *</label>
              <input id="gi-mday" type="date" className="input" required value={d.day} onChange={(e) => set({ day: e.target.value })} style={{ maxWidth: 220 }} />
            </div>
          )}
          {photoFirst && photoBlock}
          {photoFirst && <div className="field"><label htmlFor="gi-desc">{labels.about}</label><textarea id="gi-desc" className="input" rows={k === 'exhibit' ? 6 : mag ? 12 : 3} required={mag} value={d.description ?? ''} onChange={(e) => set({ description: e.target.value })} placeholder={k === 'exhibit' ? 'What visitors see here, the history behind it, who made it…' : tourist ? 'Built in 1591 by… Best seen in the evening when…' : ''} /></div>}
          {(show.where || show.timings) && <div className="row2">
            {show.where && <div className="field"><label htmlFor="gi-loc">{labels.where}</label><input id="gi-loc" className="input" value={d.location ?? ''} onChange={(e) => set({ location: e.target.value })} placeholder="Hall B, Stall 7, left of the stage" /></div>}
            {show.timings && <div className="field"><label htmlFor="gi-time">Timings</label>
              <TimeRange value={d.timings ?? ''} onChange={(v) => set({ timings: v })} />
              <input id="gi-time" className="input" value={d.timings ?? ''} onChange={(e) => set({ timings: e.target.value })} placeholder="7:00 AM – 10:00 PM, or 24 hours" style={{ marginTop: 6 }} />
            </div>}
          </div>}
          {(show.landmark || show.color) && <div className="row2">
            {show.landmark && <div className="field"><label htmlFor="gi-mark">{tourist ? 'Entry and tickets' : 'How to spot it'}</label><input id="gi-mark" className="input" value={d.landmark ?? ''} onChange={(e) => set({ landmark: e.target.value })} placeholder={tourist ? '₹25 Indians · Closed Friday' : 'Green flag with a lotus'} /></div>}
            {show.color && <div className="field"><label htmlFor="gi-color">Colour</label>
              <div className="color-row">
                <input id="gi-color" type="color" value={d.color ?? '#E3620C'} onChange={(e) => set({ color: e.target.value.toUpperCase() })} />
                {d.color ? <button type="button" className="btn small ghost" onClick={() => set({ color: null })}>No colour</button> : <span className="muted">Optional</span>}
              </div>
            </div>}
          </div>}
          {show.tags && <div className="field"><label htmlFor="gi-tags">{tourist ? 'Category' : 'Tags'}</label>
            {tourist && <div className="tp-picks">{TOURIST_TAGS.map((t) => {
              const cur = d.tags.split(',').map((x) => x.trim()).filter(Boolean)
              const on = cur.some((x) => x.toLowerCase() === t.toLowerCase())
              return <button type="button" key={t} className={`tp-pick ${on ? 'on' : ''}`} aria-pressed={on} onClick={() => set({ tags: (on ? cur.filter((x) => x.toLowerCase() !== t.toLowerCase()) : [...cur, t]).join(', ') })}>{on ? '✓ ' : '+ '}{t}</button>
            })}</div>}
            <input id="gi-tags" className="input" value={d.tags} onChange={(e) => set({ tags: e.target.value })} placeholder={tourist ? 'Pick above or type, separated by commas' : 'Veg, Jain, Girls, 24x7 – separated by commas'} style={tourist ? { marginTop: 6 } : undefined} /></div>}
          {!photoFirst && <div className="field"><label htmlFor="gi-desc">{labels.about}</label><textarea id="gi-desc" className="input" rows={3} value={d.description ?? ''} onChange={(e) => set({ description: e.target.value })} /></div>}

          {maps && (
            <fieldset className="fs">
              <legend>Map and how to reach</legend>
              <div className="row3">
                <div className="field"><label htmlFor="gi-lat">Latitude</label><input id="gi-lat" className="input" inputMode="decimal" value={d.lat} onChange={(e) => set({ lat: e.target.value })} placeholder="17.2403" /></div>
                <div className="field"><label htmlFor="gi-lng">Longitude</label><input id="gi-lng" className="input" inputMode="decimal" value={d.lng} onChange={(e) => set({ lng: e.target.value })} placeholder="78.4294" /></div>
                <div className="field"><label htmlFor="gi-km">Road km to venue</label><input id="gi-km" className="input" inputMode="decimal" value={d.distance_km} onChange={(e) => set({ distance_km: e.target.value })} placeholder="32" /></div>
              </div>
              <div className="row2">
                <div className="field"><label htmlFor="gi-tt">Travel time</label><input id="gi-tt" className="input" value={d.travel_time ?? ''} onChange={(e) => set({ travel_time: e.target.value })} placeholder="50 min by shuttle" /></div>
                <div className="field"><label htmlFor="gi-map">Map link (optional)</label><input id="gi-map" className="input" value={d.map_url ?? ''} onChange={(e) => set({ map_url: e.target.value })} placeholder="https://maps.google.com/…" /></div>
              </div>
              <div className="field"><label htmlFor="gi-steps">Steps to reach (one per line)</label><textarea id="gi-steps" className="input" rows={4} value={d.steps} onChange={(e) => set({ steps: e.target.value })} placeholder={'Exit at Gate 4\nFind the saffron ABVP desk\nBoard the shuttle'} /></div>
              <small className="muted">Tip: in Google Maps, long-press a spot to copy its latitude and longitude. Without road km, the app shows straight-line distance from the venue pin.</small>
            </fieldset>
          )}

          {show.contacts && <fieldset className="fs">
            <legend>{k === 'exhibit' ? 'Guide at the stall (optional)' : 'Who to contact'}</legend>
            <ContactFinder onFound={(f) => {
              // Fill the first empty row, or add a new one.
              const at = d.contacts.findIndex((c) => !c.name && !c.member_id && !c.phone)
              const row = { name: f.name, role: d.contacts.length === 0 || at === 0 ? 'Lead' : 'Team', phone: '', is_lead: d.contacts.length === 0 || (at === 0 && d.contacts[0].is_lead), member_id: f.member_id ?? '' }
              set({ contacts: at >= 0 ? d.contacts.map((c, j) => (j === at ? { ...c, name: f.name, member_id: f.member_id ?? '', phone: f.member_id ? '' : (f.mobile ?? '') } : c)) : [...d.contacts, { ...row, phone: f.member_id ? '' : (f.mobile ?? '') }] })
            }} />
            {d.contacts.map((c, i) => (
              <div key={i} className={`contact-row ${c.is_lead ? 'lead' : ''}`}>
                <label className="lead-toggle" title="Lead"><input type="checkbox" checked={c.is_lead} onChange={(e) => setContact(i, { is_lead: e.target.checked })} />★</label>
                <input className="input" placeholder="Name" value={c.name} onChange={(e) => setContact(i, { name: e.target.value })} aria-label={`Contact ${i + 1} name`} />
                <input className="input" placeholder="Role" value={c.role ?? ''} onChange={(e) => setContact(i, { role: e.target.value })} aria-label={`Contact ${i + 1} role`} />
                <input className="input" placeholder="Phone" value={c.phone ?? ''} onChange={(e) => setContact(i, { phone: e.target.value })} aria-label={`Contact ${i + 1} phone`} />
                <input className="input mono" placeholder="Member ID" value={c.member_id ?? ''} onChange={(e) => setContact(i, { member_id: e.target.value })} aria-label={`Contact ${i + 1} member ID`} title="Optional: link a member; their mobile is used if phone is empty" />
                <button type="button" className="btn small ghost" onClick={() => set({ contacts: d.contacts.filter((_, j) => j !== i) })} aria-label={`Remove contact ${i + 1}`}>✕</button>
              </div>
            ))}
            <button type="button" className="btn small" onClick={() => set({ contacts: [...d.contacts, { name: '', role: 'Team', phone: '', is_lead: false, member_id: '' }] })}>+ Add person</button>
            <small className="muted">★ marks the lead, shown first. These numbers are public: anyone who opens the guide can call them. Add a Member ID to link someone; their verified badge and mobile are used.</small>
          </fieldset>}

          {!photoFirst && photoBlock}
          {gallery && !item && <p className="muted" style={{ fontSize: 13 }}>Videos can be added right after you press “Add to guide”.</p>}
          {item && gallery && (
            <fieldset className="fs">
              <legend>Videos</legend>
              {videos.length > 0 && (
                <div className="vid-list">
                  {videos.map((v, i) => (
                    <div key={i} className="vid">
                      <a href={v.url ?? '#'} target="_blank" rel="noreferrer" className="vid-thumb" style={v.thumb_url ? { backgroundImage: `url(${v.thumb_url})` } : undefined}>▶</a>
                      <div style={{ flex: 1, minWidth: 0 }}>
                        <b>{v.title || (v.kind === 'file' ? 'Video' : 'Video link')}</b>
                        <div className="muted" style={{ fontSize: 12 }}>{v.kind === 'file' ? 'Uploaded clip' : v.kind === 'youtube' ? 'YouTube' : 'Link'}</div>
                      </div>
                      <button type="button" className="btn small" onClick={() => removeVideo(i)}>Remove</button>
                    </div>
                  ))}
                </div>
              )}
              <input className="input" placeholder="Video title (optional) – e.g. Inauguration speech" value={vTitle} onChange={(e) => setVTitle(e.target.value)} aria-label="Video title" />
              <div style={{ display: 'flex', gap: 8, marginTop: 8 }}>
                <input className="input" placeholder="YouTube or other video link" value={vUrl} onChange={(e) => setVUrl(e.target.value)} aria-label="Video link" />
                <button type="button" className="btn" disabled={busy || !vUrl.trim()} onClick={() => addVideo()}>Add link</button>
              </div>
              <label className="btn" style={{ marginTop: 8, display: 'inline-flex' }}>
                ⬆ Upload a video (mp4, up to 100 MB)
                <input type="file" accept="video/mp4,video/quicktime,video/webm" hidden onChange={(e) => { addVideo(e.target.files?.[0]); e.target.value = '' }} />
              </label>
              <small className="muted" style={{ display: 'block', marginTop: 6 }}>Long videos: upload them to YouTube (they can be unlisted) and add the link – they play smoothly on every phone.</small>
            </fieldset>
          )}
        </div>
        <footer className="drawer-foot">
          {item && !item.stay_id && <button type="button" className="btn danger" onClick={remove}>Delete</button>}
          <div className="grow" />
          <button type="button" className="btn" onClick={onClose}>Cancel</button>
          <button className="btn primary" disabled={busy}>{busy ? 'Saving…' : item ? 'Save changes' : 'Add to guide'}</button>
        </footer>
      </form>
    </div>,
    document.body,
  )
}
