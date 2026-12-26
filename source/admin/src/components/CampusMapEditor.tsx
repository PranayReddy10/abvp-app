import { Fragment, useMemo, useRef, useState, type MouseEvent } from 'react'
import { api } from '../api'
import { ErrorBox } from './ui'

export interface CampusMap {
  url: string; width: number | null; height: number | null
  pins: { id: number; kind: string; title: string; location: string | null; color: string | null; section: string; x: number; y: number }[]
}
interface Place { id: number; kind: string; title: string; location: string | null; color: string | null }
interface Kind { kind: string; title: string }

const EMOJI: Record<string, string> = { stay: '🛏️', arrival: '🚌', food: '🍛', office: '🏢', session: '🎤', exhibit: '🖼️', facility: '🅿️', tourist: '🛕', emergency: '🚑', gallery: '📷' }
export const PIN_COLOR: Record<string, string> = { stay: '#7C4DDB', arrival: '#2E55C9', food: '#1C9C6B', office: '#5D6178', session: '#E3620C', exhibit: '#C2410C', facility: '#0E8AA8', tourist: '#A16207', emergency: '#C62828' }
// Places off the campus or with no single spot are not offered for the map.
const OFF_MAP = new Set(['gallery', 'tourist', 'samiti', 'magazine'])
// Stations and airports are outside the campus: listed last, under their own heading.
const OUTSIDE = new Set(['arrival'])
// Quick names for spots on a campus that usually are not in any guide section yet.
const QUICK = ['Main gate', 'VIP entry', 'Registration desk', 'Washrooms', 'Drinking water', 'Medical room', 'Help desk', 'Parking', 'Stage', 'Cloak room', 'Mobile charging', 'Lost and found']
// Kinds an admin can add straight from the map (each is also a guide section).
const ADDABLE = ['facility', 'office', 'food', 'session', 'stay', 'emergency', 'exhibit']

/**
 * Campus map: one picture of the whole conference place (a layout drawing, the organisers' plan
 * or a satellite screenshot), with halls, stays, food, offices and help points pinned on it.
 * Delegates open it from the guide and tap a pin to see the place.
 */
