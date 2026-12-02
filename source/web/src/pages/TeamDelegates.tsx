import { motion } from 'framer-motion'
import { useEffect, useMemo, useState } from 'react'
import { Link, Navigate, useParams } from 'react-router-dom'
import { api, ApiError } from '../api'
import { useAuth } from '../auth'
import { ErrorBox, Icon, Skeleton, telHref, waHref } from '../components/ui'
import { useSeo } from '../seo'

interface Row {
  id: number; name: string; member_id: string | null; mobile: string | null; gender: string | null; prant: string | null
  responsibility: string | null; arrived: boolean
  travel: { mode: string | null; reference: string | null; arrival_point: string | null; arriving_at: string | null; departing_at: string | null; needs_pickup: boolean; needs_stay: boolean } | null
}
interface Meta { view: 'arrivals' | 'delegates'; tools: string[]; team: { id: number; name: string }; event: { id: number; title: string }; modes: string[]; points: string[]; total: number }

const MODE: Record<string, string> = { train: '🚆 Train', bus: '🚌 Bus', flight: '✈️ Flight', car: '🚗 Car', own: '🚗 Own vehicle', other: 'Other' }
const day = (iso: string) => new Intl.DateTimeFormat('en-IN', { timeZone: 'Asia/Kolkata', weekday: 'short', day: 'numeric', month: 'short' }).format(new Date(iso))
const time = (iso: string) => new Intl.DateTimeFormat('en-IN', { timeZone: 'Asia/Kolkata', hour: 'numeric', minute: '2-digit' }).format(new Date(iso))

/**
 * For volunteers – no admin panel: the delegates their department needs. Transport sees who
 * arrives when, by train / bus / flight and at which station; a delegate desk sees the full list.
 * The admin decides per department (Admin → Conference team → "Volunteers can see").
 */
