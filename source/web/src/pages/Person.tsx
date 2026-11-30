import { motion } from 'framer-motion'
import { useEffect, useState } from 'react'
import { Link, Navigate, useNavigate, useParams } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import { Photos, Videos, type Video } from '../components/PostMedia'
import { Avatar, ErrorBox, Icon, Skeleton, Tick, ago, telHref, waHref } from '../components/ui'
import { useSeo } from '../seo'
import { useFetch } from '../useFetch'

interface Profile {
  member_id: string; full_name: string; verified: boolean; photo_url: string | null; org_unit: string | null
  bio: string | null; institution: string | null; course: string | null; mobile: string | null; email: string | null
  vibhags: string[]
  responsibilities: { id: number; title: string; is_current: boolean; org_unit: { name: string } | null }[]
  social: { posts: number; followers: number; following: number; is_following: boolean }
}
interface Post {
  id: number; body: string | null; photo_urls: string[]; videos?: Video[]; likes: number; comments: number; reposts: number
  at: string; repost_of?: { id: number; body: string | null; photo_urls: string[]; videos?: Video[]; author: { name: string } } | null
}

/** A member's profile page: who they are, their role, Follow / Call / WhatsApp, and their posts. */
export default function Person() {
  const { memberId = '' } = useParams()
  const { me, loading } = useAuth()
  const nav = useNavigate()
  const { data: p, error } = useFetch<Profile>(me ? `/members/${encodeURIComponent(memberId)}` : null)
  const [posts, setPosts] = useState<Post[] | null>(null)
  const [follow, setFollow] = useState<{ following: boolean; followers: number } | null>(null)
  const [busy, setBusy] = useState(false)
  const [photo, setPhoto] = useState<string | null>(null)
  useSeo({ title: p?.full_name ?? 'Member', description: 'Member profile on ABVP Connect.', noindex: true })

  useEffect(() => {
    if (!me) return
    let live = true
    api.get<Post[]>(`/members/${encodeURIComponent(memberId)}/posts`).then((r) => { if (live) setPosts(r.data) }).catch(() => { if (live) setPosts([]) })
    return () => { live = false }
  }, [memberId, me])

  if (!loading && !me) return <Navigate to={`/login?next=${encodeURIComponent(`/people/${memberId}`)}`} replace />
  if (error) return <div className="page wrap" style={{ maxWidth: 820 }}><ErrorBox error={error} /></div>
  if (!p) return <div className="page wrap" style={{ maxWidth: 820 }}><Skeleton h={220} n={2} /></div>

  const isMe = me?.profile?.member_id === p.member_id
  const following = follow?.following ?? p.social.is_following
  const followers = follow?.followers ?? p.social.followers
  const roles = p.responsibilities.filter((r) => r.is_current).map((r) => [r.title, r.org_unit?.name].filter(Boolean).join(' · '))

  async function toggleFollow() {
    setBusy(true)
    try { setFollow((await api.post<{ following: boolean; followers: number }>(`/members/${encodeURIComponent(p!.member_id)}/follow`)).data) } catch { /* ignore */ } finally { setBusy(false) }
  }

  return (
    <div className="page wrap person" style={{ maxWidth: 820 }}>
      <button className="btn ghost sm" onClick={() => (window.history.length > 1 ? nav(-1) : nav('/community'))} style={{ marginBottom: 12 }}><Icon name="back" size={16} /> Back</button>
      <motion.section className="card person-card" initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }}>
        <div className="person-top">
          <button className="photo-btn" onClick={() => p.photo_url && setPhoto(p.photo_url)} aria-label="Open photo" style={{ borderRadius: '50%' }}>
            <Avatar name={p.full_name} src={p.photo_url} size={104} />
          </button>
          <div style={{ minWidth: 0 }}>
            <h1>{p.full_name}{p.verified && <Tick size={24} />}</h1>
            <div className="mono muted">{p.member_id}</div>
            {p.org_unit && <div className="muted">{p.org_unit}</div>}
          </div>
        </div>
        {roles.length > 0 && <div className="person-chips">{roles.map((r) => <span key={r} className="pp-chip">{r}</span>)}</div>}
        {p.bio && <p className="pp-bio">{p.bio}</p>}
        <div className="pp-stats">
          <div><b>{p.social.posts}</b><span>Posts</span></div>
          <div><b>{followers}</b><span>Followers</span></div>
          <div><b>{p.social.following}</b><span>Following</span></div>
        </div>
        <div className="review pp-details">
          {p.institution && <div><span>College</span><b>{[p.institution, p.course].filter(Boolean).join(' · ')}</b></div>}
          {p.vibhags.length > 0 && <div><span>Vibhags</span><b>{p.vibhags.join(', ')}</b></div>}
          {p.mobile && <div><span>Mobile</span><b>{p.mobile}</b></div>}
          {p.email && <div><span>Email</span><b>{p.email}</b></div>}
        </div>
        <div className="pp-actions">
          {isMe ? <Link className="btn primary" to="/me/edit">Edit my profile</Link>
            : <button className={`btn ${following ? '' : 'primary'}`} disabled={busy} onClick={toggleFollow}>{following ? 'Following ✓' : 'Follow'}</button>}
          {p.mobile && !isMe && <a className="btn" href={telHref(p.mobile)} style={{ background: 'var(--ok)', color: '#fff' }}><Icon name="phone" size={16} /> Call</a>}
          {p.mobile && !isMe && <a className="btn" href={waHref(p.mobile)} target="_blank" rel="noreferrer" style={{ background: '#25D366', color: '#fff' }}><Icon name="chat" size={16} /> WhatsApp</a>}
        </div>
      </motion.section>

      <h2 style={{ fontSize: 22, fontWeight: 800, margin: '26px 0 12px' }}>Posts</h2>
      {!posts && <Skeleton h={120} n={2} />}
      {posts?.length === 0 && <p className="muted">No posts yet.</p>}
      <div style={{ display: 'grid', gap: 14 }}>
        {posts?.map((x, i) => {
          const s = x.repost_of ?? x
          return (
            <motion.article key={x.id} className="post clickable" initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: Math.min(i, 6) * .04 }}
              onClick={() => nav(`/community/post/${s.id}`)}>
              <span className="muted" style={{ fontSize: 13 }}>{x.repost_of ? `Reposted ${x.repost_of.author.name} · ` : ''}{ago(x.at)}</span>
              {x.body && <p style={{ margin: 0, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{x.body}</p>}
              {x.repost_of?.body && <p style={{ margin: 0, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{x.repost_of.body}</p>}
              <Photos urls={s.photo_urls} onOpen={setPhoto} />
              <Videos videos={s.videos} />
              <span className="muted" style={{ fontSize: 13.5, fontWeight: 700 }}>♥ {x.likes} · 💬 {x.comments} · 🔁 {x.reposts}</span>
            </motion.article>
          )
        })}
      </div>
      {photo && (
        <div className="scrim" onClick={() => setPhoto(null)} role="dialog" aria-label="Photo">
          <img src={photo} alt="" style={{ maxWidth: '94vw', maxHeight: '90vh', borderRadius: 14, margin: 'auto' }} />
        </div>
      )}
    </div>
  )
}
