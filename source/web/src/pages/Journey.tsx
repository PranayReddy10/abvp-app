import { motion } from 'framer-motion'
import { useEffect, useState, type FormEvent } from 'react'
import { Link, Navigate, useNavigate } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import { ErrorBox, Orbs } from '../components/ui'
import { useSeo } from '../seo'
import { useFeatures } from '../analytics'
import type { JourneyRole } from '../types'
import { Celebrate } from './Auth'

const YEAR = new Date().getFullYear()
const YEARS = Array.from({ length: YEAR - 1949 + 1 }, (_, i) => YEAR - i)
const STATUS: [string, string][] = [['active', 'Active karyakarta'], ['former', 'Former karyakarta'], ['supporter', 'Supporter / well-wisher']]
const LEVELS: [string, string][] = [['unit', 'Unit / college'], ['nagar', 'Nagar'], ['district', 'District'], ['vibhag', 'Vibhag'], ['prant', 'Prant'], ['kshetra', 'Kshetra'], ['national', 'National'], ['other', 'Other']]
const NOW: [string, string][] = [['student', 'Studying'], ['job', 'Job'], ['business', 'Business'], ['profession', 'Professional'], ['teaching', 'Teaching'], ['public_life', 'Public life'], ['farming', 'Farming'], ['homemaker', 'Homemaker'], ['retired', 'Retired'], ['other', 'Other']]
const HELP: [string, string][] = [['mentor', 'Guide students'], ['volunteer', 'Volunteer at events'], ['speak', 'Speak at programmes'], ['donate', 'Support financially'], ['network', 'Connect people']]

type Role = { title: string; level: string; place: string; from: string; to: string }
const emptyRole = (): Role => ({ title: '', level: '', place: '', from: '', to: '' })
const fromApi = (r: JourneyRole): Role => ({ title: r.title, level: r.level ?? '', place: r.place ?? '', from: r.from ? String(r.from) : '', to: r.to ? String(r.to) : '' })

