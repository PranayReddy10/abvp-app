import { AnimatePresence, motion } from 'framer-motion'
import { useEffect, useMemo, useState } from 'react'
import { Link, Navigate, useNavigate, useParams } from 'react-router-dom'
import { useAuth } from '../auth'
import { Avatar, ErrorBox, Icon, KIND, Orbs, Reveal, Skeleton, fmtDate, grad, telHref, useCountdown, waHref } from '../components/ui'
import type { Contact, Delegate, GuideItem, Hub, MyPickup } from '../types'
import { useSeo } from '../seo'
import { useFeatures } from '../analytics'
import { useFetch } from '../useFetch'
import Lightbox from '../components/Lightbox'
import TouristPlaces from '../components/TouristPlaces'
import Exhibition from '../components/Exhibition'

function When({ starts, ends }: { starts: string; ends: string }) {
  const c = useCountdown(starts)
  const live = c.done && Date.now() < new Date(ends).getTime()
  return <span className="chip" style={{ background: 'rgba(255,255,255,.18)', color: '#fff' }}>{live ? <><span className="live-dot" style={{ marginRight: 8 }} />Live now</> : `${fmtDate(starts)} · in ${c.d} days`}</span>
}

/** Sections that need the delegate form first. */
const FORM_KINDS = ['stay', 'arrival']

/** The campus map, big: a preview of the whole place plus its marked places to jump to. */
function CampusMapCard({ eventId, map }: { eventId: string | undefined; map: NonNullable<Hub['campus_map']> }) {
  // Places on the campus first; stations and airports are outside it.
  const on = map.pins.filter((p) => p.kind !== 'arrival')
  return (
    <div className="card campus-big">
      <Link to={`/guide/${eventId}/map`} className="campus-big-img" aria-label="Open the campus map">
        <img src={map.url} alt="Campus map" loading="lazy" />
        <span className="campus-open"><Icon name="arrow" size={15} /> Open map</span>
      </Link>
      <div className="campus-big-body">
        <small>CAMPUS MAP · <span className="hi">परिसर मानचित्र</span></small>
        <b>See the whole conference place</b>
        <span className="muted">{map.pins.length} places marked{on.length ? ' – tap one to find it on the map' : ''}</span>
        {on.length > 0 && (
          <div className="campus-big-places">
            {on.slice(0, 14).map((p) => (
              <Link key={p.id} to={`/guide/${eventId}/map?place=${p.id}`} className="campus-place-chip">
                <span className="campus-dot" style={{ background: p.color ?? KIND[p.kind]?.b ?? 'var(--saffron)' }} />{p.title}
              </Link>
            ))}
            {on.length > 14 && <Link to={`/guide/${eventId}/map`} className="campus-place-chip more">+{on.length - 14} more</Link>}
          </div>
        )}
      </div>
    </div>
  )
}

