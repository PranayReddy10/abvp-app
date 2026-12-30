import { motion } from 'framer-motion'
import { Link, Navigate, useNavigate } from 'react-router-dom'
import { nameOf, useAuth } from '../auth'
import { LangPicker, useConference } from '../components/Layout'
import { MySeva } from './Team'
import MyVehicles from '../components/MyVehicles'
import { ConferenceNow, useConferenceNow } from '../components/ConferenceNow'
import { Avatar, Icon, Orbs, Skeleton, Tick, fmtDate, useCountdown } from '../components/ui'
import type { Delegate } from '../types'
import { useSeo } from '../seo'
import { useFetch } from '../useFetch'
import { useState } from 'react'
import { api } from '../api'
import { profilePath } from '../paths'

const THOUGHTS: [string, string][] = [
  ['Take up one idea. Make that one idea your life.', 'Swami Vivekananda'],
  ['Arise, awake, and stop not till the goal is reached.', 'Swami Vivekananda'],
  ['Knowledge, character, unity.', 'ABVP – Gyan, Sheel, Ekta'],
  ['The nation is built one student at a time.', 'ABVP'],
]

/** The timer until the first day; then which day, the session now and next; after it, a thank-you. */
function Count({ id, iso, ends }: { id: number; iso: string; ends: string }) {
  const { phase, data } = useConferenceNow(id, iso, ends)
  const c = useCountdown(iso)
  if (phase !== 'before') return <ConferenceNow eventId={id} data={data} phase={phase} />
  return (
    <div className="me-count">
      {[[c.d, 'Days'], [c.h, 'Hours'], [c.m, 'Minutes'], [c.s, 'Seconds']].map(([v, l]) => (
        <div key={l}><motion.b key={String(v)} initial={{ y: -6, opacity: 0 }} animate={{ y: 0, opacity: 1 }}>{String(v).padStart(2, '0')}</motion.b><span>{l}</span></div>
      ))}
    </div>
  )
}

