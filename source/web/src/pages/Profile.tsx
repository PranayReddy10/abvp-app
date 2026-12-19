import { motion } from 'framer-motion'
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { Link, Navigate } from 'react-router-dom'
import { api, ApiError } from '../api'
import { nameOf, useAuth } from '../auth'
import { Avatar, ErrorBox, Icon, Orbs, Skeleton, Tick } from '../components/ui'
import type { OrgUnit, Vibhag } from '../types'
import { useFeatures } from '../analytics'
import { useSeo } from '../seo'
import { useFetch } from '../useFetch'

const OCCUPATIONS = ['Student', 'Teacher', 'Professional', 'Other']
const fieldErr = (e: unknown, k: string) => (e instanceof ApiError ? e.fields?.[k]?.[0] : undefined)

function Section({ title, sub, children, id }: { title: string; sub?: string; children: ReactNode; id?: string }) {
  return (
    <motion.section id={id} className="card" style={{ display: 'grid', gap: 16 }} initial={{ opacity: 0, y: 16 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true }}>
      <div><h2 style={{ fontSize: 22, fontWeight: 800 }}>{title}</h2>{sub && <p className="muted" style={{ marginTop: 4 }}>{sub}</p>}</div>
      {children}
    </motion.section>
  )
}

/** Edit your details, area (state → district), Vibhags, photo and password. */
export default function Profile() {
  useSeo({ title: 'Edit profile', noindex: true })
  const { me, loading, refresh } = useAuth()
  const feat = useFeatures()
  const states = useFetch<OrgUnit[]>('/org/units')
  const vibhags = useFetch<Vibhag[]>('/vibhags')
  const [f, setF] = useState({ username: '', full_name: '', email: '', gender: '', date_of_birth: '', occupation: 'Student', institution: '', course: '', study_year: '', prant: '', bio: '', public_profile: true, instagram: '', facebook: '' })
  const [stateId, setStateId] = useState<number | ''>('')
  const [districtId, setDistrictId] = useState<number | ''>('')
  const [districts, setDistricts] = useState<OrgUnit[] | null>(null)
  const [vibs, setVibs] = useState<number[]>([])
  const [busy, setBusy] = useState<string | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [saved, setSaved] = useState('')
  const photoInput = useRef<HTMLInputElement>(null)
  const loaded = useRef(false)

  // Fill the form once from the account.
  useEffect(() => {
    if (!me || loaded.current) return
    loaded.current = true
    const p = me.profile
    setF({
      username: p?.username ?? '', full_name: p?.full_name || me.name || '', email: me.email ?? '', gender: p?.gender ?? me.gender ?? '', date_of_birth: p?.date_of_birth ?? '',
      occupation: me.occupation ?? 'Student', institution: p?.institution ?? me.institution ?? '', course: p?.course ?? '', study_year: p?.study_year ?? '',
      prant: me.prant ?? '', bio: p?.bio ?? '',
      instagram: (p as { socials?: { instagram?: { handle: string } | null } } | null)?.socials?.instagram?.handle ?? '',
      facebook: (p as { socials?: { facebook?: { handle: string } | null } } | null)?.socials?.facebook?.handle ?? '', public_profile: (p as { public_profile?: boolean } | null)?.public_profile ?? true,
    })
    setVibs(p?.vibhags?.map((v) => v.id) ?? [])
    if (p?.org_unit) {
      setDistrictId(p.org_unit.id)
      api.get<OrgUnit[]>(`/org/units?type=district`).then((r) => {
        const d = r.data.find((x) => x.id === p.org_unit!.id)
        if (d?.parent_id) setStateId(d.parent_id)
      }).catch(() => null)
    }
  }, [me])

  // Districts of the chosen state.
  useEffect(() => {
    if (!stateId) { setDistricts(null); return }
    setDistricts(null)
    api.get<OrgUnit[]>(`/org/units?parent_id=${stateId}`).then((r) => setDistricts(r.data)).catch(() => setDistricts([]))
  }, [stateId])

  if (!loading && !me) return <Navigate to="/login?next=/me/edit" replace />
  if (!me) return <div className="page wrap"><Skeleton /></div>

  const set = (p: Partial<typeof f>) => setF({ ...f, ...p })
  const approved = me.is_member
  const areaLocked = approved
  const chosenState = states.data?.find((s) => s.id === stateId)

  async function save(e?: FormEvent) {
    e?.preventDefault()
    setBusy('save'); setErr(null); setSaved('')
    try {
      await api.patch('/me/profile', {
        ...(f.username && f.username !== (me?.profile?.username ?? '') ? { username: f.username } : {}),
        full_name: f.full_name, email: f.email || null, gender: f.gender || null, date_of_birth: f.date_of_birth || null,
        occupation: f.occupation, institution: f.institution || null, course: f.course || null, study_year: f.study_year || null,
        prant: f.prant || chosenState?.name || null, bio: f.bio || null, public_profile: f.public_profile, instagram: f.instagram.trim() || null, facebook: f.facebook.trim() || null, vibhag_ids: vibs,
        ...(districtId && !areaLocked ? { org_unit_id: districtId } : {}),
      })
      await refresh()
      setSaved('Your details are saved.')
      return true
    } catch (x) { setErr(x); return false } finally { setBusy(null) }
  }

  async function uploadPhoto(file: File) {
    setBusy('photo'); setErr(null); setSaved('')
    try {
      if (!me?.profile) { const ok = await save(); if (!ok) return }
      const fd = new FormData(); fd.append('photo', file)
      await api.post('/me/photo', fd)
      await refresh()
      setSaved('Photo updated.')
    } catch (x) { setErr(x) } finally { setBusy(null) }
  }

  return (
    <div className="page wrap" style={{ maxWidth: 860 }}>
      <div className="banner" style={{ background: 'linear-gradient(135deg, #3E8BF0, #2563C9 45%, #14161F)' }}>
        <Orbs />
        <div style={{ position: 'relative', zIndex: 2, display: 'flex', gap: 20, alignItems: 'center', flexWrap: 'wrap' }}>
          <button type="button" onClick={() => photoInput.current?.click()} className="avatar-edit" aria-label="Change photo" disabled={busy === 'photo'}>
            <Avatar name={nameOf(me) || '?'} src={me.profile?.photo_url} size={96} />
            <span className="cam"><Icon name="camera" size={16} /></span>
          </button>
          <input ref={photoInput} type="file" accept="image/jpeg,image/png,image/webp" hidden onChange={(e) => { const file = e.target.files?.[0]; if (file) uploadPhoto(file); e.target.value = '' }} />
          <div>
            <p style={{ opacity: .85 }}>{busy === 'photo' ? 'Uploading photo…' : 'Edit profile'}</p>
            <h1>{nameOf(me) || 'Your profile'}</h1>
            <p style={{ opacity: .85 }}>{me.profile?.username ? `@${me.profile.username} · ` : ''}{me.profile?.org_unit?.label ?? 'Area not chosen yet'}{me.profile?.member_id ? ` · ${me.profile.member_id}` : ''}</p>
          </div>
        </div>
      </div>

      <div style={{ display: 'grid', gap: 18 }}>
        {saved && <div className="notice" role="status">{saved}</div>}
        <ErrorBox error={err instanceof ApiError && err.fields ? null : err} />
        {feat.journey && <Link to="/me/journey" className="card journey-card">
          <span className="jc-ic"><Icon name="fire" size={22} /></span>
          <span style={{ flex: 1, display: 'grid', gap: 2 }}>
            <b style={{ fontSize: 18 }}>My ABVP journey</b>
            <small>{me.profile?.journey_summary ?? 'Your years in ABVP, responsibilities you held and what you do now.'}</small>
          </span>
          <span className="btn sm">{me.profile?.journey ? 'Edit' : 'Add'}</span>
        </Link>}

        <form onSubmit={save} style={{ display: 'grid', gap: 18 }}>
          <Section title="Your details">
            <div className="form-grid">
              <UsernameField value={f.username} current={me.profile?.username ?? ''} onChange={(v) => set({ username: v })} error={fieldErr(err, 'username') || (err instanceof ApiError && err.code?.startsWith('USERNAME') ? err.message : '')} />
              <div className="field"><label htmlFor="n">Full name *</label><input id="n" className="input" required minLength={2} value={f.full_name} onChange={(e) => set({ full_name: e.target.value })} />{fieldErr(err, 'full_name') && <small className="bad-text">{fieldErr(err, 'full_name')}</small>}</div>
              <div className="field"><label htmlFor="em">Email</label>
                <VerifyBox type="email" on={!!me.verify_contacts} verified={!!me.email_verified && f.email.trim().toLowerCase() === (me.email ?? '').toLowerCase()}
                  canVerify={!!me.email && f.email.trim().toLowerCase() === me.email.toLowerCase()} hint={f.email && f.email.trim().toLowerCase() !== (me.email ?? '').toLowerCase() ? 'Save your new email, then verify it.' : undefined} onDone={refresh}>
                  <input id="em" className="input" type="email" value={f.email} onChange={(e) => set({ email: e.target.value })} />
                </VerifyBox>
                {fieldErr(err, 'email') && <small className="bad-text">{fieldErr(err, 'email')}</small>}</div>
              <div className="field"><label htmlFor="dob">Date of birth</label><input id="dob" className="input" type="date" value={f.date_of_birth} onChange={(e) => set({ date_of_birth: e.target.value })} />{fieldErr(err, 'date_of_birth') && <small className="bad-text">{fieldErr(err, 'date_of_birth')}</small>}</div>
              <div className="field"><label>Mobile</label>
                <VerifyBox type="mobile" on={!!me.verify_contacts} verified={!!me.mobile_verified} canVerify onDone={refresh}>
                  <input className="input" value={me.mobile} disabled />
                </VerifyBox></div>
            </div>
            <div className="field"><label>Gender</label>
              <div className="seg" role="radiogroup">{[['male', 'Male'], ['female', 'Female'], ['other', 'Other']].map(([k, l]) => <button key={k} type="button" role="radio" aria-checked={f.gender === k} className={f.gender === k ? 'on' : ''} onClick={() => set({ gender: k })}>{l}</button>)}</div>
            </div>
            <div className="field"><label>You are a</label>
              <div className="seg">{OCCUPATIONS.map((o) => <button key={o} type="button" className={f.occupation === o ? 'on' : ''} onClick={() => set({ occupation: o })}>{o}</button>)}</div>
            </div>
            <div className="form-grid">
              <div className="field"><label htmlFor="inst">{f.occupation === 'Student' || f.occupation === 'Teacher' ? 'College / university' : 'Organisation'}</label><input id="inst" className="input" value={f.institution} onChange={(e) => set({ institution: e.target.value })} /></div>
              {f.occupation === 'Student' && <>
                <div className="field"><label htmlFor="course">Course</label><input id="course" className="input" placeholder="B.Sc. Computers" value={f.course} onChange={(e) => set({ course: e.target.value })} /></div>
                <div className="field"><label htmlFor="yr">Year</label><input id="yr" className="input" placeholder="2nd year" maxLength={16} value={f.study_year} onChange={(e) => set({ study_year: e.target.value })} /></div>
              </>}
            </div>
            <div className="form-grid">
              <div className="field"><label htmlFor="ig">Instagram</label><input id="ig" className="input" placeholder="username or profile link" autoCapitalize="none" autoCorrect="off" value={f.instagram} onChange={(e) => set({ instagram: e.target.value })} />{fieldErr(err, 'instagram') ? <small className="bad-text">{fieldErr(err, 'instagram')}</small> : <small className="muted">Shown as a button on your profile.</small>}</div>
              <div className="field"><label htmlFor="fb">Facebook</label><input id="fb" className="input" placeholder="username or profile link" autoCapitalize="none" autoCorrect="off" value={f.facebook} onChange={(e) => set({ facebook: e.target.value })} />{fieldErr(err, 'facebook') && <small className="bad-text">{fieldErr(err, 'facebook')}</small>}</div>
            </div>
            <div className="field"><label htmlFor="bio">About you</label><textarea id="bio" className="input" style={{ minHeight: 90, paddingTop: 12 }} maxLength={500} value={f.bio} onChange={(e) => set({ bio: e.target.value })} /></div>
            <label className="public-switch">
              <input type="checkbox" checked={f.public_profile} onChange={(e) => set({ public_profile: e.target.checked })} />
              <span><b>Public profile</b><small className="muted">Anyone with the link can see your name, photo, district, bio and posts meant for all members – like Instagram. Your phone, email, college and date of birth are never shown. Turn off to show your profile only to people signed in.</small></span>
            </label>
          </Section>

          <Section id="area" title="Your area" sub={areaLocked ? 'Your area is set. To move to another area, your district office changes it.' : 'Choose your state and district so you see posts and events from your area.'}>
            <div className="form-grid">
              <div className="field"><label htmlFor="st">State (prant)</label>
                <select id="st" className="input" disabled={areaLocked} value={stateId} onChange={(e) => { setStateId(e.target.value ? Number(e.target.value) : ''); setDistrictId('') }}>
                  <option value="">Choose your state</option>
                  {states.data?.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
                </select>
              </div>
              <div className="field"><label htmlFor="di">District</label>
                <select id="di" className="input" disabled={areaLocked || !stateId || !districts} value={districtId} onChange={(e) => setDistrictId(e.target.value ? Number(e.target.value) : '')}>
                  <option value="">{!stateId ? 'Choose a state first' : !districts ? 'Loading…' : districts.length ? 'Choose your district' : 'No districts listed yet'}</option>
                  {districts?.map((d) => <option key={d.id} value={d.id}>{d.name}</option>)}
                </select>
                {fieldErr(err, 'org_unit_id') && <small className="bad-text">{fieldErr(err, 'org_unit_id')}</small>}
              </div>
            </div>
            {me.profile?.org_unit && <p className="muted" style={{ fontSize: 14 }}>Now: <b>{me.profile.org_unit.label}</b></p>}
          </Section>

          <Section title="Vibhags" sub="Areas of work you are part of. Join as many as you like.">
            {vibhags.data ? (
              <div className="chips">{vibhags.data.map((v) => {
                const on = vibs.includes(v.id)
                return <button key={v.id} type="button" className={`chip-btn ${on ? 'on' : ''}`} aria-pressed={on} title={v.description ?? undefined} onClick={() => setVibs(on ? vibs.filter((x) => x !== v.id) : [...vibs, v.id])}>{on && '✓ '}{v.name}</button>
              })}</div>
            ) : <Skeleton h={42} n={1} />}
          </Section>

          <div className="sticky-save">
            <button className="btn primary" disabled={busy === 'save'}>{busy === 'save' ? 'Saving…' : 'Save details'}</button>
            <Link to="/me" className="btn ghost">Back to Home</Link>
          </div>
        </form>

        <PasswordCard hasPassword={!!me.has_password} via={[me.google_linked ? 'Google' : null, me.apple_linked ? 'Apple' : null].filter(Boolean).join(' or ')} onDone={refresh} />
        <MembershipCard memberId={me.profile?.member_id ?? null} verified={!!me.profile?.verified} />
      </div>
    </div>
  )
}

function PasswordCard({ hasPassword, via, onDone }: { hasPassword: boolean; via: string; onDone: () => Promise<void> }) {
  const [cur, setCur] = useState('')
  const [pw, setPw] = useState('')
  const [pw2, setPw2] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [ok, setOk] = useState(false)
  const mismatch = pw2.length > 0 && pw !== pw2
  async function submit(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setErr(null); setOk(false)
    try {
      await api.put('/me/password', { current_password: hasPassword ? cur : undefined, password: pw, password_confirmation: pw2 })
      setCur(''); setPw(''); setPw2(''); setOk(true); await onDone()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  return (
    <form onSubmit={submit}>
      <Section title={hasPassword ? 'Change password' : 'Set a password'} sub={!hasPassword && via
        ? `You sign in with ${via}. Set a password to also sign in with your mobile number (or email) and password – same account, same details.`
        : 'Sign in with your mobile number and password – handy when SMS codes are slow.'}>
        {ok && <div className="notice">Password saved. You were signed out on your other devices.</div>}
        <ErrorBox error={err instanceof ApiError && err.fields ? null : err} />
        <div className="form-grid">
          {hasPassword && <div className="field"><label htmlFor="cp">Current password</label><input id="cp" className="input" type="password" autoComplete="current-password" required value={cur} onChange={(e) => setCur(e.target.value)} />{fieldErr(err, 'current_password') && <small className="bad-text">{fieldErr(err, 'current_password')}</small>}</div>}
          <div className="field"><label htmlFor="np">New password</label><input id="np" className="input" type="password" autoComplete="new-password" minLength={8} required value={pw} onChange={(e) => setPw(e.target.value)} /><small>At least 8 characters.</small></div>
          <div className="field"><label htmlFor="np2">Type it again</label><input id="np2" className="input" type="password" autoComplete="new-password" required value={pw2} onChange={(e) => setPw2(e.target.value)} />{mismatch && <small className="bad-text">The two passwords don't match.</small>}</div>
        </div>
        <div><button className="btn dark" disabled={busy || mismatch || pw.length < 8}>{busy ? 'Saving…' : hasPassword ? 'Change password' : 'Set password'}</button></div>
      </Section>
    </form>
  )
}

/** Everyone who signs up is a member. Admins give verified members the blue tick. */
function MembershipCard({ memberId, verified }: { memberId: string | null; verified: boolean }) {
  return (
    <Section title="ABVP membership" sub="Everyone who signs up is a member. After checking, an admin gives verified members the blue tick – it shows next to their name everywhere.">
      <div style={{ display: 'flex', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
        <span className={`status-pill ${verified ? 'info' : 'ok'}`}>{verified ? <>Verified member <Tick size={16} /></> : 'Member'}</span>
        {memberId && <span className="mono muted">{memberId}</span>}
      </div>
    </Section>
  )
}

/** @username with a live "available / taken" check, like Instagram. */
function UsernameField({ value, current, onChange, error }: { value: string; current: string; onChange: (v: string) => void; error?: string }) {
  const [state, setState] = useState<{ for: string; ok: boolean; msg?: string; suggestion?: string } | null>(null)
  useEffect(() => {
    const u = value.trim().toLowerCase().replace(/^@/, '')
    if (!u || u === current) return
    const t = setTimeout(() => {
      api.get<{ available: boolean; message?: string; suggestion?: string }>(`/me/username-check?u=${encodeURIComponent(u)}`)
        .then((r) => setState({ for: u, ok: r.data.available, msg: r.data.message, suggestion: r.data.suggestion }))
        .catch(() => setState(null))
    }, 400)
    return () => clearTimeout(t)
  }, [value, current])
  const u = value.trim().toLowerCase().replace(/^@/, '')
  const s = state && state.for === u && u !== current ? state : null
  return (
    <div className="field" style={{ gridColumn: '1 / -1', maxWidth: 420 }}>
      <label htmlFor="un">Username</label>
      <div className="input-at"><span aria-hidden="true">@</span>
        <input id="un" className="input" autoCapitalize="none" autoCorrect="off" spellCheck={false} maxLength={31} value={value}
          onChange={(e) => onChange(e.target.value.toLowerCase().replace(/\s+/g, '').replace(/^@/, ''))} />
      </div>
      <small className="muted" translate="no">abvpconnect.org/@{u || 'username'}</small>
      {s && (s.ok
        ? <small className="good-text">@{u} is available ✓</small>
        : <small className="bad-text">{s.msg}{s.suggestion && <> <button type="button" className="link-btn" onClick={() => onChange(s.suggestion!)}>Use @{s.suggestion}</button></>}</small>)}
      {error && !s && <small className="bad-text">{error}</small>}
    </div>
  )
}


/**
 * The mobile or email box with "Verify" beside it (Settings → Sign-in → "Verify mobile and email in
 * the profile"): a 6-digit code comes by SMS or email and is typed right below; then a green ✓.
 */
function VerifyBox({ type, on, verified, canVerify, hint, onDone, children }: {
  type: 'mobile' | 'email'; on: boolean; verified: boolean; canVerify: boolean; hint?: string
  onDone: () => Promise<unknown> | void; children: ReactNode
}) {
  const [sentTo, setSentTo] = useState<string | null>(null)
  const [code, setCode] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  if (!on) return <>{children}</>

  async function send() {
    setBusy(true); setErr(null)
    try { setSentTo((await api.post<{ to: string }>('/me/verify/send', { type })).data.to); setCode('') } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  async function confirm() {
    setBusy(true); setErr(null)
    try { await api.post('/me/verify/confirm', { type, code }); setSentTo(null); await onDone() } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <div style={{ display: 'grid', gap: 6 }}>
      <div className="verify-row">
        {children}
        {verified
          ? <span className="verified-tick" title={type === 'mobile' ? 'Mobile verified' : 'Email verified'}>✓ Verified</span>
          : <button type="button" className="btn small" disabled={busy || !canVerify} onClick={send}>{busy && !sentTo ? 'Sending…' : sentTo ? 'Resend' : 'Verify'}</button>}
      </div>
      {hint && !verified && <small className="muted">{hint}</small>}
      {sentTo && !verified && (
        <div className="verify-code">
          <small className="muted">Code sent to {sentTo}</small>
          <div className="verify-row">
            <input className="input otp" inputMode="numeric" autoComplete="one-time-code" maxLength={6} autoFocus placeholder="6-digit code" aria-label={`Code for your ${type}`}
              value={code} onChange={(e) => setCode(e.target.value.replace(/\D/g, ''))} onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); if (code.length === 6) confirm() } }} />
            <button type="button" className="btn primary small" disabled={busy || code.length !== 6} onClick={confirm}>{busy ? 'Checking…' : 'Confirm'}</button>
          </div>
        </div>
      )}
      <ErrorBox error={err} />
    </div>
  )
}