export function GuideHub() {
  const feat = useFeatures()
  useSeo({ title: 'Conference guide', description: 'Stay, transport, food, sessions, gallery and help for delegates of the ABVP Rashtriya Adhiveshan.', noindex: true })
  const { id } = useParams()
  const { me, loading } = useAuth()
  const { data: hub, error } = useFetch<Hub>(`/events/${id}/guide`)
  // Admin decides which forms are on. With the delegate form off, the whole guide is open to everyone –
  // no sign-in. With it on, Accommodation and Transport ask for sign-in and the form first.
  const formOn = !!hub?.forms?.delegate
  const returnOn = !!hub?.forms?.return
  const dele = useFetch<Delegate>(me && formOn ? `/events/${id}/delegate` : null)
  const navigate = useNavigate()
  const [closed, setClosed] = useState(false)
  if (error) return <div className="page wrap"><ErrorBox error={error} /></div>
  if (dele.error) return <div className="page wrap"><ErrorBox error={dele.error} /></div>
  if (!hub || loading || (me && formOn && !dele.data)) return <div className="page wrap"><Skeleton h={180} n={3} /></div>
  const registered = !!dele.data?.registration
  const e = hub.event
  function open(kind: string) {
    if (kind === 'support') return navigate(`/support/${id}`)
    if (formOn && !registered && FORM_KINDS.includes(kind)) {
      if (!me) navigate(`/login?next=${encodeURIComponent(`/conference/${id}/register?next=${kind}`)}`)
      else if (dele.data?.open) navigate(`/conference/${id}/register?next=${kind}`)
      else setClosed(true)
      return
    }
    navigate(`/guide/${id}/${kind}`)
  }
  const returnLink = me ? `/guide/${id}/return` : `/login?next=${encodeURIComponent(`/guide/${id}/return`)}`
  const room = hub.my_room ?? null
  const stay = room?.item ?? hub.my_stays[0]
  const lead = stay?.contacts.find((c) => c.is_lead)
  return (
    <div style={{ paddingBottom: 60 }}>
      <section className="hero" style={{ minHeight: 0, padding: '120px 0 110px' }}>
        <Orbs />
        <div className="wrap" style={{ display: 'block' }}>
          <motion.div initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }} style={{ display: 'grid', gap: 14, maxWidth: 760 }}>
            <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
              <When starts={e.starts_at} ends={e.ends_at} />
              {e.helpline && <a className="chip" href={telHref(e.helpline)} style={{ background: '#fff', color: 'var(--ink)' }}><Icon name="phone" size={15} />&nbsp;Helpline {e.helpline}</a>}
            </div>
            <span style={{ opacity: .85, fontWeight: 600 }}>Conference guide · <span className="hi">अधिवेशन मार्गदर्शिका</span></span>
            <h1 style={{ fontSize: 'clamp(34px, 5vw, 58px)', fontWeight: 800 }}>{e.title}</h1>
            <p style={{ display: 'flex', gap: 8, opacity: .9 }}><Icon name="pin" /> {e.venue}</p>
            <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
              {registered && <span className="chip" style={{ background: 'rgba(255,255,255,.18)', color: '#fff' }}><Icon name="check" size={15} />&nbsp;Registered as delegate</span>}
              {registered && dele.data?.open && <Link to={`/conference/${e.id}/register?edit=1`} className="btn sm" style={{ background: '#fff', color: 'var(--deep)' }}><Icon name="edit" size={16} /> Edit my delegate form</Link>}
            </div>
          </motion.div>
        </div>
      </section>
      <div className="wrap" style={{ marginTop: -60, position: 'relative', zIndex: 3 }}>
        <Reveal>
          <div className="card" style={{ display: 'flex', alignItems: 'center', gap: 16, flexWrap: 'wrap', cursor: 'pointer' }} onClick={() => open('stay')}>
            <span className="tile ic" style={{ width: 56, height: 56, borderRadius: 18, display: 'grid', placeItems: 'center', color: '#fff', background: grad('stay') }}><Icon name="bed" size={26} /></span>
            <div style={{ flex: 1, minWidth: 200 }}>
              {room ? <>
                <small style={{ color: KIND.stay.b, fontWeight: 800, letterSpacing: '.06em' }}>YOUR STAY{room.checked_in ? ' · CHECKED IN' : ''}</small>
                <div style={{ fontWeight: 800, fontSize: 19 }}>{room.stay} · {room.room}</div>
                <div className="muted">{[room.address ?? stay?.location, lead && `Pramukh: ${lead.name}`].filter(Boolean).join(' · ')}</div>
              </> : stay ? <>
                <small style={{ color: KIND.stay.b, fontWeight: 800, letterSpacing: '.06em' }}>YOUR STAY · {hub.my_region?.toUpperCase()}</small>
                <div style={{ fontWeight: 800, fontSize: 19 }}>{stay.title}</div>
                <div className="muted">{[stay.location, lead && `Lead: ${lead.name}`].filter(Boolean).join(' · ')}</div>
              </> : <>
                <div style={{ fontWeight: 800, fontSize: 19 }}>Where am I staying?</div>
                <div className="muted">Pick your prant to see your stay and its lead{hub.signed_in ? '' : ' – or sign in to see it here'}</div>
              </>}
            </div>
            {lead?.phone ? <a className="call" href={telHref(lead.phone)} onClick={(ev) => ev.stopPropagation()} aria-label={`Call ${lead.name}`}><Icon name="phone" size={18} /></a> : <Icon name="arrow" />}
          </div>
        </Reveal>
        {returnOn && (
          <Reveal>
            <Link to={returnLink} className="card return-cta">
              <span className="tile ic" style={{ width: 56, height: 56, borderRadius: 18, display: 'grid', placeItems: 'center', color: '#fff', background: grad('arrival') }}><Icon name="arrow" size={26} /></span>
              <div style={{ flex: 1, minWidth: 200 }}>
                <small style={{ color: KIND.arrival?.b, fontWeight: 800, letterSpacing: '.06em' }}>GOING BACK · <span className="hi">वापसी यात्रा</span></small>
                <div style={{ fontWeight: 800, fontSize: 19 }}>Fill the return travel form</div>
                <div className="muted">When you leave, how, and if you need a drop to the station, bus stand or airport{me ? '' : ' – sign in first'}</div>
              </div>
              <Icon name="arrow" />
            </Link>
          </Reveal>
        )}
        {me && feat.journey && (
          <Reveal>
            <Link to="/me/journey" className="card return-cta" style={{ marginTop: 12 }}>
              <span className="tile ic" style={{ width: 56, height: 56, borderRadius: 18, display: 'grid', placeItems: 'center', color: '#fff', background: 'linear-gradient(135deg,#f6a700,#e8590c)' }}><Icon name="fire" size={26} /></span>
              <div style={{ flex: 1, minWidth: 200 }}>
                <small style={{ color: '#c97a00', fontWeight: 800, letterSpacing: '.06em' }}>YOUR STORY · <span className="hi">मेरी अभाविप यात्रा</span></small>
                <div style={{ fontWeight: 800, fontSize: 19 }}>My ABVP journey</div>
                <div className="muted">Years in ABVP, responsibilities, what you do now</div>
              </div>
              <Icon name="arrow" />
            </Link>
          </Reveal>
        )}
        <Reveal i={1}><h2 style={{ fontSize: 28, fontWeight: 800, margin: '36px 0 16px' }}>Everything you need</h2></Reveal>
        <div className="tiles">
          {[...hub.sections, { kind: 'support', title: 'Help', hindi: 'सहायता', count: hub.open_tickets }].map((s, i) => (
            <motion.button key={s.kind} className="tile" onClick={() => open(s.kind)}
              initial={{ opacity: 0, scale: .9, y: 16 }} animate={{ opacity: 1, scale: 1, y: 0 }} transition={{ delay: .1 + i * .05, type: 'spring', stiffness: 260, damping: 22 }}
              style={s.kind === 'emergency' ? { background: '#FFF4F4' } : undefined}>
              <span className="top">
                <span className="ic" style={{ background: grad(s.kind) }}><Icon name={KIND[s.kind]?.icon ?? 'sparkle'} size={26} /></span>
                {s.count > 0 && <span className="count" style={{ color: KIND[s.kind]?.b }}>{s.count}</span>}
              </span>
              <span><b>{s.title}</b><span className="hi">{s.hindi}</span></span>
            </motion.button>
          ))}
        </div>
      </div>
      {closed && (
        <div className="overlay center" onMouseDown={(ev) => { if (ev.target === ev.currentTarget) setClosed(false) }}>
          <motion.div className="card dialog" initial={{ scale: .92, opacity: 0 }} animate={{ scale: 1, opacity: 1 }} role="dialog" aria-label="Registration closed">
            <span className="ic" style={{ background: 'linear-gradient(135deg, #FF6363, #C81E1E)' }}><Icon name="clock" size={26} /></span>
            <h2>Delegate registration is closed</h2>
            <p className="muted">Accommodation and transport are for registered delegates. Registration is not open right now – please check again soon, or call the helpline.</p>
            <button className="btn dark" onClick={() => setClosed(false)}>OK</button>
          </motion.div>
        </div>
      )}
    </div>
  )
}

function Leads({ contacts, kind }: { contacts: Contact[]; kind: string }) {
  const leads = contacts.filter((c) => c.is_lead)
  const team = contacts.filter((c) => !c.is_lead)
  return (
    <div>
      {leads.map((c) => (
        <div key={c.id} className="lead-big" style={{ background: grad(kind), marginBottom: 8 }}>
          <span className="avatar">{c.name.split(' ').map((w) => w[0]).slice(0, 2).join('')}</span>
          <div style={{ flex: 1 }}><small style={{ opacity: .8, fontWeight: 700 }}>★ {c.role ?? 'Lead'}</small><div style={{ fontWeight: 800, fontSize: 17 }}>{c.name}</div>{c.phone && <small style={{ opacity: .8 }}>{c.phone}</small>}</div>
          {c.phone && c.phone.replace(/\D/g, '').length > 5 && <a className="wa" href={waHref(c.phone)} target="_blank" rel="noreferrer" aria-label={`WhatsApp ${c.name}`}><Icon name="chat" size={18} /></a>}
          {c.phone && <a className="call" href={telHref(c.phone)} aria-label={`Call ${c.name}`}><Icon name="phone" size={18} /></a>}
        </div>
      ))}
      {team.length > 0 && (
        <div className="team">
          {team.map((c) => (
            <div key={c.id} className="lead-row" style={{ background: '#fff' }}>
              <Avatar name={c.name} size={36} />
              <div style={{ flex: 1 }}><b>{c.name}</b><div className="muted" style={{ fontSize: 13.5 }}>{[c.role, c.phone].filter(Boolean).join(' · ')}</div></div>
              {c.phone && <a className="wa" href={waHref(c.phone)} target="_blank" rel="noreferrer" aria-label={`WhatsApp ${c.name}`}><Icon name="chat" size={17} /></a>}
              {c.phone && <a className="call" href={telHref(c.phone)} aria-label={`Call ${c.name}`}><Icon name="phone" size={17} /></a>}
            </div>
          ))}
        </div>
      )}
    </div>
  )
}

