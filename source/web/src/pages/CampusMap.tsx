import { AnimatePresence } from 'framer-motion'
import { Fragment, useEffect, useMemo, useRef, useState, type PointerEvent as RPointerEvent, type WheelEvent } from 'react'
import { Link, Navigate, useParams, useSearchParams } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import { ErrorBox, Icon, KIND, Skeleton } from '../components/ui'
import { useSeo } from '../seo'
import type { Delegate, GuideItem, Hub } from '../types'
import { useFetch } from '../useFetch'
import { ItemSheet } from './Guide'

const MIN = 1
const MAX = 5

/** The whole conference place in one picture: pinch or scroll to zoom, drag to move, tap a pin. */
export default function CampusMapPage() {
  useSeo({ title: 'Campus map', noindex: true })
  const { id } = useParams()
  const { me, loading } = useAuth()
  const dele = useFetch<Delegate>(me ? `/events/${id}/delegate` : null)
  const { data: hub, error } = useFetch<Hub>(`/events/${id}/guide`)
  const [only, setOnly] = useState<string | null>(null)
  const [q, setQ] = useState('')
  const [hot, setHot] = useState<number | null>(null)
  const [open, setOpen] = useState<GuideItem | null>(null)
  const [openErr, setOpenErr] = useState<unknown>(null)
  const [view, setView] = useState({ z: 1, x: 0, y: 0 })
  const box = useRef<HTMLDivElement>(null)
  const pointers = useRef(new Map<number, { x: number; y: number }>())
  const gesture = useRef<{ dist: number; z: number; moved: boolean } | null>(null)

  const map = hub?.campus_map ?? null
  const narrow = typeof window !== 'undefined' && window.innerWidth < 760
  const sections = useMemo(() => {
    const m = new Map<string, { kind: string; title: string; n: number }>()
    map?.pins.forEach((p) => { const s = m.get(p.kind); m.set(p.kind, { kind: p.kind, title: p.section, n: (s?.n ?? 0) + 1 }) })
    return [...m.values()]
  }, [map])
  // Places on the campus first; stations and airports (outside it) last.
  const pins = [...(map?.pins ?? [])].sort((a, b) => Number(a.kind === 'arrival') - Number(b.kind === 'arrival')).filter((p) => (!only || p.kind === only) && (!q || `${p.title} ${p.location ?? ''}`.toLowerCase().includes(q.toLowerCase())))

  // Keep the picture inside the frame at every zoom.
  const clamp = (v: { z: number; x: number; y: number }) => {
    const el = box.current
    const z = Math.min(MAX, Math.max(MIN, v.z))
    if (!el) return { z, x: v.x, y: v.y }
    const w = el.clientWidth, h = el.clientHeight
    return { z, x: Math.min(0, Math.max(w - w * z, v.x)), y: Math.min(0, Math.max(h - h * z, v.y)) }
  }
  const zoomAt = (factor: number, cx: number, cy: number) => setView((v) => {
    const z = Math.min(MAX, Math.max(MIN, v.z * factor))
    const k = z / v.z
    return clamp({ z, x: cx - (cx - v.x) * k, y: cy - (cy - v.y) * k })
  })
  const zoomCentre = (factor: number) => { const el = box.current; if (el) zoomAt(factor, el.clientWidth / 2, el.clientHeight / 2) }

  // Centre on a pin (from the list or search).
  const focus = (x: number, y: number) => {
    const el = box.current
    if (!el) return
    const z = Math.max(view.z, 2.5)
    setView(clamp({ z, x: el.clientWidth / 2 - (x / 100) * el.clientWidth * z, y: el.clientHeight / 2 - (y / 100) * el.clientHeight * z }))
  }

  function onWheel(e: WheelEvent<HTMLDivElement>) {
    const r = e.currentTarget.getBoundingClientRect()
    zoomAt(e.deltaY < 0 ? 1.15 : 1 / 1.15, e.clientX - r.left, e.clientY - r.top)
  }
  function onDown(e: RPointerEvent<HTMLDivElement>) {
    pointers.current.set(e.pointerId, { x: e.clientX, y: e.clientY })
    if (pointers.current.size === 2) {
      const [a, b] = [...pointers.current.values()]
      gesture.current = { dist: Math.hypot(a.x - b.x, a.y - b.y), z: view.z, moved: true }
    } else gesture.current = { dist: 0, z: view.z, moved: false }
  }
  function onMove(e: RPointerEvent<HTMLDivElement>) {
    const prev = pointers.current.get(e.pointerId)
    if (!prev) return
    pointers.current.set(e.pointerId, { x: e.clientX, y: e.clientY })
    const r = e.currentTarget.getBoundingClientRect()
    if (pointers.current.size === 2 && gesture.current) {
      const [a, b] = [...pointers.current.values()]
      const dist = Math.hypot(a.x - b.x, a.y - b.y)
      const target = gesture.current.z * (dist / Math.max(1, gesture.current.dist))
      zoomAt(target / view.z, (a.x + b.x) / 2 - r.left, (a.y + b.y) / 2 - r.top)
      return
    }
    const dx = e.clientX - prev.x, dy = e.clientY - prev.y
    if (Math.abs(dx) + Math.abs(dy) > 2 && gesture.current) gesture.current.moved = true
    if (!e.currentTarget.hasPointerCapture(e.pointerId) && gesture.current?.moved) e.currentTarget.setPointerCapture(e.pointerId)
    setView((v) => clamp({ ...v, x: v.x + dx, y: v.y + dy }))
  }
  function onUp(e: RPointerEvent<HTMLDivElement>) { pointers.current.delete(e.pointerId) }

  async function openPin(pinId: number, kind: string) {
    if (gesture.current?.moved) return // it was a drag, not a tap
    setHot(pinId); setOpenErr(null)
    try {
      const r = await api.get<GuideItem[]>(`/events/${id}/guide/${kind}`)
      const item = r.data.find((i) => i.id === pinId)
      if (item) setOpen(item)
    } catch (x) { setOpenErr(x) }
  }

  // Opened from a place on the guide page: zoom to that pin.
  const [params] = useSearchParams()
  const want = Number(params.get('place')) || null
  const [jumped, setJumped] = useState(false)
  useEffect(() => {
    if (jumped || !want || !map || !box.current) return
    const p = map.pins.find((x) => x.id === want)
    if (!p) return
    setJumped(true); setHot(p.id)
    // wait a frame so the frame has its size
    requestAnimationFrame(() => focus(p.x, p.y))
  })

  useEffect(() => {
    const onResize = () => setView((v) => clamp(v))
    window.addEventListener('resize', onResize)
    return () => window.removeEventListener('resize', onResize)
  })

  if (!loading && !me) return <Navigate to={`/login?next=/guide/${id}/map`} replace />
  if (error || dele.error) return <div className="page wrap"><ErrorBox error={error ?? dele.error} /></div>
  if (!hub || !dele.data) return <div className="page wrap"><Skeleton h={320} /></div>
  if (!map) return <Navigate to={`/guide/${id}/facility`} replace />

  const ratio = map.width && map.height ? `${map.width} / ${map.height}` : '16 / 10'

  return (
    <div className="page wrap campus-page">
      <div style={{ display: 'grid', gap: 12, justifyItems: 'start' }}>
        <Link to={`/guide/${id}/facility`} className="btn sm" aria-label="Back to Campus"><Icon name="back" size={16} /> Campus</Link>
        <div>
          <h1 style={{ fontSize: 'clamp(26px, 4vw, 38px)', fontWeight: 800, margin: 0 }}>Campus map <span className="hi" style={{ fontSize: '.6em', color: 'var(--muted)' }}>परिसर मानचित्र</span></h1>
          <p className="muted" style={{ margin: '2px 0 0' }}>{hub.event.venue} · pinch or scroll to zoom, drag to move, tap a pin to see the place.</p>
        </div>
      </div>

      <div className="chips campus-chips" style={{ margin: '16px 0 12px' }}>
        <button className={`chip-btn ${!only ? 'on' : ''}`} onClick={() => setOnly(null)}>All · {map.pins.length}</button>
        {sections.map((s) => (
          <button key={s.kind} className={`chip-btn ${only === s.kind ? 'on' : ''}`} onClick={() => setOnly(only === s.kind ? null : s.kind)}>
            <span className="campus-dot" style={{ background: KIND[s.kind]?.b ?? 'var(--saffron)' }} />{s.title} · {s.n}
          </button>
        ))}
      </div>
      <ErrorBox error={openErr} />

      <div className="campus-layout">
        <div className="campus-frame" ref={box} style={{ aspectRatio: ratio, maxWidth: map.width && map.height ? `calc(72vh * ${(map.width / map.height).toFixed(4)})` : undefined }} onWheel={onWheel} onPointerDown={onDown} onPointerMove={onMove} onPointerUp={onUp} onPointerCancel={onUp}>
          <div className="campus-layer" style={{ transform: `translate(${view.x}px, ${view.y}px) scale(${view.z})` }}>
            <img src={map.url} alt={`Map of ${hub.event.venue}`} draggable={false} />
            {pins.map((p) => (
              <button key={p.id} className={`campus-pin ${hot === p.id ? 'hot' : ''}`} title={p.title}
                style={{ left: `${p.x}%`, top: `${p.y}%`, transform: `translate(-50%, -100%) scale(${1 / view.z})`, ['--pin' as string]: p.color ?? KIND[p.kind]?.b ?? 'var(--saffron)' }}
                onPointerDown={(e) => e.stopPropagation()} onClick={() => { gesture.current = null; openPin(p.id, p.kind) }}>
                <i><Icon name={KIND[p.kind]?.icon ?? 'pin'} size={14} stroke={2.4} /></i>
                {(view.z >= 1.6 || hot === p.id || pins.length <= (narrow ? 4 : 12)) && <span>{p.title}</span>}
              </button>
            ))}
          </div>
          <div className="campus-zoom">
            <button onClick={() => zoomCentre(1.4)} aria-label="Zoom in">+</button>
            <button onClick={() => zoomCentre(1 / 1.4)} aria-label="Zoom out">−</button>
            <button onClick={() => setView({ z: 1, x: 0, y: 0 })} aria-label="Show the whole map"><Icon name="locate" size={16} /></button>
          </div>
        </div>

        <aside className="campus-side">
          <input className="input" placeholder="Find a place: hall, food, office…" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Find a place" />
          <div className="campus-places">
            {pins.length === 0 && <p className="muted">No place matches.</p>}
            {pins.map((p, i) => (<Fragment key={p.id}>
              {p.kind === 'arrival' && pins[i - 1]?.kind !== 'arrival' && <small className="muted campus-outside">Outside the campus</small>}
              <button className={hot === p.id ? 'on' : ''} onClick={() => { setHot(p.id); focus(p.x, p.y) }}>
                <span className="campus-ic" style={{ background: p.color ?? KIND[p.kind]?.b ?? 'var(--saffron)' }}><Icon name={KIND[p.kind]?.icon ?? 'pin'} size={15} /></span>
                <span style={{ flex: 1, minWidth: 0 }}><b>{p.title}</b><small className="muted">{[p.section, p.location].filter(Boolean).join(' · ')}</small></span>
                <span className="campus-more" onClick={(e) => { e.stopPropagation(); gesture.current = null; openPin(p.id, p.kind) }} role="button" aria-label={`Details of ${p.title}`}><Icon name="arrow" size={16} /></span>
              </button>
            </Fragment>))}
          </div>
        </aside>
      </div>

      <AnimatePresence>{open && <ItemSheet item={open} onClose={() => setOpen(null)} />}</AnimatePresence>
    </div>
  )
}