/** "My ABVP journey": since when, responsibilities held, what you do now – for current and former karyakartas and well-wishers. */
export default function Journey() {
  useSeo({ title: 'My ABVP journey', noindex: true })
  const { me, loading, refresh } = useAuth()
  const feat = useFeatures()
  const nav = useNavigate()
  const [status, setStatus] = useState('')
  const [joined, setJoined] = useState('')
  const [joinedPlace, setJoinedPlace] = useState('')
  const [roles, setRoles] = useState<Role[]>([])
  const [now, setNow] = useState('')
  const [nowDetails, setNowDetails] = useState('')
  const [nowCity, setNowCity] = useState('')
  const [help, setHelp] = useState<string[]>([])
  const [note, setNote] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [done, setDone] = useState(false)
  const had = !!me?.profile?.journey

  useEffect(() => {
    const j = me?.profile?.journey
    if (!j) return
    setStatus(j.status); setJoined(j.joined_year ? String(j.joined_year) : ''); setJoinedPlace(j.joined_place ?? '')
    setRoles(j.roles.map(fromApi)); setNow(j.now_doing ?? ''); setNowDetails(j.now_details ?? ''); setNowCity(j.now_city ?? '')
    setHelp(j.can_help ?? []); setNote(j.note ?? '')
  }, [me?.profile?.journey])

  if (!loading && !me) return <Navigate to="/login?next=%2Fme%2Fjourney" replace />
  if (!me) return null
  if (!feat.journey) return <Navigate to="/me" replace />

  const setRole = (i: number, p: Partial<Role>) => setRoles((rs) => rs.map((r, k) => (k === i ? { ...r, ...p } : r)))
  const years = joined ? YEAR - Number(joined) : 0

  async function save(ev: FormEvent) {
    ev.preventDefault()
    if (!status) { setErr(new Error('Choose how you are connected with ABVP.')); return }
    setBusy(true); setErr(null)
    try {
      await api.put('/me/journey', {
        status, joined_year: joined ? Number(joined) : null, joined_place: joinedPlace.trim() || null,
        roles: roles.filter((r) => r.title.trim()).map((r) => ({ title: r.title.trim(), level: r.level || null, place: r.place.trim() || null, from: r.from ? Number(r.from) : null, to: r.to ? Number(r.to) : null })),
        now_doing: now || null, now_details: nowDetails.trim() || null, now_city: nowCity.trim() || null, can_help: help, note: note.trim() || null,
      })
      await refresh()
      setDone(true)
      setTimeout(() => nav('/me'), 1400)
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  async function clear() {
    if (!window.confirm('Remove your ABVP journey? Everything on this page will be deleted.')) return
    setBusy(true); setErr(null)
    try { await api.put('/me/journey', { clear: true }); await refresh(); nav('/me') } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  const Step = ({ n, t, sub }: { n: number; t: string; sub?: string }) => <div><h2 className="step-h"><span>{n}</span>{t}</h2>{sub && <p className="muted" style={{ marginTop: 2 }}>{sub}</p>}</div>

  return (
    <div className="page wrap" style={{ maxWidth: 820 }}>
      <div className="banner" style={{ background: 'linear-gradient(135deg, #FF9933, #E3620C 45%, #8A3A05)' }}>
        <Orbs />
        <div style={{ position: 'relative', zIndex: 2, display: 'grid', gap: 8 }}>
          <span style={{ opacity: .9, fontWeight: 700 }}>My ABVP journey · <span className="hi">मेरी अभाविप यात्रा</span></span>
          <h1>{years > 0 ? `${years} years with ABVP` : 'Your story with ABVP'}</h1>
          <p style={{ opacity: .92, maxWidth: '60ch' }}>For current and former karyakartas and well-wishers. It helps your unit stay in touch and find people who can guide.</p>
        </div>
      </div>

      <motion.form className="card" style={{ display: 'grid', gap: 16, padding: 30 }} onSubmit={save} initial={{ opacity: 0, y: 20 }} animate={{ opacity: 1, y: 0 }}>
        <ErrorBox error={err} />

        <Step n={1} t="You and ABVP" />
        <div className="seg" role="radiogroup" aria-label="I am">{STATUS.map(([k, l]) => <button type="button" role="radio" aria-checked={status === k} key={k} className={status === k ? 'on' : ''} onClick={() => setStatus(k)}>{status === k ? '✓ ' : ''}{l}</button>)}</div>
        <div className="row2">
          <div className="field"><label htmlFor="jy">With ABVP since</label>
            <select id="jy" className="input" value={joined} onChange={(e) => setJoined(e.target.value)}><option value="">Choose the year</option>{YEARS.map((y) => <option key={y} value={y}>{y}</option>)}</select></div>
          <div className="field"><label htmlFor="jp">Where you joined</label><input id="jp" className="input" maxLength={120} placeholder="College or town" value={joinedPlace} onChange={(e) => setJoinedPlace(e.target.value)} /></div>
        </div>

        <Step n={2} t="Responsibilities you held" sub="Add each one, newest first is fine." />
        {roles.map((r, i) => (
          <div key={i} className="journey-role">
            <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
              <span className="jr-n">{i + 1}</span><b style={{ flex: 1 }}>Responsibility</b>
              <button type="button" className="btn ghost sm" onClick={() => setRoles((rs) => rs.filter((_, k) => k !== i))} aria-label={`Remove responsibility ${i + 1}`}>✕ Remove</button>
            </div>
            <div className="row2">
              <div className="field"><label htmlFor={`rt${i}`}>Responsibility</label><input id={`rt${i}`} className="input" maxLength={80} placeholder="e.g. Unit Pramukh, Prant Sah Mantri" value={r.title} onChange={(e) => setRole(i, { title: e.target.value })} /></div>
              <div className="field"><label htmlFor={`rl${i}`}>Level</label><select id={`rl${i}`} className="input" value={r.level} onChange={(e) => setRole(i, { level: e.target.value })}><option value="">Choose</option>{LEVELS.map(([k, l]) => <option key={k} value={k}>{l}</option>)}</select></div>
            </div>
            <div className="row3">
              <div className="field"><label htmlFor={`rp${i}`}>Place</label><input id={`rp${i}`} className="input" maxLength={80} placeholder="College, district or prant" value={r.place} onChange={(e) => setRole(i, { place: e.target.value })} /></div>
              <div className="field"><label htmlFor={`rf${i}`}>From</label><select id={`rf${i}`} className="input" value={r.from} onChange={(e) => setRole(i, { from: e.target.value, to: r.to && Number(r.to) < Number(e.target.value) ? '' : r.to })}><option value="">Year</option>{YEARS.map((y) => <option key={y} value={y}>{y}</option>)}</select></div>
              <div className="field"><label htmlFor={`ru${i}`}>To</label><select id={`ru${i}`} className="input" value={r.to} onChange={(e) => setRole(i, { to: e.target.value })}><option value="">{r.from ? 'Still doing it' : 'Year'}</option>{YEARS.filter((y) => !r.from || y >= Number(r.from)).map((y) => <option key={y} value={y}>{y}</option>)}</select></div>
            </div>
          </div>
        ))}
        {roles.length < 15 && <button type="button" className="btn ghost" style={{ justifySelf: 'start' }} onClick={() => setRoles((rs) => [...rs, emptyRole()])}>+ {roles.length ? 'Add another' : 'Add a responsibility'}</button>}

        <Step n={3} t="What you do now" />
        <div className="seg">{NOW.map(([k, l]) => <button type="button" key={k} className={now === k ? 'on' : ''} aria-pressed={now === k} onClick={() => setNow(now === k ? '' : k)}>{l}</button>)}</div>
        <div className="row2">
          <div className="field"><label htmlFor="nd">Details</label><input id="nd" className="input" maxLength={160} placeholder="e.g. Software engineer at a company" value={nowDetails} onChange={(e) => setNowDetails(e.target.value)} /></div>
          <div className="field"><label htmlFor="nc">City you live in</label><input id="nc" className="input" maxLength={80} value={nowCity} onChange={(e) => setNowCity(e.target.value)} /></div>
        </div>

        <Step n={4} t="How you can help" sub="Optional. Choose any." />
        <div className="seg">{HELP.map(([k, l]) => { const on = help.includes(k); return <button type="button" key={k} className={on ? 'on' : ''} aria-pressed={on} onClick={() => setHelp((h) => (on ? h.filter((x) => x !== k) : [...h, k]))}>{on ? '✓ ' : ''}{l}</button> })}</div>

        <Step n={5} t="Anything else (optional)" sub="A memory, a campaign you led, or a message." />
        <div className="field"><textarea className="input" rows={4} maxLength={1000} placeholder="Write here" value={note} onChange={(e) => setNote(e.target.value)} aria-label="Anything else" /></div>

        <div style={{ display: 'flex', gap: 10, marginTop: 10, flexWrap: 'wrap' }}>
          <Link to="/me" className="btn ghost">Cancel</Link>
          {had && <button type="button" className="btn ghost" onClick={clear} disabled={busy}>Remove</button>}
          <div className="grow" />
          <button className="btn primary" disabled={busy}>{busy ? 'Saving…' : 'Save my journey'}</button>
        </div>
      </motion.form>
      {done && <Celebrate text="Saved!" />}
    </div>
  )
}