export function ItemSheet({ item, onClose }: { item: GuideItem; onClose: () => void }) {
  const [view, setView] = useState<number | null>(null)
  const photos = item.photo_urls
  useEffect(() => {
    const k = (e: KeyboardEvent) => { if (e.key === 'Escape' && view === null) onClose() }
    window.addEventListener('keydown', k)
    document.body.style.overflow = 'hidden'
    return () => { window.removeEventListener('keydown', k); document.body.style.overflow = '' }
  }, [onClose, view])
  const accent = item.color ?? KIND[item.kind]?.a
  return (
    <motion.div className="overlay" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onMouseDown={(e) => { if (e.target === e.currentTarget) onClose() }}>
      <motion.aside className="sheet" role="dialog" aria-label={item.title} initial={{ x: 80, opacity: 0 }} animate={{ x: 0, opacity: 1 }} exit={{ x: 80, opacity: 0 }} transition={{ type: 'spring', stiffness: 260, damping: 30 }}>
        <div className="cover" style={{ background: item.color ? `linear-gradient(135deg, ${item.color}, #14161F)` : grad(item.kind) }}>
          {photos[0] && <img src={photos[0]} alt="" onClick={() => setView(0)} style={{ cursor: 'zoom-in' }} />}
          {photos.length > 0 && <button className="cover-photos" onClick={() => setView(0)}>📷 {photos.length === 1 ? 'View photo' : `View all ${photos.length} photos`}</button>}
          <button className="icon-btn" onClick={onClose} aria-label="Close" style={{ position: 'absolute', top: 16, right: 16, zIndex: 2, color: 'var(--ink)' }}><Icon name="close" /></button>
          <div>
            {item.region && <small style={{ fontWeight: 800, letterSpacing: '.08em' }}>{item.variant === 'martyr' ? `🪔 ${item.region}` : item.region.toUpperCase()}</small>}
            <h2 style={{ fontSize: 30, fontWeight: 800 }}>{item.title}</h2>
            {item.subtitle && <p style={{ opacity: .9 }}>{item.subtitle}</p>}
          </div>
        </div>
        <div className="body">
          {item.tags.length > 0 && <div className="chips">{item.tags.map((t) => <span key={t} className="chip" style={{ background: `${accent}1f`, color: KIND[item.kind]?.b }}>{t}</span>)}</div>}
          <div className="info">
            {item.location && <div><Icon name="pin" /><span><small>Where</small><b>{item.location}</b></span></div>}
            {item.landmark && <div><Icon name="eye" /><span><small>{item.kind === 'emergency' ? 'Note' : item.kind === 'tourist' ? 'Entry and tickets' : 'Look for'}</small><b>{item.color && <i style={{ display: 'inline-block', width: 12, height: 12, borderRadius: 6, background: item.color, marginRight: 6 }} />}{item.landmark}</b></span></div>}
            {item.starts_at && <div><Icon name="clock" /><span><small>{istDayLabel(item.starts_at)}</small><b>{istTime(item.starts_at)}{item.ends_at ? ` – ${istTime(item.ends_at)}` : ''}</b></span></div>}
            {!item.starts_at && item.timings && <div><Icon name="clock" /><span><small>Timings</small><b>{item.timings}</b></span></div>}
            {(item.speakers?.length ?? 0) > 0 && <div><Icon name="mic" /><span><small>Addressing</small><b>{item.speakers!.map((x) => (x.role ? `${x.name} – ${x.role}` : x.name)).join(', ')}</b></span></div>}
            {(item.distance_km !== null || item.travel_time) && <div><Icon name="route" /><span><small>{item.kind === 'arrival' ? 'To the venue' : 'From the venue'}</small><b>{[item.distance_km !== null && `${item.distance_km} km${item.distance_is_road ? '' : ' (straight line)'}`, item.travel_time].filter(Boolean).join(' · ')}</b></span></div>}
          </div>
          {item.directions_url && <a className="btn primary block" href={item.directions_url} target="_blank" rel="noreferrer"><Icon name="route" /> {item.kind === 'arrival' ? 'Route to venue' : 'Directions'}</a>}
          {item.description && <p style={{ fontSize: 16, lineHeight: 1.6 }}>{item.description}</p>}
          {item.steps.length > 0 && (
            <div>
              <h3 style={{ fontSize: 20, fontWeight: 800, marginBottom: 12 }}>{item.kind === 'arrival' ? 'How to reach the venue' : 'How to get there'}</h3>
              <div className="timeline">
                {item.steps.map((s, i) => (
                  <motion.div key={i} initial={{ opacity: 0, x: -10 }} animate={{ opacity: 1, x: 0 }} transition={{ delay: .15 + i * .08 }}>
                    <span className="n" style={{ background: grad(item.kind) }}>{i + 1}</span><span style={{ paddingTop: 4 }}>{s}</span>
                  </motion.div>
                ))}
              </div>
            </div>
          )}
          {photos.length > 1 && <div>
            <h3 style={{ fontSize: 20, fontWeight: 800, marginBottom: 12 }}>Photos · {photos.length}</h3>
            <div className="sheet-photos">{photos.map((u, i) => <button key={u + i} onClick={() => setView(i)} aria-label={`Open photo ${i + 1} of ${photos.length}`}><img src={u} alt="" loading="lazy" /></button>)}</div>
          </div>}
          {item.contacts.length > 0 && <><h3 style={{ fontSize: 20, fontWeight: 800 }}>{item.kind === 'emergency' ? 'Lead members' : 'Who to contact'}</h3><Leads contacts={item.contacts} kind={item.kind} /></>}
        </div>
      </motion.aside>
      <AnimatePresence>{view !== null && <Lightbox photos={photos} start={view} title={item.title} onClose={() => setView(null)} />}</AnimatePresence>
    </motion.div>
  )
}

