import { motion } from 'framer-motion'
import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import { useFetch } from '../useFetch'
import { Avatar, ErrorBox, Icon, Skeleton, Tick, telHref, waHref } from './ui'
import { profilePath } from '../paths'

/** What we already know about the person (from search or the team list) before the profile loads. */
export interface PersonBasics {
  name: string
  member_id?: string | null
  verified?: boolean
  photo_url?: string | null
  role?: string | null
  team?: string | null
  ghat?: string | null
  mobile?: string | null
  place?: string | null
}

interface Profile {
  member_id: string; full_name: string; verified: boolean; photo_url: string | null; org_unit: string | null
  bio: string | null; institution: string | null; course: string | null; mobile: string | null; email: string | null
  vibhags: string[]
  responsibilities: { id: number; title: string; is_current: boolean; org_unit: { name: string } | null }[]
  social: { posts: number; followers: number; following: number; is_following: boolean }
}

/** A person's profile as a popup: who they are, their role, and Call / WhatsApp / Follow. */
export default function PersonPopup({ person, onClose }: { person: PersonBasics; onClose: () => void }) {
  const { me } = useAuth()
  const { data: p, error } = useFetch<Profile>(person.member_id ? `/members/${encodeURIComponent(person.member_id)}` : null)
  const [follow, setFollow] = useState<{ following: boolean; followers: number } | null>(null)
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    document.body.style.overflow = 'hidden'
    const k = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose() }
    window.addEventListener('keydown', k)
    return () => { document.body.style.overflow = ''; window.removeEventListener('keydown', k) }
  }, [onClose])

  const name = p?.full_name ?? person.name
  const verified = p?.verified ?? person.verified
  const mobile = p?.mobile ?? person.mobile ?? null
  const isMe = !!me?.profile?.member_id && me.profile.member_id === person.member_id
  const following = follow?.following ?? p?.social.is_following ?? false
  const followers = follow?.followers ?? p?.social.followers ?? 0
  const roles = (p?.responsibilities ?? []).filter((r) => r.is_current).map((r) => [r.title, r.org_unit?.name].filter(Boolean).join(' · '))
  const teamLine = [person.role, person.team, person.ghat].filter(Boolean).join(' · ')

  async function toggleFollow() {
    if (!person.member_id) return
    setBusy(true)
    try { setFollow((await api.post<{ following: boolean; followers: number }>(`/members/${encodeURIComponent(person.member_id)}/follow`)).data) } catch { /* ignore */ } finally { setBusy(false) }
  }

  return (
    <motion.div className="scrim" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onClick={onClose}>
      <motion.div className="modal pp" role="dialog" aria-modal="true" aria-label={name} onClick={(e) => e.stopPropagation()}
        initial={{ y: 30, opacity: 0, scale: .98 }} animate={{ y: 0, opacity: 1, scale: 1 }} exit={{ y: 30, opacity: 0 }}>
        <button className="icon-btn sm" style={{ position: 'absolute', right: 14, top: 14, zIndex: 2 }} onClick={onClose} aria-label="Close"><Icon name="close" size={18} /></button>
        <div className="pp-head">
          <Avatar name={name} src={p?.photo_url ?? person.photo_url} size={96} />
          <h2>{name}{verified && <Tick size={22} />}</h2>
          {person.member_id && <span className="mono muted">{person.member_id}</span>}
          {teamLine && <span className="pp-chip">{teamLine}</span>}
        </div>

        {person.member_id && !p && !error && <Skeleton h={60} n={2} />}
        {error ? <ErrorBox error={error} /> : null}

        {p && (
          <div className="pp-stats">
            <div><b>{p.social.posts}</b><span>Posts</span></div>
            <div><b>{followers}</b><span>Followers</span></div>
            <div><b>{p.social.following}</b><span>Following</span></div>
          </div>
        )}

        <div className="review pp-details">
          {(p?.org_unit || person.place) && <div><span>Area</span><b>{p?.org_unit ?? person.place}</b></div>}
          {roles.length > 0 && <div><span>Responsibility</span><b>{roles.join(', ')}</b></div>}
          {p?.institution && <div><span>College</span><b>{[p.institution, p.course].filter(Boolean).join(' · ')}</b></div>}
          {p?.vibhags.length ? <div><span>Vibhags</span><b>{p.vibhags.join(', ')}</b></div> : null}
          {mobile && <div><span>Mobile</span><b>{mobile}</b></div>}
          {p?.email && <div><span>Email</span><b>{p.email}</b></div>}
        </div>
        {p?.bio && <p className="pp-bio">{p.bio}</p>}
        {!person.member_id && <p className="muted" style={{ fontSize: 14 }}>Not on ABVP Connect yet – call or WhatsApp them directly.</p>}

        <div className="pp-actions">
          {mobile && <a className="btn" href={telHref(mobile)} style={{ background: 'var(--ok)', color: '#fff' }}><Icon name="phone" size={16} /> Call</a>}
          {mobile && <a className="btn" href={waHref(mobile)} target="_blank" rel="noreferrer" style={{ background: '#25D366', color: '#fff' }}><Icon name="chat" size={16} /> WhatsApp</a>}
          {p && !isMe && <button className={`btn ${following ? '' : 'primary'}`} disabled={busy} onClick={toggleFollow}>{following ? 'Following ✓' : 'Follow'}</button>}
          {person.member_id && <Link className="btn" to={profilePath(person)} onClick={onClose}>View profile</Link>}
        </div>
      </motion.div>
    </motion.div>
  )
}
