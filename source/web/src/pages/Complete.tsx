import { useEffect, useState, type FormEvent } from 'react'
import AreaSelect, { type AreaPick } from '../components/AreaSelect'
import { Navigate, useNavigate, useSearchParams } from 'react-router-dom'
import { api } from '../api'
import { nameOf, useAuth } from '../auth'
import { ErrorBox, Icon, Orbs } from '../components/ui'
import { useSeo } from '../seo'

/** After signing up with Google (or any account missing them): name, gender and area, once. */
export default function Complete() {
  useSeo({ title: 'Complete your profile', noindex: true })
  const { me, loading, refresh } = useAuth()
  const nav = useNavigate()
  const [params] = useSearchParams()
  const next = params.get('next') || '/me'
  const [name, setName] = useState(() => (me ? nameOf(me) : ''))
  const [gender, setGender] = useState(me?.profile?.gender ?? me?.gender ?? '')
  const [email, setEmail] = useState(me?.email ?? '')
  const [area, setArea] = useState<AreaPick>({ unitId: null, prant: null, complete: false })
  useEffect(() => {
    if (!me) return
    setName((v) => v || nameOf(me)); setGender((v) => v || me.profile?.gender || me.gender || ''); setEmail((v) => v || me.email || '')
  }, [me])
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)

  if (!loading && !me) return <Navigate to="/login" replace />
  if (!me) return null
  if (!me.missing?.length) return <Navigate to={next} replace />
  const needArea = me.missing.includes('area')

  async function save(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setErr(null)
    try {
      await api.patch('/me/profile', {
        full_name: name.trim(), gender, email: email.trim() || null,
        ...(needArea ? { org_unit_id: area.unitId, prant: area.prant } : {}),
      })
      await refresh()
      nav(next, { replace: true })
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <div className="page wrap" style={{ maxWidth: 640 }}>
      <div className="banner" style={{ background: 'linear-gradient(135deg, #F6A04D, #E3620C 50%, #B84C04)' }}>
        <Orbs />
        <div style={{ position: 'relative', zIndex: 2 }}>
          <span style={{ opacity: .9, fontWeight: 700 }}>One last step</span>
          <h1>Complete your profile</h1>
          <p style={{ opacity: .9 }}>A few details so your area office knows you and you see events near you.</p>
        </div>
      </div>
      <form className="card" style={{ display: 'grid', gap: 14, padding: 28 }} onSubmit={save}>
        <ErrorBox error={err} />
        <div className="field"><label htmlFor="cn">Full name *</label><input id="cn" className="input" required minLength={2} value={name} onChange={(e) => setName(e.target.value)} /></div>
        <div className="field"><label>Gender *</label>
          <div className="seg">{[['male', 'Male'], ['female', 'Female'], ['other', 'Other']].map(([k, l]) => <button type="button" key={k} className={gender === k ? 'on' : ''} onClick={() => setGender(k)}>{l}</button>)}</div>
        </div>
        <div className="field"><label htmlFor="ce">Email (optional)</label><input id="ce" className="input" type="email" value={email} onChange={(e) => setEmail(e.target.value)} /></div>
        {needArea && (
          <div className="row2">
            <AreaSelect idPrefix="cp" onChange={setArea} />
          </div>
        )}
        <button className="btn primary block" disabled={busy || !gender || (needArea && !area.complete)}>{busy ? 'Saving…' : <>Continue <Icon name="arrow" size={18} /></>}</button>
        <p className="muted" style={{ fontSize: 13, textAlign: 'center' }}>Signed in as {me.mobile}</p>
      </form>
    </div>
  )
}