function ItemCard({ item, onOpen, i, extra }: { item: GuideItem; onOpen: () => void; i: number; extra?: string }) {
  const lead = item.contacts.find((c) => c.is_lead)
  const accent = item.color ?? KIND[item.kind]?.a
  return (
    <Reveal i={i % 6}>
      <motion.article className="item" onClick={onOpen} whileHover={{ y: -4 }} tabIndex={0} onKeyDown={(e) => { if (e.key === 'Enter') onOpen() }}>
        {item.photo_urls[0] ? <img src={item.photo_urls[0]} alt="" /> : <span className="bar" style={{ background: accent }} />}
        <div className="in">
          {extra && <span className="chip" style={{ background: `${accent}22`, color: KIND[item.kind]?.b, justifySelf: 'start' }}>{extra}</span>}
          <h3>{item.title}</h3>
          {item.subtitle && <span className="muted">{item.subtitle}</span>}
          {item.location && item.kind !== 'arrival' && <span className="line" style={{ color: 'var(--ink)' }}><Icon name="pin" size={16} />{item.location}</span>}
          {item.landmark && <span className="line"><Icon name="eye" size={16} />{item.kind === 'emergency' ? item.landmark : `Look for: ${item.landmark}`}</span>}
          {item.timings && <span className="line"><Icon name="clock" size={16} />{item.timings}</span>}
          {item.kind === 'arrival' && (item.distance_km !== null || item.travel_time) && <span className="line"><Icon name="route" size={16} />{[item.distance_km !== null && `${item.distance_km} km to venue`, item.travel_time].filter(Boolean).join(' · ')}</span>}
          {item.tags.length > 0 && <div className="chips" style={{ marginTop: 4 }}>{item.tags.slice(0, 4).map((t) => <span key={t} className="chip" style={{ background: `${accent}1f`, color: KIND[item.kind]?.b }}>{t}</span>)}</div>}
          {lead && (
            <div className="lead-row" style={{ marginTop: 8 }}>
              <Avatar name={lead.name} size={34} />
              <div style={{ flex: 1 }}><b style={{ fontSize: 15 }}>{lead.name}</b><div className="muted" style={{ fontSize: 13 }}>{lead.role ?? 'Lead'}</div></div>
              {lead.phone && <a className="call" href={telHref(lead.phone)} onClick={(e) => e.stopPropagation()} aria-label={`Call ${lead.name}`}><Icon name="phone" size={17} /></a>}
            </div>
          )}
        </div>
      </motion.article>
    </Reveal>
  )
}

const km = (a: { lat: number; lng: number }, b: { lat: number; lng: number }) => {
  const r = (d: number) => d * Math.PI / 180
  const x = Math.sin(r(b.lat - a.lat) / 2) ** 2 + Math.cos(r(a.lat)) * Math.cos(r(b.lat)) * Math.sin(r(b.lng - a.lng) / 2) ** 2
  return 6371 * 2 * Math.atan2(Math.sqrt(x), Math.sqrt(1 - x))
}