export default function TeamDelegates() {
  const { teamId = '' } = useParams()
  const { me, loading } = useAuth()
  const [view, setView] = useState<'arrivals' | 'delegates' | null>(null)
  const [rows, setRows] = useState<Row[] | null>(null)
  const [meta, setMeta] = useState<Meta | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [q, setQ] = useState('')
  const [mode, setMode] = useState('')
  const [point, setPoint] = useState('')
  useSeo({ title: meta ? `${meta.view === 'arrivals' ? 'Arrivals' : 'Delegates'} · ${meta.team.name}` : 'Delegates', noindex: true })

  useEffect(() => {
    if (!me) return
    const qs = new URLSearchParams({ ...(view ? { view } : {}), ...(mode ? { mode } : {}), ...(point ? { point } : {}) })
    let live = true
    setRows(null)
    api.get<Row[]>(`/conference-teams/${teamId}/delegates?${qs}`)
      .then((r) => { if (live) { setRows(r.data); setMeta(r.meta as unknown as Meta); setErr(null) } })
      .catch((x) => { if (live) setErr(x) })
    return () => { live = false }
  }, [teamId, me, view, mode, point])

  const shown = useMemo(() => {
    const t = q.trim().toLowerCase()
    return (rows ?? []).filter((r) => !t || `${r.name} ${r.member_id ?? ''} ${r.mobile ?? ''} ${r.prant ?? ''} ${r.travel?.reference ?? ''}`.toLowerCase().includes(t))
  }, [rows, q])
  const byDay = useMemo(() => {
    const m = new Map<string, Row[]>()
    shown.forEach((r) => { const k = r.travel?.arriving_at ? day(r.travel.arriving_at) : 'Time not given'; m.set(k, [...(m.get(k) ?? []), r]) })
    return [...m.entries()]
  }, [shown])

  if (!loading && !me) return <Navigate to={`/login?next=/conference/team/${teamId}/delegates`} replace />
  const noAccess = err instanceof ApiError && err.code === 'NO_ACCESS'
  const v = meta?.view ?? view ?? 'arrivals'

  return (
    <div className="page wrap" style={{ maxWidth: 1000 }}>
      <Link to="/me" className="btn ghost sm" style={{ marginBottom: 12 }}><Icon name="back" size={16} /> Home</Link>
      <h1 style={{ fontSize: 'clamp(26px, 4vw, 36px)', fontWeight: 800, margin: '0 0 4px' }}>{v === 'arrivals' ? 'Arrivals' : 'Delegates'}{meta ? ` · ${meta.team.name}` : ''}</h1>
      {meta && <p className="muted" style={{ marginTop: 0 }}>{meta.event.title} · {meta.total} {v === 'arrivals' ? 'travelling' : 'delegates'}</p>}
      {noAccess ? <div className="hint">{(err as ApiError).message}</div> : <ErrorBox error={err} />}
      {meta && meta.tools.length > 1 && (
        <div className="chips" style={{ marginBottom: 12 }}>
          <button className={`chip-btn ${v === 'arrivals' ? 'on' : ''}`} onClick={() => setView('arrivals')}>🚆 Arrivals</button>
          <button className={`chip-btn ${v === 'delegates' ? 'on' : ''}`} onClick={() => setView('delegates')}>🪪 All delegates</button>
        </div>
      )}
      {meta && (
        <div className="td-filters">
          <input className="input" placeholder="Search name, phone, prant, train number…" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Search" />
          {meta.modes.length > 0 && <select className="input" value={mode} onChange={(e) => setMode(e.target.value)} aria-label="Travel"><option value="">All travel</option>{meta.modes.map((m) => <option key={m} value={m}>{MODE[m] ?? m}</option>)}</select>}
          {meta.points.length > 0 && <select className="input" value={point} onChange={(e) => setPoint(e.target.value)} aria-label="Arrival point"><option value="">All stations / airports</option>{meta.points.map((p) => <option key={p} value={p}>{p}</option>)}</select>}
        </div>
      )}
      {!rows && !err && <Skeleton h={70} n={5} />}
      {rows && shown.length === 0 && <p className="muted">No one here yet.</p>}
      {rows && v === 'arrivals' && byDay.map(([d, list]) => (
        <section key={d} style={{ marginBottom: 22 }}>
          <h2 className="td-day">{d} <span className="muted">· {list.length}</span></h2>
          <div className="td-list">{list.map((r, i) => <RowCard key={r.id} r={r} i={i} arrivals />)}</div>
        </section>
      ))}
      {rows && v === 'delegates' && <div className="td-list">{shown.map((r, i) => <RowCard key={r.id} r={r} i={i} />)}</div>}
    </div>
  )
}

function RowCard({ r, i, arrivals }: { r: Row; i: number; arrivals?: boolean }) {
  const t = r.travel
  return (
    <motion.div className="td-row" initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: Math.min(i, 12) * .02 }}>
      {arrivals && <span className="td-time">{t?.arriving_at ? time(t.arriving_at) : '–'}</span>}
      <span className="td-body">
        <b>{r.name}{r.arrived && <span className="td-arrived">✓ arrived</span>}</b>
        <small className="muted">{[r.member_id, r.prant, r.gender, r.responsibility].filter(Boolean).join(' · ')}</small>
        {t && <small>{[t.mode ? (MODE[t.mode] ?? t.mode) : null, t.reference, t.arrival_point].filter(Boolean).join(' · ')}{t.needs_pickup ? ' · needs pickup' : ''}{t.needs_stay ? ' · needs stay' : ''}{t.departing_at ? ` · leaves ${day(t.departing_at)} ${time(t.departing_at)}` : ''}</small>}
      </span>
      {r.mobile && <span className="td-call">
        <a className="btn sm" href={telHref(r.mobile)} aria-label={`Call ${r.name}`}><Icon name="phone" size={16} /></a>
        <a className="btn sm" href={waHref(r.mobile)} target="_blank" rel="noreferrer" aria-label={`WhatsApp ${r.name}`}><Icon name="chat" size={16} /></a>
      </span>}
    </motion.div>
  )
}