export default function CampusMapEditor({ eventId, map, places, kinds, onChanged }: {
  eventId: number; map: CampusMap | null; places: Place[]; kinds: Kind[]; onChanged: (msg: string) => void
}) {
  const [sel, setSel] = useState<number | null>(null)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [q, setQ] = useState('')
  const [local, setLocal] = useState<Record<number, { x: number; y: number } | null>>({})
  const [adding, setAdding] = useState(false)
  const [nw, setNw] = useState({ title: '', kind: 'facility', location: '' })
  const [fresh, setFresh] = useState<Place[]>([]) // just added, until the page reloads with them
  const file = useRef<HTMLInputElement>(null)

  const pins = useMemo(() => {
    const m = new Map<number, { x: number; y: number }>()
    map?.pins.forEach((p) => m.set(p.id, { x: p.x, y: p.y }))
    for (const [id, v] of Object.entries(local)) { if (v) m.set(Number(id), v); else m.delete(Number(id)) }
    return m
  }, [map, local])
  const all = [...places, ...fresh.filter((f) => !places.some((p) => p.id === f.id))]
  const offered = all.filter((p) => !OFF_MAP.has(p.kind))
    .sort((a, b) => Number(OUTSIDE.has(a.kind)) - Number(OUTSIDE.has(b.kind)))
  const list = offered.filter((p) => !q || `${p.title} ${p.location ?? ''}`.toLowerCase().includes(q.toLowerCase()))
  const kindTitle = (k: string) => kinds.find((x) => x.kind === k)?.title ?? k
  const selected = offered.find((p) => p.id === sel) ?? null

  async function upload(f: File | undefined) {
    if (!f) return
    setBusy(true); setErr(null)
    try {
      const form = new FormData()
      form.append('map', f)
      await api.post(`/admin/events/${eventId}/guide/campus-map`, form)
      onChanged(map ? 'Campus map replaced. The pins stay where they were.' : 'Campus map added. Now choose a place on the right and click where it is on the map.')
    } catch (x) { setErr(x) } finally { setBusy(false); if (file.current) file.current.value = '' }
  }

  async function removeMap() {
    if (!window.confirm('Remove the campus map? All pins are taken off too.')) return
    setBusy(true); setErr(null)
    try { await api.del(`/admin/events/${eventId}/guide/campus-map`); setLocal({}); setSel(null); onChanged('Campus map removed.') }
    catch (x) { setErr(x) } finally { setBusy(false) }
  }

  async function place(id: number, at: { x: number; y: number } | null) {
    const before = local[id]
    setLocal((l) => ({ ...l, [id]: at }))
    setErr(null)
    try { await api.put(`/admin/guide-items/${id}/pin`, at ?? { x: null, y: null }) }
    catch (x) { setErr(x); setLocal((l) => ({ ...l, [id]: before ?? (map?.pins.find((p) => p.id === id) ?? null) })) }
  }

  async function addPlace() {
    const title = nw.title.trim()
    if (!title) return
    setBusy(true); setErr(null)
    try {
      const it = (await api.post<Place>(`/admin/events/${eventId}/guide/items`, { kind: nw.kind, title, location: nw.location.trim() || null })).data
      setFresh((f) => [...f, it])
      setSel(it.id)
      setAdding(false)
      setNw({ title: '', kind: nw.kind, location: '' })
      onChanged(`${title} added to the guide (${kindTitle(nw.kind)}). Now click where it is on the map.`)
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  function onStage(e: MouseEvent<HTMLDivElement>) {
    if (!selected) return
    const r = e.currentTarget.getBoundingClientRect()
    const x = Math.min(100, Math.max(0, ((e.clientX - r.left) / r.width) * 100))
    const y = Math.min(100, Math.max(0, ((e.clientY - r.top) / r.height) * 100))
    place(selected.id, { x: Math.round(x * 100) / 100, y: Math.round(y * 100) / 100 })
    // Move on to the next place that is not on the map yet, so pinning many places is quick.
    const next = offered.find((p) => p.id !== selected.id && !pins.has(p.id))
    setSel(next?.id ?? null)
  }

  const picker = (
    <input ref={file} type="file" accept="image/jpeg,image/png,image/webp" hidden onChange={(e) => upload(e.target.files?.[0])} />
  )

  if (!map) {
    return (
      <section className="card">
        <div className="card-head"><div><h3>🗺️ Campus map <span className="muted" style={{ fontWeight: 500 }}>· परिसर मानचित्र</span></h3><p className="sub">A full view of the conference place, with every hall, stay, food court and office pinned on it.</p></div></div>
        <ErrorBox error={err} />
        <div className="empty" style={{ display: 'grid', gap: 10, justifyItems: 'center', textAlign: 'center' }}>
          <p style={{ margin: 0, maxWidth: 520 }}>Upload one picture of the whole place: the layout drawing from the organisers, a hand-drawn plan photographed flat, or a screenshot of the satellite view from Google Maps. JPG, PNG or WebP, up to 8 MB.</p>
          <button className="btn primary" disabled={busy} onClick={() => file.current?.click()}>{busy ? 'Uploading…' : 'Upload campus map'}</button>
          {picker}
        </div>
      </section>
    )
  }

  return (
    <section className="card">
      <div className="card-head">
        <div>
          <h3>🗺️ Campus map <span className="muted" style={{ fontWeight: 500 }}>· परिसर मानचित्र</span></h3>
          <p className="sub">{selected
            ? <>Click on the map where <b>{selected.title}</b> is.</>
            : 'Choose a place on the right, then click where it is on the map. Click a pin to move or remove it.'}</p>
        </div>
        <div className="toolbar">
          <button className="btn small" disabled={busy} onClick={() => file.current?.click()}>{busy ? 'Uploading…' : 'Replace picture'}</button>
          <button className="btn small danger" disabled={busy} onClick={removeMap}>Remove map</button>
          {picker}
        </div>
      </div>
      <ErrorBox error={err} />
      <div className="campus">
        <div className={`campus-stage ${selected ? 'placing' : ''}`} onClick={onStage}>
          <img src={map.url} alt="Campus map" width={map.width ?? undefined} height={map.height ?? undefined} draggable={false} />
          {offered.filter((p) => pins.has(p.id)).map((p) => {
            const at = pins.get(p.id)!
            return (
              <button key={p.id} type="button" className={`campus-pin ${sel === p.id ? 'on' : ''}`} title={`${p.title} · ${kindTitle(p.kind)}`}
                style={{ left: `${at.x}%`, top: `${at.y}%`, ['--pin' as string]: p.color ?? PIN_COLOR[p.kind] ?? 'var(--saffron)' }}
                onClick={(e) => { e.stopPropagation(); setSel(sel === p.id ? null : p.id) }}>
                <i><b>{EMOJI[p.kind] ? '' : '•'}</b></i>
                <span>{EMOJI[p.kind]} {p.title}</span>
              </button>
            )
          })}
        </div>

        <div style={{ display: 'grid', gap: 8 }}>
          <input className="input" placeholder="Search places" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Search places" />
          <span className="muted" style={{ fontSize: 12 }}>{offered.filter((p) => pins.has(p.id)).length} of {offered.length} places on the map</span>
          {!adding ? (
            <button type="button" className="btn small" onClick={() => setAdding(true)}>+ Add a place that is not listed</button>
          ) : (
            <div className="campus-add">
              <b style={{ fontSize: 13 }}>New place on the campus</b>
              <div className="chips">
                {QUICK.map((n) => (
                  <button key={n} type="button" className={nw.title === n ? 'on' : ''} onClick={() => setNw({ ...nw, title: n })}>{n}</button>
                ))}
              </div>
              <input className="input" placeholder="Name, e.g. Gate 2 or Hall B washrooms" value={nw.title} maxLength={120}
                onChange={(e) => setNw({ ...nw, title: e.target.value })} onKeyDown={(e) => { if (e.key === 'Enter') addPlace() }} autoFocus />
              <select className="input" value={nw.kind} onChange={(e) => setNw({ ...nw, kind: e.target.value })} aria-label="Guide section">
                {ADDABLE.filter((k) => kinds.some((x) => x.kind === k)).map((k) => <option key={k} value={k}>{EMOJI[k]} {kindTitle(k)}</option>)}
              </select>
              <input className="input" placeholder="Where, in words (optional) – e.g. behind the dining hall" value={nw.location} maxLength={160}
                onChange={(e) => setNw({ ...nw, location: e.target.value })} />
              <span className="muted" style={{ fontSize: 12 }}>It is also added to that section of the guide, so delegates can open it.</span>
              <div className="toolbar">
                <button type="button" className="btn small primary" disabled={busy || !nw.title.trim()} onClick={addPlace}>{busy ? 'Adding…' : 'Add, then click on the map'}</button>
                <button type="button" className="btn small ghost" onClick={() => setAdding(false)}>Cancel</button>
              </div>
            </div>
          )}
          {selected && pins.has(selected.id) && (
            <div className="toolbar">
              <button className="btn small" onClick={() => { place(selected.id, null); setSel(null) }}>Take {selected.title} off the map</button>
              <button className="btn small ghost" onClick={() => setSel(null)}>Done</button>
            </div>
          )}
          {offered.length === 0 && <p className="muted" style={{ fontSize: 13 }}>Add places in the other guide sections first (sessions, food, offices, stay…). They appear here to pin.</p>}
          <div className="campus-list">
            {list.map((p, i) => (<Fragment key={p.id}>
              {OUTSIDE.has(p.kind) && !OUTSIDE.has(list[i - 1]?.kind ?? '') && (
                <span className="muted campus-group">Outside the campus</span>
              )}
              <button key={p.id} type="button" className={sel === p.id ? 'on' : ''} onClick={() => setSel(sel === p.id ? null : p.id)}>
                <span className="dot" style={{ background: p.color ?? PIN_COLOR[p.kind] ?? 'var(--saffron)' }} />
                <span>{EMOJI[p.kind]} {p.title}</span>
                <small>{pins.has(p.id) ? '📍 on map' : kindTitle(p.kind)}</small>
              </button>
            </Fragment>))}
          </div>
        </div>
      </div>
    </section>
  )
}