export function GuideSection() {
  useSeo({ title: 'Conference guide', noindex: true })
  const { id, kind = 'stay' } = useParams()
  const { me, loading } = useAuth()
  // With the delegate form on, Accommodation and Transport need sign-in and the form; everything else,
  // and everything when the form is off, is open to all.
  const campus = useFetch<Hub>(`/events/${id}/guide`)
  const needForm = !!campus.data?.forms?.delegate && FORM_KINDS.includes(kind)
  const dele = useFetch<Delegate>(me && needForm ? `/events/${id}/delegate` : null)
  const allowed = !!campus.data && (!needForm || !!dele.data?.registration)
  const { data, error, meta } = useFetch<GuideItem[]>(allowed ? `/events/${id}/guide/${kind}` : null)
  const myPickup = kind === 'arrival' ? (meta.my_pickup as MyPickup | null | undefined) ?? null : null
  const myRoom = kind === 'stay' ? campus.data?.my_room ?? null : null
  const roomLead = myRoom?.item?.contacts.find((c) => c.is_lead)
  const [open, setOpen] = useState<GuideItem | null>(null)
  const [q, setQ] = useState('')
  const [prant, setPrant] = useState<string | null>(null)
  const [tag, setTag] = useState<string | null>(null)
  const [here, setHere] = useState<{ lat: number; lng: number } | null>(null)
  const [locErr, setLocErr] = useState(false)
  const [photo, setPhoto] = useState<{ photos: string[]; i: number; title: string } | null>(null)
  const [article, setArticle] = useState<GuideItem | null>(null)
  const k = KIND[kind] ?? KIND.stay

  const items = useMemo(() => data ?? [], [data])
  const prants = useMemo(() => {
    const m = new Map<string, number>()
    items.forEach((i) => i.region && m.set(i.region, (m.get(i.region) ?? 0) + 1))
    return [...m.entries()].sort((a, b) => (a[0] === me?.prant ? -1 : b[0] === me?.prant ? 1 : a[0].localeCompare(b[0])))
  }, [items, me])

  if (campus.error) return <div className="page wrap"><ErrorBox error={campus.error} /></div>
  if (dele.error) return <div className="page wrap"><ErrorBox error={dele.error} /></div>
  if (!campus.data || loading) return <div className="page wrap"><Skeleton h={180} n={3} /></div>
  if (needForm && !me) return <Navigate to={`/login?next=${encodeURIComponent(`/guide/${id}/${kind}`)}`} replace />
  if (needForm && !dele.data) return <div className="page wrap"><Skeleton h={180} n={3} /></div>
  if (!allowed) return <Navigate to={dele.data?.open ? `/conference/${id}/register?next=${kind}` : `/guide/${id}`} replace />

  let body
  if (error) body = <ErrorBox error={error} />
  else if (!data) body = <Skeleton h={160} />
  else if (kind === 'stay' && !prant) {
    const list = prants.filter(([p]) => p.toLowerCase().includes(q.toLowerCase()))
    body = (
      <>
        <input className="input" placeholder="Search your prant: Delhi, Konkan, Kerala…" value={q} onChange={(e) => setQ(e.target.value)} style={{ maxWidth: 520, marginBottom: 18 }} aria-label="Search prant" />
        <div className="tiles">
          {list.map(([p, n], i) => (
            <motion.button key={p} className="tile" onClick={() => setPrant(p)} initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: Math.min(i, 16) * .025 }}
              style={p === me?.prant ? { background: grad('stay'), color: '#fff' } : undefined}>
              <span className="top"><span className="ic" style={{ background: p === me?.prant ? 'rgba(255,255,255,.22)' : '#EEEBFF', color: p === me?.prant ? '#fff' : KIND.stay.b, fontWeight: 800, fontSize: 20 }}>{p[0]}</span>{p === me?.prant ? <span className="chip" style={{ background: 'rgba(255,255,255,.2)', color: '#fff' }}>Your prant</span> : <Icon name="ne" />}</span>
              <span><b>{p}</b><span style={{ opacity: .75, fontSize: 14 }}>{n} place{n === 1 ? '' : 's'}</span></span>
            </motion.button>
          ))}
        </div>
      </>
    )
  } else if (kind === 'gallery') {
    const albums = items.filter((a) => a.photo_urls.length || a.videos?.length)
    body = albums.length === 0 ? <p className="muted">Photos and videos of the conference appear here.</p> : (
      <div style={{ display: 'grid', gap: 36 }}>
        {albums.map((a) => (
          <section key={a.id}>
            <h2 style={{ fontSize: 24, fontWeight: 800 }}>{a.title}</h2>
            {a.subtitle && <p className="muted">{a.subtitle}</p>}
            {!!a.videos?.length && (
              <div className="gal-videos">
                {a.videos.map((v, i) => (
                  <a key={i} className="gal-video" href={v.url ?? '#'} target="_blank" rel="noreferrer" style={v.thumb_url ? { backgroundImage: `url(${v.thumb_url}), linear-gradient(135deg, #C9783A, #9A3A06)` } : undefined}>
                    {v.kind === 'youtube' && <span className="yt">YouTube</span>}
                    <span className="play">▶</span>
                    {v.title && <b>{v.title}</b>}
                  </a>
                ))}
              </div>
            )}
            <div className="gal-photos">
              {a.photo_urls.map((u, i) => <motion.button key={u} className="gal-photo" onClick={() => setPhoto({ photos: a.photo_urls, i, title: a.title })} initial={{ opacity: 0, scale: .94 }} animate={{ opacity: 1, scale: 1 }} transition={{ delay: Math.min(i, 12) * .03 }}><img src={u} alt="" loading="lazy" /></motion.button>)}
            </div>
          </section>
        ))}
      </div>
    )
  } else if (kind === 'magazine') {
    const day = (i: GuideItem) => i.starts_at ? new Date(i.starts_at).toLocaleDateString('en-IN', { day: 'numeric', month: 'long', year: 'numeric', timeZone: 'Asia/Kolkata' }) : ''
    const [top, ...rest] = items
    body = !top ? <p className="muted">Articles from Chhatra Shakti appear here every day.</p> : (
      <div className="mag">
        <motion.button className="mag-top" onClick={() => setArticle(top)} initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }}>
          {top.photo_urls[0] && <img src={top.photo_urls[0]} alt="" />}
          <span className="mag-body">
            <span className="mag-new">Today's article</span>
            <small>{day(top)}</small>
            <b>{top.title}</b>
            <span className="mag-ex">{top.subtitle || (top.description ?? '').slice(0, 220)}</span>
            <span className="mag-read">Read article →</span>
          </span>
        </motion.button>
        {rest.length > 0 && <h2 className="mag-h">Earlier articles</h2>}
        <div className="mag-list">
          {rest.map((a, n) => (
            <motion.button key={a.id} className="mag-card" onClick={() => setArticle(a)} initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: Math.min(n, 10) * .04 }}>
              {a.photo_urls[0] ? <img src={a.photo_urls[0]} alt="" loading="lazy" /> : <span className="mag-ph">छा</span>}
              <span className="mag-body"><small>{day(a)}</small><b>{a.title}</b><span className="mag-ex">{a.subtitle || (a.description ?? '').slice(0, 120)}</span></span>
            </motion.button>
          ))}
        </div>
      </div>
    )
  } else if (kind === 'session') {
    body = <Programme items={items} onOpen={setOpen} />
  } else if (kind === 'samiti') {
    body = (
      <div className="samiti">
        {items.map((p, n) => {
          const phone = p.contacts[0]?.phone
          return (
            <motion.div key={p.id} className="samiti-card" initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: Math.min(n, 10) * .04 }}>
              {p.photo_urls[0] ? <img src={p.photo_urls[0]} alt="" loading="lazy" /> : <span className="samiti-ph">{p.title.trim()[0]?.toUpperCase() ?? '?'}</span>}
              <span className="samiti-text">
                {p.subtitle && <span className="samiti-role">🎖 {p.subtitle}</span>}
                <b>{p.title}</b>
                {p.description && <small>{p.description}</small>}
              </span>
              {phone && <a className="samiti-call" href={telHref(phone)} aria-label={`Call ${p.title}`}><Icon name="phone" size={18} /></a>}
            </motion.div>
          )
        })}
      </div>
    )
  } else if (kind === 'emergency') {
    const isNum = (i: GuideItem) => i.contacts.length > 0 && i.contacts.every((c) => (c.phone ?? '').replace(/\D/g, '').length < 6)
    const nums = items.filter(isNum)
    const halls = items.filter((i) => !isNum(i))
    const sos = nums[0]?.contacts[0]?.phone
    body = (
      <>
        {sos && <a className="sos" href={telHref(sos)} aria-label={`Call ${nums[0].title} ${sos}`}><i /><i /><i /><b><span>📞<br />{sos}<small>{nums[0].title}</small></span></b></a>}
        <p className="muted" style={{ textAlign: 'center' }}>Tap to call. Then tell the nearest volunteer.</p>
        <div className="chips" style={{ justifyContent: 'center', margin: '18px 0 34px' }}>
          {nums.map((n) => <a key={n.id} className="btn" href={telHref(n.contacts[0].phone!)} style={{ color: 'var(--bad)' }}><Icon name="phone" size={16} /> <b>{n.contacts[0].phone}</b> {n.title}</a>)}
        </div>
        <h2 style={{ fontSize: 26, fontWeight: 800 }}>Emergency leads by hall</h2>
        <p className="muted" style={{ margin: '4px 0 18px' }}>Go to the nearest one or call them – they know where the doctor and ambulance are.</p>
        <div className="items">
          {halls.map((h, i) => (
            <Reveal key={h.id} i={i % 6}>
              <div className="item" style={{ cursor: 'default' }}>
                <div style={{ background: grad('emergency'), color: '#fff', padding: 18, cursor: 'pointer' }} onClick={() => setOpen(h)}>
                  <h3 style={{ fontSize: 21 }}>{h.location ?? h.title}</h3><span style={{ opacity: .85 }}>{h.title}</span>
                </div>
                <div className="in">{h.landmark && <span className="line" style={{ color: 'var(--ink)' }}><Icon name="eye" size={16} />{h.landmark}</span>}<Leads contacts={h.contacts} kind="emergency" /></div>
              </div>
            </Reveal>
          ))}
        </div>
      </>
    )
  } else if (kind === 'tourist') {
    body = <TouristPlaces items={items} onOpen={setOpen} />
  } else if (kind === 'exhibit') {
    body = <Exhibition items={items} onOpen={setOpen} />
  } else {
    let list = kind === 'stay' ? items.filter((i) => i.region === prant) : items
    const tags = [...new Set(items.flatMap((i) => i.tags))]
    if (tag) list = list.filter((i) => i.tags.includes(tag))
    if (kind === 'arrival' && here) list = [...list].sort((a, b) => (a.lat ? km(here, { lat: a.lat, lng: a.lng! }) : 1e9) - (b.lat ? km(here, { lat: b.lat, lng: b.lng! }) : 1e9))
    body = (
      <>
        {kind === 'stay' && <button className="btn sm" onClick={() => setPrant(null)} style={{ marginBottom: 16 }}><Icon name="back" size={16} /> All prants</button>}
        {kind === 'food' && Array.isArray(meta.menu) && (meta.menu as MenuMeal[]).length > 0 && <FoodMenu meals={meta.menu as MenuMeal[]} />}
        {kind === 'food' && Array.isArray(meta.menu) && (meta.menu as MenuMeal[]).length > 0 && list.length > 0 && <h2 className="food-where">Where to eat</h2>}
        {kind === 'arrival' && (
          <motion.button className="card" whileHover={{ y: -3 }} style={{ border: 0, width: '100%', display: 'flex', gap: 14, alignItems: 'center', background: 'var(--ink)', color: '#fff', cursor: 'pointer', marginBottom: 18, textAlign: 'left' }}
            onClick={() => navigator.geolocation?.getCurrentPosition((p) => { setHere({ lat: p.coords.latitude, lng: p.coords.longitude }); setLocErr(false) }, () => setLocErr(true))}>
            <span className="ic" style={{ width: 48, height: 48, borderRadius: 24, display: 'grid', placeItems: 'center', background: grad('arrival') }}><Icon name="locate" /></span>
            <span style={{ flex: 1 }}><small style={{ opacity: .7 }}>{here ? 'Nearest help desk' : 'Just arrived?'}</small><b style={{ display: 'block', fontSize: 17 }}>{here && list[0]?.lat ? `${list[0].title} · ${km(here, { lat: list[0].lat, lng: list[0].lng! }).toFixed(1)} km away` : 'Find the desk nearest to me'}</b></span>
            <Icon name="arrow" />
          </motion.button>
        )}
        {locErr && <div className="hint" style={{ marginBottom: 14 }}>Could not get your location. Allow location in the browser, or pick your station below.</div>}
        {tags.length > 1 && kind !== 'stay' && (
          <div className="chips" style={{ marginBottom: 18 }}>
            <button className={`chip-btn ${!tag ? 'on' : ''}`} onClick={() => setTag(null)}>All</button>
            {tags.map((t) => <button key={t} className={`chip-btn ${tag === t ? 'on' : ''}`} onClick={() => setTag(t)}>{t}</button>)}
          </div>
        )}
        {list.length === 0 ? <p className="muted">Nothing here yet.</p> : (
          <div className="items">
            {list.map((it, i) => <ItemCard key={it.id} item={it} i={i} onOpen={() => setOpen(it)} extra={kind === 'arrival' && here && i === 0 ? 'Nearest to you' : kind === 'session' ? it.timings ?? undefined : undefined} />)}
          </div>
        )}
      </>
    )
  }

  return (
    <div className="page" style={{ paddingTop: 0 }}>
      <div className="banner" style={{ background: grad(kind), borderRadius: '0 0 36px 36px', padding: '120px 0 44px', marginBottom: 30 }}>
        <Orbs />
        <div className="wrap" style={{ position: 'relative', zIndex: 2, display: 'flex', alignItems: 'flex-end', justifyContent: 'space-between', gap: 20 }}>
          <div>
            <Link to={`/guide/${id}`} className="btn glass sm" style={{ marginBottom: 18 }}><Icon name="back" size={16} /> Guide</Link>
            <div className="hi" style={{ fontSize: 22, opacity: .85, fontWeight: 600 }}>{k.hindi}</div>
            <h1>{kind === 'stay' && prant ? prant : k.title}</h1>
            {data && <p style={{ opacity: .85 }}>{kind === 'gallery' ? `${items.length} album${items.length === 1 ? '' : 's'}` : kind === 'samiti' ? `Main team · ${items.length}` : kind === 'magazine' ? `${items.length} article${items.length === 1 ? '' : 's'} · a new one every day` : kind === 'session' ? `${new Set(items.filter((i) => i.starts_at).map((i) => istDay(i.starts_at!))).size || 1} day${new Set(items.filter((i) => i.starts_at).map((i) => istDay(i.starts_at!))).size === 1 ? '' : 's'} · ${items.length} session${items.length === 1 ? '' : 's'}` : kind === 'exhibit' ? 'Our history · those who gave their lives · our work' : kind === 'stay' && !prant ? `${prants.length} prants · ${new Set(items.map((i) => i.id)).size} places` : `${kind === 'stay' ? items.filter((i) => i.region === prant).length : items.length} places`}</p>}
          </div>
          <motion.span initial={{ scale: .6, rotate: -15, opacity: 0 }} animate={{ scale: 1, rotate: 0, opacity: 1 }} transition={{ type: 'spring', stiffness: 200, damping: 14 }}
            style={{ width: 88, height: 88, borderRadius: 28, background: 'rgba(255,255,255,.2)', display: 'grid', placeItems: 'center' }}><Icon name={k.icon} size={44} /></motion.span>
        </div>
      </div>
      <div className="wrap">
        {kind === 'facility' && campus.data?.campus_map && (
          <div style={{ marginBottom: 22 }}><CampusMapCard eventId={id} map={campus.data.campus_map} /></div>
        )}
        {myPickup && <PickupCard p={myPickup} />}
        {myRoom && (
          <div className="card my-room" style={{ marginBottom: 22, cursor: myRoom.item ? 'pointer' : undefined }} onClick={() => myRoom.item && setOpen(myRoom.item)}>
            <span className="tile ic" style={{ width: 52, height: 52, borderRadius: 16, display: 'grid', placeItems: 'center', color: '#fff', background: grad('stay'), flex: 'none' }}><Icon name="bed" size={24} /></span>
            <div style={{ flex: 1, minWidth: 0 }}>
              <small style={{ color: KIND.stay.b, fontWeight: 800, letterSpacing: '.06em' }}>YOUR STAY{myRoom.checked_in ? ' · CHECKED IN' : ''}</small>
              <div style={{ fontWeight: 800, fontSize: 19 }}>{myRoom.stay} · {myRoom.room}</div>
              <div className="muted">{[myRoom.address, roomLead && `Pramukh: ${roomLead.name}`].filter(Boolean).join(' · ')}</div>
            </div>
            {roomLead?.phone && <a className="call" href={telHref(roomLead.phone)} onClick={(ev) => ev.stopPropagation()} aria-label={`Call ${roomLead.name}`}><Icon name="phone" size={18} /></a>}
          </div>
        )}
        {body}
      </div>
      <AnimatePresence>{open && <ItemSheet item={open} onClose={() => setOpen(null)} />}</AnimatePresence>
      <AnimatePresence>{article && (
        <motion.div className="mag-read-wrap" onClick={() => setArticle(null)} initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }}>
          <motion.article className="mag-article" onClick={(e) => e.stopPropagation()} initial={{ y: 40 }} animate={{ y: 0 }} exit={{ y: 40 }}>
            <button className="mag-x" onClick={() => setArticle(null)} aria-label="Close"><Icon name="close" /></button>
            <div className="mag-brand">छात्रशक्ति · Chhatra Shakti</div>
            {article.starts_at && <small className="muted">{new Date(article.starts_at).toLocaleDateString('en-IN', { weekday: 'long', day: 'numeric', month: 'long', year: 'numeric', timeZone: 'Asia/Kolkata' })}</small>}
            <h2>{article.title}</h2>
            {article.subtitle && <p className="mag-sub">{article.subtitle}</p>}
            {article.photo_urls[0] && <img className="mag-cover" src={article.photo_urls[0]} alt="" onClick={() => setPhoto({ photos: article.photo_urls, i: 0, title: article.title })} />}
            <div className="mag-text">{article.description}</div>
            {article.photo_urls.length > 1 && <div className="gal-photos">{article.photo_urls.slice(1).map((u, i) => <button key={u} className="gal-photo" onClick={() => setPhoto({ photos: article.photo_urls, i: i + 1, title: article.title })}><img src={u} alt="" loading="lazy" /></button>)}</div>}
          </motion.article>
        </motion.div>
      )}</AnimatePresence>
      <AnimatePresence>{photo && <Lightbox photos={photo.photos} start={photo.i} title={photo.title} onClose={() => setPhoto(null)} />}</AnimatePresence>
    </div>
  )
}