/** Home (signed in): the same as Home in the app – who I am, the countdown, and Delegate and Volunteer. */
import { useFeatures } from '../analytics'
export default function Me() {
  useSeo({ title: 'Home', noindex: true })
  const { me, loading, signOut } = useAuth()
  const feat = useFeatures()
  const { conf } = useConference()
  const nav = useNavigate()
  const e = conf?.event
  const dele = useFetch<Delegate>(me && e ? `/events/${e.id}/delegate` : null)
  const seva = useFetch<{ places: unknown[] }>(me ? '/me/seva' : null)
  // The admin can set the thought for a date; otherwise one of ours, a new one each day.
  const today = useFetch<{ text: string; by: string | null } | null>('/thought-for-today')
  const promo = useFetch<{ promotions?: { enabled: boolean } }>(me ? '/ads' : null)
  const promoOn = !!promo.data?.promotions?.enabled
  const auto = THOUGHTS[new Date().getDate() % THOUGHTS.length]
  const thought: [string, string] = today.data?.text ? [today.data.text, today.data.by ?? ''] : auto
  if (!loading && !me) return <Navigate to="/login?next=/me" replace />
  if (!me) return <div className="page wrap"><Skeleton /></div>
  const name = nameOf(me)
  const verified = !!me.profile?.verified
  const registered = !!dele.data?.registration
  const team = (seva.data?.places.length ?? 0) > 0

  // Everyone opens the guide; the delegate form is asked for only at Accommodation and Transport.
  function openDelegate() {
    if (e) nav(`/guide/${e.id}`)
  }

  return (
    <div className="page wrap">
      <div className="banner me-head">
        <Orbs />
        <div className="me-who">
          <Avatar name={name || '?'} src={me.profile?.photo_url} size={76} />
          <div style={{ flex: 1, minWidth: 0 }}>
            <p style={{ opacity: .9 }}>Namaste 🙏</p>
            <h1 style={{ display: 'flex', alignItems: 'center', gap: 6, flexWrap: 'wrap' }}>{name || 'Welcome'}{verified && <Tick size={26} />}</h1>
            {me.profile?.username && <p style={{ fontWeight: 700, fontSize: 17 }} translate="no">@{me.profile.username}</p>}
            <p style={{ opacity: .85 }} className="mono">{me.profile?.member_id ?? me.mobile}</p>
            <div className="me-chips">
              {registered && <span><Icon name="ticket" size={14} /> Delegate</span>}
              {team && <span><Icon name="heart" size={14} /> Volunteer</span>}
              <span><Icon name="check" size={14} /> {verified ? 'Verified member' : 'Member'}</span>
              {me.mobile_verified && <span title="Signed in with a code on this mobile"><Icon name="phone" size={14} /> Mobile verified</span>}
            </div>
          </div>
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            {me.profile?.member_id && <Link to={profilePath(me.profile)} className="btn glass sm"><Icon name="user" size={16} /> My profile</Link>}
            <Link to="/me/edit" className="btn glass sm"><Icon name="edit" size={16} /> Edit profile</Link>
            {promoOn && <Link to="/promote" className="btn glass sm">📣 Promote</Link>}
          </div>
        </div>
      </div>

      {e && (
        <motion.div className="card me-conf" initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }}>
          <div style={{ flex: 1, minWidth: 240 }}>
            <h2>{e.title}</h2>
            <p className="muted">{fmtDate(e.starts_at)} – {fmtDate(e.ends_at)} · {e.venue}</p>
          </div>
          <Count id={e.id} iso={e.starts_at} ends={e.ends_at} />
        </motion.div>
      )}

      {me.completion && <Strength c={me.completion} />}

      <div className="me-tiles">
        {e && (
          <motion.button className="me-tile delegate" onClick={openDelegate} whileHover={{ y: -4 }} initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: .08 }}>
            <span className="ic"><Icon name="ticket" size={26} /></span>
            <b>Delegate</b>
            <span>{registered ? 'Registered ✓ · open guide' : 'Stay, transport, food, sessions and help'}</span>
          </motion.button>
        )}
        <motion.div initial={{ opacity: 0, y: 16 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: .14 }}>
          <Link to="/conference/team" className="me-tile volunteer">
            <span className="ic"><Icon name="heart" size={26} /></span>
            <b>Volunteer</b>
            <span>{team ? 'My team, ghats and departments' : 'Ghats, departments and people'}</span>
          </Link>
        </motion.div>
      </div>

      <div className="card me-thought">
        <span className="q">“</span>
        <div><small>Thought for the day</small><p>“{thought[0]}”</p>{thought[1] && <span className="muted">— {thought[1]}</span>}</div>
      </div>

      <MyVehicles />
      <MySeva />

      <div className="me-links">
        {e && <Link to={`/support/${e.id}`} className="card"><Icon name="support" /> <b>Help and emergency</b><Icon name="arrow" /></Link>}
        <Link to="/community" className="card"><Icon name="chat" /> <b>Community</b><Icon name="arrow" /></Link>
        <Link to="/events" className="card"><Icon name="calendar" /> <b>Events</b><Icon name="arrow" /></Link>
      </div>

      <h2 style={{ fontSize: 28, fontWeight: 800, margin: '40px 0 16px' }}>My details</h2>
      <div className="review" style={{ maxWidth: 640 }}>
        <div><span>Name</span><b>{name || '–'}{verified && <Tick />}</b></div>
        <div><span>Username</span><b translate="no">{me.profile?.username ? `@${me.profile.username}` : '–'}</b></div>
        <div><span>Member ID</span><b>{me.profile?.member_id ?? '–'}</b></div>
        <div><span>Mobile</span><b>{me.mobile}</b></div>
        <div><span>Email</span><b>{me.email ?? '–'}</b></div>
        <div><span>Area</span><b>{me.profile?.org_unit?.label || me.profile?.org_unit?.name || me.prant || '–'}</b></div>
        <div><span>College / organisation</span><b>{me.institution ?? '–'}</b></div>
        <div><span>Membership</span><b>{verified ? 'Verified member' : 'Member – an admin gives the blue tick after checking'}</b></div>
      </div>
      <Link to="/me/edit" className="btn primary" style={{ marginTop: 20, marginRight: 10 }}><Icon name="edit" size={18} /> Edit profile</Link>
      {feat.journey && <Link to="/me/journey" className="btn" style={{ marginTop: 20, marginRight: 10 }}><Icon name="fire" size={18} /> My ABVP journey</Link>}
      <Link to="/me/blocked" className="btn" style={{ marginTop: 20, marginRight: 10 }}><Icon name="close" size={18} /> Blocked members</Link>
      <Link to="/sangathan/requests" className="btn" style={{ marginTop: 20, marginRight: 10 }}><Icon name="users" size={18} /> Dayitva requests</Link>
      <EmailUpdatesSwitch />
      <div style={{ display: 'flex', gap: 12, alignItems: 'center', flexWrap: 'wrap', marginTop: 20 }}>
        <span className="muted" style={{ fontWeight: 600 }}>Language</span>
        <LangPicker light={false} />
        <div className="grow" />
        <button className="btn" onClick={signOut}><Icon name="logout" size={18} /> Sign out</button>
      </div>

    </div>
  )
}

