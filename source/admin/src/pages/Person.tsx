import { useState } from 'react'
import { JourneyCard, type Journey } from '../components/JourneyCard'
import { deletePost } from '../api'
import { AccountCard } from './Members'
import PersonConference, { useConference } from '../components/PersonConference'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { VerifiedBadge } from '../components/icons'
import { Avatar, Empty, ErrorBox, Skeleton } from '../components/ui'
import { fmtDate, fmtNum, fmtTime } from '../format'
import type { Profile } from '../types'
import SocialLinks from '../components/SocialLinks'
import { useFetch } from '../useFetch'

interface Detail {
  user_id: number; name: string | null; mobile: string; email: string | null; prant: string | null; occupation: string | null
  gender: string | null; institution: string | null; status: string; has_password: boolean; google_linked: boolean
  signed_up_at: string | null; last_login_at: string | null; profile: Profile | null
  roles: { label: string; org_unit: string }[]; events: { title: string; starts_at: string | null; kind: string; status: string }[]
  posts: number; followers?: number; following?: number; likes_received?: number; verified?: boolean
}
interface PostRow {
  id: number; body: string | null; is_repost: boolean; audience: string; photo_urls: string[]
  videos: { kind: string; url: string; thumb_url: string | null }[]
  likes: number; comments: number; reposts: number; reports: number
  status: 'live' | 'pending' | 'rejected' | 'hidden' | 'review'; hidden_reason: string | null; share_url: string; at: string
}
interface PersonRow { user_id: number; name: string; member_id: string | null; username?: string | null; place: string | null; verified: boolean; photo_url: string | null; since: string | null }

const STATUS: Record<PostRow['status'], [string, string]> = {
  live: ['Live', 'ok'], pending: ['Waiting approval', 'warn'], rejected: ['Not approved', 'bad'], hidden: ['Hidden', 'bad'], review: ['Hidden after reports', 'warn'],
}