// The programme is always in India time, wherever the reader is.
const IST = 'Asia/Kolkata'
const istDay = (iso: string) => new Intl.DateTimeFormat('en-CA', { timeZone: IST, year: 'numeric', month: '2-digit', day: '2-digit' }).format(new Date(iso))
const istTime = (iso: string) => new Intl.DateTimeFormat('en-IN', { timeZone: IST, hour: 'numeric', minute: '2-digit' }).format(new Date(iso))
/** "Your pickup": the vehicle coming for this delegate, where to wait and whom to call. */
function PickupCard({ p }: { p: MyPickup }) {
  const v = p.vehicle
  const call = v?.incharge_phone ? { name: v.incharge_name ?? 'In charge', phone: v.incharge_phone } : p.volunteer?.phone ? { name: p.volunteer.name, phone: p.volunteer.phone } : null
  const when = (iso: string) => `${istDayLabel(iso)}, ${istTime(iso)}`
  return (
    <div className="card my-room" style={{ marginBottom: 16 }}>
      <span className="tile ic" style={{ width: 52, height: 52, borderRadius: 16, display: 'grid', placeItems: 'center', color: '#fff', background: grad('arrival'), flex: 'none' }}><Icon name="bus" size={24} /></span>
      <div style={{ flex: 1, minWidth: 0 }}>
        <small style={{ color: KIND.arrival?.b, fontWeight: 800, letterSpacing: '.06em' }}>YOUR PICKUP{p.status === 'picked_up' ? ' · PICKED UP' : ''}</small>
        {v ? <>
          <div style={{ fontWeight: 800, fontSize: 19 }}>{v.name}{v.number && <span className="mono" style={{ fontSize: 15, marginLeft: 8, padding: '2px 8px', borderRadius: 6, background: 'var(--soft, rgba(0,0,0,.06))' }}>{v.number}</span>}</div>
          <div className="muted">{[v.pickup_point && `Wait at ${v.pickup_point}`, v.departs_at && `leaves ${when(v.departs_at)}`].filter(Boolean).join(' · ')}</div>
          {v.incharge_name && <div className="muted">In charge: <b style={{ color: 'var(--ink)' }}>{v.incharge_name}</b>{v.incharge_phone ? ` · ${v.incharge_phone}` : ''}</div>}
          {v.map_url && <a href={v.map_url} target="_blank" rel="noreferrer" onClick={(ev) => ev.stopPropagation()} style={{ fontSize: 14, fontWeight: 700 }}>Open pickup point on map</a>}
        </> : <>
          <div style={{ fontWeight: 800, fontSize: 19 }}>A vehicle will pick you up</div>
          <div className="muted">{[p.arrival_point && `From ${p.arrival_point}`, p.arriving_at && when(p.arriving_at)].filter(Boolean).join(' · ')}. The vehicle and where to wait will show here once it is given.</div>
        </>}
        {p.volunteer && <div className="muted">Volunteer: <b style={{ color: 'var(--ink)' }}>{p.volunteer.name}</b>{p.volunteer.phone ? ` · ${p.volunteer.phone}` : ''}</div>}
        {p.note && <div className="muted">{p.note}</div>}
      </div>
      {call && <a className="call" href={telHref(call.phone)} onClick={(ev) => ev.stopPropagation()} aria-label={`Call ${call.name}`}><Icon name="phone" size={18} /></a>}
    </div>
  )
}