/** "Email me updates": news and events by email. On for new sign-ups until the member switches it off. */
function EmailUpdatesSwitch() {
  const { me, refresh } = useAuth()
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState('')
  if (!me) return null
  const on = !!me.email_updates
  async function toggle() {
    setBusy(true); setErr('')
    try { await api.put('/me/email-updates', { on: !on }); await refresh() }
    catch (x) { setErr((x as { message?: string })?.message || 'Could not save. Try again.') }
    finally { setBusy(false) }
  }
  return (
    <div className="card email-switch">
      <div className="grow">
        <b>Email me updates</b>
        <p className="muted">{me.email
          ? <>News about events and the Rashtriya Adhiveshan, sent to {me.email}. You can unsubscribe at any time.</>
          : <>Add your email in <Link to="/me/edit">Edit profile</Link> to get news about events by email.</>}</p>
        {err && <p className="err-text" role="alert">{err}</p>}
      </div>
      <button type="button" role="switch" aria-checked={on} aria-label="Email me updates" className={`switch${on ? ' on' : ''}`} disabled={busy || (!me.email && !on)} onClick={toggle}><span /></button>
    </div>
  )
}

/** "Profile 70% complete" with a ring and the next things to add; opens Edit profile. */
function Strength({ c }: { c: NonNullable<import('../types').Me['completion']> }) {
  const done = c.percent >= 100
  const r = 24, len = 2 * Math.PI * r
  const color = done ? 'var(--ok, #1c7f55)' : c.percent >= 60 ? 'var(--saffron, #e3620c)' : '#9a6408'
  return (
    <Link to="/me/edit" className="card strength" aria-label={`Profile ${c.percent}% complete. Edit profile`}>
      <svg width="60" height="60" viewBox="0 0 60 60" aria-hidden="true">
        <circle cx="30" cy="30" r={r} fill="none" stroke="var(--line, #f1e1d2)" strokeWidth="6" />
        <motion.circle cx="30" cy="30" r={r} fill="none" stroke={color} strokeWidth="6" strokeLinecap="round"
          strokeDasharray={len} initial={{ strokeDashoffset: len }} animate={{ strokeDashoffset: len * (1 - c.percent / 100) }}
          transition={{ duration: .8, ease: 'easeOut' }} transform="rotate(-90 30 30)" />
        <text x="30" y="35" textAnchor="middle" fontSize="14" fontWeight="800" fill={color}>{done ? '✓' : `${c.percent}%`}</text>
      </svg>
      <div style={{ flex: 1, minWidth: 0 }}>
        <b>{done ? 'Profile complete' : `Profile ${c.percent}% complete`}</b>
        <p className="muted" style={{ margin: '2px 0 0' }}>{done ? 'Everything is filled in. Thank you!' : `Next: ${c.todo[0]?.label}`}</p>
        {c.todo.length > 1 && <div className="strength-chips">
          {c.todo.slice(1, 4).map((t) => <span key={t.key}>{t.label}</span>)}
          {c.todo.length > 4 && <span className="more">+{c.todo.length - 4}</span>}
        </div>}
      </div>
      {!done && <Icon name="arrow" size={20} />}
    </Link>
  )
}