/** One person's full profile for admins: who they are, what they posted, who follows them. */
export default function Person() {
  const { id } = useParams()
  const nav = useNavigate()
  const [tab, setTab] = useState<'posts' | 'followers' | 'following'>('posts')
  const [view, setView] = useState<'profile' | 'conference' | 'community'>(() => (['conference', 'community'].includes(window.location.hash.slice(1)) ? window.location.hash.slice(1) as 'conference' | 'community' : 'profile'))
  const conf = useConference(id)
  const go = (v: typeof view) => { setView(v); window.history.replaceState(null, '', v === 'profile' ? window.location.pathname : `#${v}`) }
  const { data: d, error, reload } = useFetch<Detail>(`/admin/accounts/${id}`)
  const list = useFetch<PostRow[] | PersonRow[]>(`/admin/accounts/${id}/social?tab=${tab}`)
  const [delErr, setDelErr] = useState<unknown>(null)
  async function remove(postId: number) {
    setDelErr(null)
    try { if (await deletePost(postId)) { list.reload(); reload() } } catch (e) { setDelErr(e) }
  }

  if (error) return <main className="content"><ErrorBox error={error} /><Link to="/members" className="btn small">← Members</Link></main>
  if (!d) return <main className="content"><section className="card"><Skeleton rows={6} /></section></main>
  const p = d.profile
  const name = d.name ?? 'No name yet'
  const tel = d.mobile.replace(/\s/g, '')

  return (
    <main className="content person-page">
      <div className="toolbar" style={{ marginBottom: 12 }}>
        <button className="btn small" onClick={() => (window.history.length > 1 ? nav(-1) : nav('/members'))}>← Back</button>
      </div>

      <section className="card person-head">
        <Avatar name={name} src={p?.photo_url} size={96} />
        <div style={{ minWidth: 0, flex: 1 }}>
          <h1 className="name-badge" style={{ margin: 0 }}>{name}{d.verified && <VerifiedBadge size={22} />}</h1>
          <div className="muted mono">{p?.username && <a href={`https://abvpconnect.org/@${p.username}`} target="_blank" rel="noreferrer" style={{ fontWeight: 700, marginRight: 8 }}>@{p.username}</a>}{p?.member_id ?? 'No member ID'}</div>
          <div className="toolbar" style={{ marginTop: 8 }}>
            {d.status === 'suspended' ? <span className="pill bad">Blocked</span> : <span className="pill ok">Active</span>}
            {d.roles.map((r) => <span key={r.label + r.org_unit} className="pill info">{r.label}, {r.org_unit}</span>)}
          </div>
          {(p?.socials?.instagram || p?.socials?.facebook) && <div style={{ marginTop: 10 }}><SocialLinks s={p?.socials} /></div>}
          {p?.bio && <p style={{ margin: '10px 0 0', maxWidth: '70ch' }}>{p.bio}</p>}
        </div>
        <div className="person-actions">
          <a className="btn" href={`tel:${tel}`}>📞 Call</a>
          <a className="btn" href={`https://wa.me/${tel.replace(/\D/g, '')}`} target="_blank" rel="noreferrer">💬 WhatsApp</a>
        </div>
      </section>

      <PersonSummary conf={conf.data} roles={d.roles} events={d.events} onOpen={go} />
      <JourneyCard j={(p as { journey?: Journey | null } | null)?.journey} />

      <div className="chips person-tabs" role="tablist" aria-label="Sections">
        {([['profile', '👤 Profile'], ['conference', '🎪 Conference'], ['community', '💬 Community']] as const).map(([k, l]) => (
          <button key={k} role="tab" aria-selected={view === k} className={`chip ${view === k ? 'on' : ''}`} onClick={() => go(k)}>{l}</button>
        ))}
      </div>

      {view === 'conference' && <PersonConference userId={d.user_id} conf={conf} onChanged={reload} />}

      {view === 'profile' && <AccountCard key={d.user_id} id={d.user_id} embedded onChanged={() => { reload(); conf.reload() }} onClose={() => nav('/members')} />}

      {view === 'community' && <>
      <section className="person-stats">
        <button className={`card ${tab === 'posts' ? 'on' : ''}`} onClick={() => setTab('posts')}><b>{fmtNum(d.posts)}</b><span>Posts</span></button>
        <button className={`card ${tab === 'followers' ? 'on' : ''}`} onClick={() => setTab('followers')}><b>{fmtNum(d.followers ?? 0)}</b><span>Followers</span></button>
        <button className={`card ${tab === 'following' ? 'on' : ''}`} onClick={() => setTab('following')}><b>{fmtNum(d.following ?? 0)}</b><span>Following</span></button>
        <div className="card"><b>{fmtNum(d.likes_received ?? 0)}</b><span>Likes received</span></div>
      </section>

      <div>
        <section className="card">
          <div className="chips" role="tablist" style={{ marginBottom: 12 }}>
            {(['posts', 'followers', 'following'] as const).map((t) => (
              <button key={t} role="tab" aria-selected={tab === t} className={`chip ${tab === t ? 'on' : ''}`} onClick={() => setTab(t)}>
                {t === 'posts' ? 'Posts' : t === 'followers' ? 'Followers' : 'Following'}
              </button>
            ))}
          </div>
          <ErrorBox error={list.error ?? delErr} />
          {!list.data && !list.error && <Skeleton rows={4} />}
          {list.data?.length === 0 && <Empty>{tab === 'posts' ? 'No posts yet.' : tab === 'followers' ? 'No followers yet.' : 'Not following anyone yet.'}</Empty>}
          {tab === 'posts' && (list.data as PostRow[] | null)?.map((x) => (
            <article key={x.id} className="person-post">
              <div className="toolbar" style={{ justifyContent: 'space-between' }}>
                <span className="muted" style={{ fontSize: 12.5 }}>{fmtTime(x.at)}{x.is_repost ? ' · Repost' : ''}</span>
                <span className={`pill ${STATUS[x.status][1]}`}>{STATUS[x.status][0]}</span>
              </div>
              {x.body && <p className="mod-body">{x.body}</p>}
              {x.photo_urls.length > 0 && <div className="photos">{x.photo_urls.map((u, i) => <a key={i} href={u} target="_blank" rel="noreferrer"><img src={u} alt={`Photo ${i + 1}`} /></a>)}</div>}
              {x.videos.map((v, i) => v.kind === 'file'
                ? <video key={i} className="mod-video" src={v.url} controls preload="metadata" />
                : <a key={i} className="link-card" href={v.url} target="_blank" rel="noreferrer">{v.thumb_url ? <img src={v.thumb_url} alt="" /> : <span className="link-ic">🔗</span>}<span><b>Video link</b><small>{v.url}</small></span></a>)}
              {x.hidden_reason && x.status !== 'live' && <p className="muted" style={{ fontSize: 13, margin: '6px 0 0' }}>Reason: {x.hidden_reason}</p>}
              <div className="toolbar" style={{ justifyContent: 'space-between', marginTop: 6 }}>
                <span className="muted" style={{ fontSize: 12.5 }}>♥ {fmtNum(x.likes)} · 💬 {fmtNum(x.comments)} · 🔁 {fmtNum(x.reposts)}{x.reports > 0 ? ` · ⚑ ${x.reports} reports` : ''}</span>
                <button className="btn small danger" onClick={() => remove(x.id)}>🗑 Delete</button>
              </div>
            </article>
          ))}
          {tab !== 'posts' && (list.data as PersonRow[] | null)?.map((u) => (
            <Link key={u.user_id} to={`/people/${u.user_id}`} className="person-row">
              <Avatar name={u.name} src={u.photo_url} size={40} />
              <span style={{ flex: 1, minWidth: 0 }}>
                <b className="name-badge">{u.name}{u.verified && <VerifiedBadge />}</b>
                <span className="muted" style={{ display: 'block', fontSize: 12.5 }}>{[u.username ? `@${u.username}` : null, u.member_id, u.place, u.since ? `since ${fmtDate(u.since)}` : null].filter(Boolean).join(' · ')}</span>
              </span>
              <span aria-hidden>›</span>
            </Link>
          ))}
        </section>
      </div>
      </>}
    </main>
  )
}

