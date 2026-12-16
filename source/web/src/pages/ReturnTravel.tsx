import { motion } from 'framer-motion'
import { useEffect, useState, type FormEvent } from 'react'
import { Link, Navigate, useLocation, useNavigate, useParams } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import { ErrorBox, Icon, Orbs, Skeleton, fmtDate } from '../components/ui'
import { useFetch } from '../useFetch'
import { useSeo } from '../seo'
import { Celebrate } from './Auth'

interface ReturnForm {
  return_at: string | null; return_mode: string | null; return_reference: string | null; return_point: string | null
  needs_drop: boolean; drop_status: string; return_notes: string | null; submitted_at: string | null
}
interface Data {
  event: { id: number; title: string; starts_at: string; ends_at: string }
  open: boolean
  form: ReturnForm | null
  prefill: { return_at: string | null; return_mode: string | null } | null
  options: { modes: { key: string; label: string }[]; points: string[] }
}

const toLocal = (iso: string | null | undefined) => (iso ? new Date(new Date(iso).getTime() - new Date().getTimezoneOffset() * 6e4).toISOString().slice(0, 16) : '')

/** The return travel form: when and how you go back, from where, and whether you need a drop. */
export default function ReturnTravel() {
  useSeo({ title: 'Return travel form', noindex: true })
  const { id } = useParams()
  const nav = useNavigate()
  const { pathname } = useLocation()
  const { me, loading } = useAuth()
  const { data, error } = useFetch<Data>(me ? `/events/${id}/return-travel` : null)
  const [f, setF] = useState({ return_at: '', return_mode: '', return_reference: '', return_point: '', needs_drop: true, return_notes: '' })
  const [other, setOther] = useState(false)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [done, setDone] = useState(false)
  const set = (p: Partial<typeof f>) => setF((x) => ({ ...x, ...p }))

  useEffect(() => {
    if (!data) return
    const s = data.form
    const point = s?.return_point ?? ''
    setF({
      return_at: toLocal(s?.return_at ?? data.prefill?.return_at), return_mode: s?.return_mode ?? data.prefill?.return_mode ?? '',
      return_reference: s?.return_reference ?? '', return_point: point, needs_drop: s ? s.needs_drop : true, return_notes: s?.return_notes ?? '',
    })
    if (point && !data.options.points.includes(point)) setOther(true)
  }, [data])

  if (!loading && !me) return <Navigate to={`/login?next=${encodeURIComponent(pathname)}`} replace />
  if (error) return <div className="page wrap"><ErrorBox error={error} /></div>
  if (!data) return <div className="page wrap"><Skeleton h={200} n={2} /></div>
  const e = data.event
  const own = f.return_mode === 'own'

  const header = (
    <div className="banner" style={{ background: 'linear-gradient(135deg, #4FB3F6, #1F7AE0 45%, #1554A8)' }}>
      <Orbs />
      <div style={{ position: 'relative', zIndex: 2, display: 'grid', gap: 8 }}>
        <span style={{ opacity: .9, fontWeight: 700 }}>Return travel form · <span className="hi">वापसी यात्रा</span></span>
        <h1>{e.title}</h1>
        <p style={{ opacity: .9 }}>Ends {fmtDate(e.ends_at)}</p>
      </div>
    </div>
  )

  if (!data.open) {
    return (
      <div className="page wrap" style={{ maxWidth: 820 }}>
        {header}
        <div className="card closed">
          <span className="ic"><Icon name="clock" size={26} /></span>
          <div>
            <h2>The return travel form is not open</h2>
            <p className="muted">{data.form ? 'Your return details are in. Call the helpline if something changes.' : 'It opens closer to the end of the conference. Please check again later.'}</p>
          </div>
          <Link to={`/guide/${id}`} className="btn dark">Open the guide</Link>
        </div>
      </div>
    )
  }

  async function submit(ev: FormEvent) {
    ev.preventDefault()
    if (!f.return_mode) { setErr(new Error('Choose how you are going back.')); return }
    setBusy(true); setErr(null)
    try {
      await api.put(`/events/${id}/return-travel`, {
        return_at: new Date(f.return_at).toISOString(), return_mode: f.return_mode,
        return_reference: f.return_reference.trim() || null, return_point: own ? null : f.return_point.trim(),
        needs_drop: !own && f.needs_drop, return_notes: f.return_notes.trim() || null,
      })
      setDone(true)
      setTimeout(() => nav(`/guide/${id}`), 1500)
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  const Step = ({ n, t }: { n: number; t: string }) => <h2 className="step-h"><span>{n}</span>{t}</h2>
  return (
    <div className="page wrap" style={{ maxWidth: 820 }}>
      {header}
      <motion.form className="card" style={{ display: 'grid', gap: 16, padding: 30 }} onSubmit={submit} initial={{ opacity: 0, y: 20 }} animate={{ opacity: 1, y: 0 }}>
        <p className="muted">{data.form ? 'Your return details are in – change anything and save again.' : 'Tell us when and how you go back, so a vehicle can drop you on time.'}</p>
        <ErrorBox error={err} />

        <Step n={1} t="When you leave" />
        <div className="field"><label htmlFor="rat">Date and time you leave</label><input id="rat" className="input" type="datetime-local" required value={f.return_at} onChange={(ev) => set({ return_at: ev.target.value })} /></div>

        <Step n={2} t="How you are going back" />
        <div className="seg">{data.options.modes.map((o) => <button type="button" key={o.key} className={f.return_mode === o.key ? 'on' : ''} onClick={() => set({ return_mode: o.key })}>{o.label}</button>)}</div>
        {f.return_mode && !own && (
          <div className="row2">
            <div className="field"><label htmlFor="rref">Train, bus or flight number (optional)</label><input id="rref" className="input" placeholder="e.g. 12723 Telangana Express" value={f.return_reference} onChange={(ev) => set({ return_reference: ev.target.value })} /></div>
            <div className="field"><label htmlFor="rpt">Leaving from</label>
              <select id="rpt" className="input" required={!other} value={other ? '__other' : f.return_point} onChange={(ev) => { const v = ev.target.value; if (v === '__other') { setOther(true); set({ return_point: '' }) } else { setOther(false); set({ return_point: v }) } }}>
                <option value="">Station, airport or bus stand</option>
                {data.options.points.map((p) => <option key={p} value={p}>{p}</option>)}
                <option value="__other">Somewhere else</option>
              </select>
              {other && <input className="input" required placeholder="Where do you leave from?" value={f.return_point} onChange={(ev) => set({ return_point: ev.target.value })} style={{ marginTop: 8 }} />}
            </div>
          </div>
        )}
        {f.return_mode && !own && (
          <label className="check-row"><input type="checkbox" checked={f.needs_drop} onChange={(ev) => set({ needs_drop: ev.target.checked })} /> I need a drop from the venue to this place</label>
        )}
        {own && <small className="muted">No drop is arranged for people going back in their own vehicle.</small>}

        <Step n={3} t="Anything else (optional)" />
        <div className="field"><textarea className="input" rows={3} maxLength={300} placeholder="e.g. travelling with 4 others from my district" value={f.return_notes} onChange={(ev) => set({ return_notes: ev.target.value })} aria-label="Notes" /></div>

        <div style={{ display: 'flex', gap: 10, marginTop: 10, flexWrap: 'wrap' }}>
          <Link to={`/guide/${id}`} className="btn ghost">Cancel</Link>
          <div className="grow" />
          <button className="btn primary" disabled={busy || !f.return_mode}>{busy ? 'Saving…' : data.form ? 'Save changes' : 'Send return details'}</button>
        </div>
      </motion.form>
      {done && <Celebrate text="Saved!" />}
    </div>
  )
}