type MenuMeal = { id: number; name: string; starts_at: string; ends_at: string; place: string | null; menu: string[] }

/** The Food menu, day by day, made to look like a printed menu card. */
function FoodMenu({ meals }: { meals: MenuMeal[] }) {
  const days = [...new Set(meals.map((m) => istDay(m.starts_at)))].sort()
  const today = istDay(new Date().toISOString())
  const [day, setDay] = useState(days.includes(today) ? today : days[0])
  const fmt = (d: string, o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat('en-IN', { timeZone: IST, ...o }).format(new Date(d + 'T12:00:00+05:30'))
  const list = meals.filter((m) => istDay(m.starts_at) === day)
  return (
    <section className="food-menu">
      {days.length > 1 && (
        <div className="food-days" role="tablist">
          {days.map((d, i) => (
            <button key={d} role="tab" aria-selected={d === day} className={d === day ? 'on' : ''} onClick={() => setDay(d)}>
              <small>Day {i + 1}</small>
              <b>{fmt(d, { weekday: 'short', day: 'numeric', month: 'short' })}</b>
            </button>
          ))}
        </div>
      )}
      <div className="menu-card">
        <div className="menu-inner">
          <div className="menu-kicker">MENU</div>
          <div className="menu-day">Day {days.indexOf(day) + 1}</div>
          <div className="menu-date">{fmt(day, { weekday: 'long', day: 'numeric', month: 'long' })}</div>
          <div className="menu-orn"><i /><i className="big" /><i /></div>
          {list.map((m, n) => (
            <div key={m.id}>
              <div className="menu-meal">
                <h3>{m.name}</h3>
                <div className="menu-when">{istTime(m.starts_at)} – {istTime(m.ends_at)}{m.place ? `  ·  ${m.place}` : ''}</div>
                {m.menu.length === 0 ? <p className="menu-soon">Menu will be shared soon</p>
                  : <ul>{m.menu.map((d) => <li key={d}>{d}</li>)}</ul>}
              </div>
              {n < list.length - 1 && <div className="menu-orn small"><i /></div>}
            </div>
          ))}
        </div>
      </div>
    </section>
  )
}

const istDayLabel = (iso: string) => new Intl.DateTimeFormat('en-IN', { timeZone: IST, weekday: 'long', day: 'numeric', month: 'long' }).format(new Date(iso))

/** Sessions day by day: Day 1, Day 2… tabs, then each time slot with the programme, the hall and who is addressing. */
const span = (ms: number) => { const m = Math.round(ms / 60000), h = Math.floor(m / 60), r = m % 60; return h === 0 ? `${r}m` : r === 0 ? `${h}h` : `${h}h ${r}m` }
// "9:00 am" → ["9:00", "AM"]
const timeParts = (iso: string) => { const [t, ap] = istTime(iso).split(/\s+/); return [t, (ap ?? '').toUpperCase()] }

/** The programme like the app: day tabs, a day summary, and each session as a ticket. */
function Programme({ items, onOpen }: { items: GuideItem[]; onOpen: (i: GuideItem) => void }) {
  const timed = items.filter((i) => i.starts_at).sort((a, b) => a.starts_at!.localeCompare(b.starts_at!))
  const untimed = items.filter((i) => !i.starts_at)
  const days = [...new Set(timed.map((i) => istDay(i.starts_at!)))]
  const today = istDay(new Date().toISOString())
  const [day, setDay] = useState(() => (days.includes(today) ? today : days[0] ?? ''))
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => { const t = setInterval(() => setNow(Date.now()), 60_000); return () => clearInterval(t) }, [])
  const list = timed.filter((i) => istDay(i.starts_at!) === day)
  if (timed.length === 0 && untimed.length === 0) return <p className="muted">The programme will appear here.</p>
  const endOf = (s: GuideItem) => s.ends_at ? Date.parse(s.ends_at) : Date.parse(s.starts_at!) + 60 * 60 * 1000
  const upNext = day === today ? list.find((s) => Date.parse(s.starts_at!) > now) : undefined
  const lastEnd = list.length ? list.reduce((m, s) => Math.max(m, s.ends_at ? Date.parse(s.ends_at) : Date.parse(s.starts_at!)), 0) : 0
  const fmt = (d: string, o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat('en-IN', { timeZone: 'UTC', ...o }).format(new Date(`${d}T00:00:00Z`))
  return (
    <div className="prog">
      {days.length > 0 && (
        <div className="prog-days" role="tablist" aria-label="Days">
          {days.map((d, n) => (
            <button key={d} role="tab" aria-selected={d === day} className={`${d === day ? 'on' : ''} ${d === today ? 'today' : ''}`} onClick={() => setDay(d)}>
              <small>{d === today ? 'Today' : `Day ${n + 1}`}</small>
              <b>{fmt(d, { day: 'numeric', month: 'short' })}</b>
              <span>{fmt(d, { weekday: 'long' })}</span>
            </button>
          ))}
        </div>
      )}
      {list.length > 0 && (
        <p className="prog-summary"><Icon name="mic" size={15} /> {list.length} session{list.length === 1 ? '' : 's'} · {istTime(list[0].starts_at!).toUpperCase()} – {istTime(new Date(lastEnd).toISOString()).toUpperCase()}</p>
      )}
      <div className="prog-list">
        {list.map((s, i) => {
          const start = Date.parse(s.starts_at!)
          const end = endOf(s)
          const live = now >= start && now < end
          const done = now >= end
          const next = s === upNext
          const [t, ap] = timeParts(s.starts_at!)
          const speakers = (s.speakers ?? []).filter((x) => x.name?.trim())
          return (
            <motion.button key={s.id} className={`ticket ${live ? 'live' : ''} ${next ? 'next' : ''} ${done ? 'done' : ''}`} onClick={() => onOpen(s)}
              initial={{ opacity: 0, y: 12 }} animate={{ opacity: done ? .55 : 1, y: 0 }} transition={{ delay: Math.min(i, 10) * .04 }}
              style={{ ['--acc' as string]: s.color ?? KIND.session.b }}>
              <span className="ticket-row">
                <span className="ticket-time">
                  <b>{t}</b><small>{ap}</small><i aria-hidden />
                  <span>{s.ends_at ? istTime(s.ends_at).toUpperCase() : '—'}</span>
                </span>
                <span className="ticket-body">
                  <span className="ticket-tags">
                    {live ? <span className="tbadge live">● LIVE NOW</span> : next ? <span className="tbadge">UP NEXT</span> : done ? <span className="tbadge over">✓ OVER</span> : null}
                    {s.ends_at && <span className="muted">{span(end - start)}</span>}
                  </span>
                  <b className="ticket-title">{s.title}</b>
                  {s.subtitle && <span className="muted">{s.subtitle}</span>}
                  {speakers.map((x) => (
                    <span key={x.name} className="ticket-speaker">
                      <i><Icon name="mic" size={15} /></i>
                      <span><b>{x.name}</b>{x.role && <small className="muted">{x.role}</small>}</span>
                    </span>
                  ))}
                  {s.location && <span className="ticket-where"><Icon name="pin" size={14} /> {s.location}</span>}
                </span>
              </span>
              {live && <span className="ticket-progress"><i style={{ width: `${Math.min(100, ((now - start) / (end - start)) * 100)}%` }} /></span>}
            </motion.button>
          )
        })}
      </div>
      {untimed.length > 0 && (
        <>
          <h3 style={{ fontSize: 20, fontWeight: 800, margin: '28px 0 12px' }}>More sessions</h3>
          <div className="items">{untimed.map((it, i) => <ItemCard key={it.id} item={it} i={i} onOpen={() => onOpen(it)} extra={it.timings ?? undefined} />)}</div>
        </>
      )}
    </div>
  )
}