/**
 * Everything about the person at a glance, each part a link: responsibilities, events,
 * delegate status, stay, pickup and volunteer teams.
 */
function PersonSummary({ conf, roles, events, onOpen }: {
  conf: import('../components/PersonConference').Conf | null
  roles: { label: string; org_unit: string }[]
  events: { title: string; starts_at: string | null; kind: string; status: string }[]
  onOpen: (v: 'profile' | 'conference' | 'community') => void
}) {
  const r = conf?.registration
  const t = conf?.travel
  const tiles: [string, string, string, () => void][] = []
  if (conf) {
    tiles.push(['🎫', 'Delegate', r ? (r.on_list ? (r.checked_in_at ? 'Arrived' : 'On the list') : 'Off the list') : 'Not registered', () => onOpen('conference')])
    tiles.push(['🛏', 'Stay', conf.stay ? `${conf.stay.place} · ${conf.stay.room}` : t?.needs_stay ? 'Needs a bed' : '–', () => onOpen('conference')])
    tiles.push(['🚐', 'Pickup', t?.pickup_status === 'picked_up' ? 'Picked up' : t?.pickup_by ? `By ${t.pickup_by.name}` : t?.vehicle ? t.vehicle.name : t?.needs_pickup ? 'Needs pickup' : '–', () => onOpen('conference')])
    if (conf.teams.length || conf.pickup_duties.length) tiles.push(['🙌', 'Volunteer', [conf.teams.map((x) => x.name).join(', '), conf.pickup_duties.length ? `picks up ${conf.pickup_duties.length}` : ''].filter(Boolean).join(' · '), () => onOpen('conference')])
  }
  return (
    <section className="person-summary">
      {tiles.map(([ic, k, v, f]) => (
        <button key={k} className="card ps-tile" onClick={f}><span className="ps-ic" aria-hidden>{ic}</span><span><small>{k}</small><b>{v}</b></span></button>
      ))}
      {roles.length > 0 && <div className="card ps-tile"><span className="ps-ic" aria-hidden>🏷</span><span><small>Responsibilities</small><b>{roles.map((x) => `${x.label}, ${x.org_unit}`).join(' · ')}</b></span></div>}
      {events.length > 0 && <Link to="/events" className="card ps-tile"><span className="ps-ic" aria-hidden>📅</span><span><small>Events</small><b>{events.slice(0, 3).map((e) => e.title).join(' · ')}{events.length > 3 ? ` +${events.length - 3}` : ''}</b></span></Link>}
    </section>
  )
}
