import { AnimatePresence, motion } from 'framer-motion'
import { useCallback, useEffect, useState } from 'react'
import { createPortal } from 'react-dom'
import { Link, useLocation, useNavigate, useParams } from 'react-router-dom'
import { api, ApiError } from '../api'
import { track } from '../analytics'
import { useAuth } from '../auth'
import { Photos, Videos, type Video } from '../components/PostMedia'
import { Avatar, Icon, Skeleton, Tick, ago, telHref, waHref } from '../components/ui'
import ProfileQr from '../components/ProfileQr'
import { useSeo } from '../seo'
import { blockMember, unblockMember } from '../blocking'
import { profilePath } from '../paths'
import { TagRequest } from '../components/PostPeople'
import { BookmarkIcon } from '../components/SavePost'

/** Same shape from the signed-in and the public API; contact details only come signed in. */
interface Profile {
  member_id: string; username?: string | null; promo_tag?: string | null; dayitva?: { title: string; title_hi?: string | null; area?: string | null }[]; full_name: string; verified: boolean; photo_url: string | null
  org_unit?: string | null; place?: string | null; bio: string | null
  institution?: string | null; course?: string | null; mobile?: string | null; email?: string | null
  vibhags?: string[]
  responsibilities?: { id: number; title: string; is_current: boolean; org_unit: { name: string } | null }[]
  roles?: string[]
  socials?: Socials
  journey_summary?: string | null
  social: { posts: number; followers: number; following: number; is_following?: boolean; is_blocked?: boolean }
}
interface PostLite { id: number; body: string | null; photo_urls: string[]; thumb_urls?: string[]; videos?: Video[] }
interface Post extends PostLite {
  likes: number; comments: number; reposts: number; at: string
  repost_of?: (PostLite & { author: { name: string } }) | null
  author?: { name: string }
}

/**
 * A member's profile, laid out like Instagram: photo, counts and bio on top, posts as a grid of
 * squares (or as a list). Anyone with the link can see a public profile; signing in adds Follow,
 * Call / WhatsApp and replies. Phone, email and other personal details never show signed out.
 */
export default function Person() {
  // /@username or /people/<ABVP member number>: both open the same profile.
  const { memberId: byNumber = '', handle = '' } = useParams()
  const memberId = handle.startsWith('@') ? handle : byNumber
  const { me, loading } = useAuth()
  const nav = useNavigate()
  const loc = useLocation()
  const signedIn = !!me
  const base = signedIn ? `/members/${encodeURIComponent(memberId)}` : `/public/members/${encodeURIComponent(memberId)}`
  const [p, setP] = useState<Profile | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [posts, setPosts] = useState<Post[] | null>(null)
  const [blocked, setBlocked] = useState<boolean | null>(null)
  const [more, setMore] = useState(false)
  const [next, setNext] = useState<number | null>(null)
  const [view, setView] = useState<'grid' | 'list' | 'tagged' | 'saved'>('grid')
  const [tagged, setTagged] = useState<Post[] | null>(null)
  const [saved, setSaved] = useState<Post[] | null>(null)
  const [savedNext, setSavedNext] = useState<number | null>(null)
  const [requests, setRequests] = useState<Post[]>([])
  const [qr, setQr] = useState(false)
  const [follow, setFollow] = useState<{ following: boolean; followers: number } | null>(null)
  const [busy, setBusy] = useState(false)
  const [photo, setPhoto] = useState<string | null>(null)
  const [toast, setToast] = useState('')
  const [list, setList] = useState<'followers' | 'following' | null>(null)

  useSeo({
    // Like Instagram: "Name (@username) · place".
    title: p ? `${p.full_name}${p.username ? ` (@${p.username})` : ''}${p.place || p.org_unit ? ` · ${p.place ?? p.org_unit}` : ''}` : 'Member',
    description: p ? `${p.social.followers} followers, ${p.social.following} following, ${p.social.posts} posts – see ${p.full_name}${p.username ? ` (@${p.username})` : ''} on ABVP Connect.${p.bio ? ' ' + p.bio.slice(0, 150) : ''}` : 'Member profile on ABVP Connect.',
    path: p ? profilePath(p) : loc.pathname,
    // Only a profile that turned out not to be public is kept out of search – never while loading.
    // Not public, or nothing on it yet (no posts, bio or role): keep it out of search so Google
    // never sees an "empty" page. It becomes indexable as soon as the member adds something.
    noindex: (!p && !!err) || (!!p && p.social.posts === 0 && !p.bio && (p.roles ?? p.responsibilities?.filter((r) => r.is_current) ?? []).length === 0),
  })

  const loadPosts = useCallback(async (before?: number) => {
    const r = await api.get<Post[]>(`${base}/posts${before ? `?before=${before}` : ''}`)
    setPosts((cur) => (before && cur ? [...cur, ...r.data] : r.data))
    setNext((r.meta.next_before as number | null) ?? null)
  }, [base])

  useEffect(() => {
    if (loading) return
    let live = true
    setP(null); setErr(null); setPosts(null); setFollow(null); setList(null); setTagged(null); setSaved(null); setRequests([])
    api.get<Profile>(base).then((r) => { if (live) setP(r.data) }).catch((x) => { if (live) setErr(x) })
    loadPosts().catch(() => { if (live) setPosts([]) })
    return () => { live = false }
  }, [base, loading, loadPosts])

  // Tagged posts load when that tab opens (signed-in only); on my own profile, also my tag requests.
  const isMine = !!me?.profile?.member_id && me.profile.member_id === p?.member_id
  useEffect(() => {
    if (view !== 'tagged' || tagged || !signedIn) return
    api.get<Post[]>(`${base}/tagged`).then((r) => setTagged(r.data)).catch(() => setTagged([]))
    if (isMine) api.get<Post[]>('/me/tag-requests').then((r) => setRequests(r.data)).catch(() => { /* ignore */ })
  }, [view, tagged, signedIn, base, isMine])

  // Saved posts: only on my own profile, and only I see them.
  const loadSaved = useCallback(async (before?: number) => {
    const r = await api.get<Post[]>(`/me/saved${before ? `?before=${before}` : ''}`)
    setSaved((cur) => (before && cur ? [...cur, ...r.data] : r.data))
    setSavedNext((r.meta.next_before as number | null) ?? null)
  }, [])
  useEffect(() => {
    if (view !== 'saved' || saved || !isMine) return
    loadSaved().catch(() => setSaved([]))
  }, [view, saved, isMine, loadSaved])

  // One address per profile: /people/ABVP-… moves to /@username once we know it.
  useEffect(() => {
    if (p?.username && decodeURIComponent(loc.pathname) !== `/@${p.username}`) nav(`/@${p.username}${loc.search}`, { replace: true })
  }, [p?.username, loc.pathname, loc.search, nav])

  useEffect(() => { if (!toast) return; const t = setTimeout(() => setToast(''), 2600); return () => clearTimeout(t) }, [toast])

  if (loading || (!p && !err)) return <div className="page wrap ig" style={{ maxWidth: 940 }}><Skeleton h={180} n={1} /><div className="ig-grid" style={{ marginTop: 18 }}>{Array.from({ length: 6 }, (_, i) => <div key={i} className="ig-tile skeleton" />)}</div></div>
  if (!p) {
    const notPublic = err instanceof ApiError && (err.code === 'NOT_PUBLIC' || err.status === 404)
    return (
      <div className="page wrap" style={{ maxWidth: 620, textAlign: 'center' }}>
        <div className="card" style={{ padding: 32, display: 'grid', gap: 14, justifyItems: 'center' }}>
          <Icon name="user" size={40} />
          <h1 style={{ fontSize: 24, margin: 0 }}>{notPublic && !signedIn ? 'This profile is for members' : 'Profile not found'}</h1>
          <p className="muted" style={{ margin: 0 }}>{notPublic && !signedIn ? 'Sign in to ABVP Connect to see this member and their posts.' : 'This member may have deleted their account.'}</p>
          {!signedIn && <Link className="btn primary" to={`/login?next=${encodeURIComponent(loc.pathname)}`}>Sign in</Link>}
        </div>
      </div>
    )
  }

  const isMe = me?.profile?.member_id === p.member_id
  const isBlocked = blocked ?? p.social.is_blocked ?? false
  const following = !isBlocked && (follow?.following ?? p.social.is_following ?? false)
  const followers = follow?.followers ?? p.social.followers
  const roles = p.roles ?? (p.responsibilities ?? []).filter((r) => r.is_current).map((r) => [r.title, r.org_unit?.name].filter(Boolean).join(', '))
  const place = p.place ?? p.org_unit
  const loginLink = `/login?next=${encodeURIComponent(loc.pathname)}`

  async function toggleFollow() {
    setBusy(true)
    try { setFollow((await api.post<{ following: boolean; followers: number }>(`/members/${encodeURIComponent(p!.member_id)}/follow`)).data) } catch { /* ignore */ } finally { setBusy(false) }
  }
  async function toggleBlock() {
    setMore(false)
    try {
      if (isBlocked) { await unblockMember(p!.member_id); setBlocked(false); setToast(`${p!.full_name} is unblocked`) }
      else if (await blockMember(p!.member_id, p!.full_name)) { setBlocked(true); setPosts([]); setToast(`${p!.full_name} is blocked`) }
    } catch { setToast('Could not change that. Try again.') }
  }
  async function shareProfile() {
    const url = `https://abvpconnect.org${profilePath(p)}`
    track('share', { content_type: 'profile' })
    try {
      if (navigator.share) { await navigator.share({ url }); return }
      await navigator.clipboard.writeText(url); setToast('Profile link copied')
    } catch { /* cancelled */ }
  }

  return (
    <div className="page wrap ig" style={{ maxWidth: 940 }}>
      <motion.header className="ig-head" initial={{ opacity: 0, y: 12 }} animate={{ opacity: 1, y: 0 }}>
        <button className="ig-avatar" onClick={() => p.photo_url && setPhoto(p.photo_url)} aria-label="Open profile photo">
          <Avatar name={p.full_name} src={p.photo_url} size={150} />
        </button>
        <div className="ig-info">
          <div className="ig-name">
            <h1>{p.full_name}{p.verified && <Tick size={22} />}</h1>
            <div className="ig-actions">
              {isMe && <Link className="btn sm" to="/me/edit">Edit profile</Link>}
              {signedIn && !isMe && (isBlocked
                ? <button className="btn sm" onClick={toggleBlock}>Unblock</button>
                : <button className={`btn sm ${following ? '' : 'primary'}`} disabled={busy} onClick={toggleFollow}>{following ? 'Following ✓' : 'Follow'}</button>)}
              {!signedIn && <Link className="btn sm primary" to={loginLink}>Follow</Link>}
              {signedIn && !isMe && p.mobile && <a className="btn sm" href={telHref(p.mobile)} aria-label={`Call ${p.full_name}`}><Icon name="phone" size={16} /></a>}
              {signedIn && !isMe && p.mobile && <a className="btn sm" href={waHref(p.mobile)} target="_blank" rel="noreferrer" aria-label="WhatsApp"><Icon name="chat" size={16} /></a>}
              <button className="btn sm" onClick={() => setQr(true)} aria-label="QR code" title="My QR code"><Icon name="qr" size={18} /></button>
              <button className="btn sm" onClick={shareProfile} aria-label="Share profile"><Icon name="send" size={16} /></button>
              {signedIn && !isMe && (
                <div style={{ position: 'relative' }}>
                  <button className="btn sm" aria-label="More options" aria-expanded={more} onClick={() => setMore(!more)}>⋯</button>
                  <AnimatePresence>{more && (
                    <motion.div className="pop" initial={{ opacity: 0, y: -6 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }} onMouseLeave={() => setMore(false)}>
                      <button className={isBlocked ? '' : 'bad-text'} onClick={toggleBlock}><Icon name="close" size={16} /> {isBlocked ? `Unblock ${p.full_name}` : `Block ${p.full_name}`}</button>
                    </motion.div>
                  )}</AnimatePresence>
                </div>
              )}
            </div>
          </div>
          <ul className="ig-stats">
            <li><b>{p.social.posts}</b> {p.social.posts === 1 ? 'post' : 'posts'}</li>
            <li><button className="ig-stat" onClick={() => (signedIn ? setList('followers') : nav(loginLink))}><b>{followers}</b> followers</button></li>
            <li><button className="ig-stat" onClick={() => (signedIn ? setList('following') : nav(loginLink))}><b>{p.social.following}</b> following</button></li>
          </ul>
          <div className="ig-bio">
            {p.username && <span className="ig-handle" translate="no">@{p.username}</span>}
            {p.promo_tag && <span className="promo-tag">{p.promo_tag}</span>}
            {(p.dayitva?.length ?? 0) > 0 && (
              <div className="dayitva-tags">{p.dayitva!.map((d, i) => (
                <span key={i} className="dayitva-tag"><Icon name="users" size={13} /> {(document.documentElement.lang === 'hi' && d.title_hi) || d.title}{d.area ? ` · ${d.area}` : ''}</span>
              ))}</div>
            )}
            <span className="mono muted">{p.member_id}</span>
            {place && <span className="muted"><Icon name="pin" size={14} /> {place}</span>}
            {roles.length > 0 && <div className="ig-roles">{roles.map((r) => <span key={r}>{r}</span>)}</div>}
            {p.journey_summary && <span className="ig-journey"><Icon name="fire" size={14} /> {p.journey_summary}</span>}
            {p.bio && <p>{p.bio}</p>}
            <SocialButtons s={p.socials} />
            {signedIn && (p.institution || (p.vibhags?.length ?? 0) > 0 || p.email) && (
              <div className="ig-more muted">
                {p.institution && <span>🎓 {[p.institution, p.course].filter(Boolean).join(' · ')}</span>}
                {p.vibhags && p.vibhags.length > 0 && <span>✦ {p.vibhags.join(', ')}</span>}
                {p.email && <span>✉ {p.email}</span>}
              </div>
            )}
          </div>
        </div>
      </motion.header>

      {!signedIn && (
        <div className="ig-join">
          <span>You’re seeing the public profile. <b>Sign in</b> to follow {p.full_name.split(' ')[0]}, reply to posts and join the ABVP community.</span>
          <Link className="btn primary sm" to={loginLink}>Sign in</Link>
        </div>
      )}

      <div className="ig-tabs" role="tablist">
        <button role="tab" aria-selected={view === 'grid'} className={view === 'grid' ? 'on' : ''} onClick={() => setView('grid')}><Icon name="image" size={16} /> Posts</button>
        <button role="tab" aria-selected={view === 'list'} className={view === 'list' ? 'on' : ''} onClick={() => setView('list')}><Icon name="menu" size={16} /> List</button>
        {signedIn && <button role="tab" aria-selected={view === 'tagged'} className={view === 'tagged' ? 'on' : ''} onClick={() => setView('tagged')}><Icon name="user" size={16} /> Tagged</button>}
        {isMe && <button role="tab" aria-selected={view === 'saved'} className={view === 'saved' ? 'on' : ''} onClick={() => setView('saved')}><BookmarkIcon size={16} /> Saved</button>}
      </div>

      {view === 'tagged' && requests.length > 0 && (
        <div style={{ display: 'grid', gap: 10, maxWidth: 640, margin: '0 auto 16px' }}>
          <h3 style={{ fontSize: 16, fontWeight: 800 }}>Tag requests ({requests.length})</h3>
          {requests.map((x) => (
            <article key={x.id} className="post" style={{ gap: 8 }}>
              {x.body && <p translate="no" style={{ margin: 0, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{x.body}</p>}
              <Photos urls={x.photo_urls} thumbs={x.thumb_urls} onOpen={setPhoto} />
              <TagRequest postId={x.id} author={x.author?.name ?? ''} onDone={(ok) => {
                setRequests((cur) => cur.filter((y) => y.id !== x.id))
                if (ok) setTagged((cur) => [x, ...(cur ?? [])])
              }} />
            </article>
          ))}
        </div>
      )}
      {view === 'tagged' && !tagged && <div className="ig-grid">{Array.from({ length: 3 }, (_, i) => <div key={i} className="ig-tile skeleton" />)}</div>}
      {view === 'tagged' && tagged?.length === 0 && <p className="muted" style={{ textAlign: 'center', padding: 40 }}>No tagged posts yet.</p>}
      {view === 'tagged' && tagged && tagged.length > 0 && (
        <div className="ig-grid">
          {tagged.map((x, i) => <Tile key={x.id} x={x} i={i} onOpen={() => nav(`/community/post/${x.id}`)} />)}
        </div>
      )}

      {view === 'saved' && <p className="muted" style={{ textAlign: 'center', fontSize: 13, margin: '0 0 12px' }}>Only you can see what you've saved.</p>}
      {view === 'saved' && !saved && <div className="ig-grid">{Array.from({ length: 3 }, (_, i) => <div key={i} className="ig-tile skeleton" />)}</div>}
      {view === 'saved' && saved?.length === 0 && <p className="muted" style={{ textAlign: 'center', padding: 40 }}>No saved posts yet. Tap the bookmark on any post to save it here.</p>}
      {view === 'saved' && saved && saved.length > 0 && (
        <div className="ig-grid">
          {saved.map((x, i) => <Tile key={x.id} x={x} i={i} onOpen={() => nav(`/community/post/${x.id}`)} />)}
        </div>
      )}
      {view === 'saved' && savedNext && <div style={{ textAlign: 'center', marginTop: 18 }}><button className="btn" onClick={() => loadSaved(savedNext)}>Show more</button></div>}

      {(view === 'grid' || view === 'list') && !posts && <div className="ig-grid">{Array.from({ length: 6 }, (_, i) => <div key={i} className="ig-tile skeleton" />)}</div>}
      {(view === 'grid' || view === 'list') && posts?.length === 0 && <p className="muted" style={{ textAlign: 'center', padding: 40 }}>No posts yet.</p>}

      {posts && view === 'grid' && (
        <div className="ig-grid">
          {posts.map((x, i) => <Tile key={x.id} x={x} i={i} onOpen={() => nav(`/community/post/${(x.repost_of && !x.body ? x.repost_of.id : x.id)}`)} />)}
        </div>
      )}
      {posts && view === 'list' && (
        <div style={{ display: 'grid', gap: 14, maxWidth: 640, margin: '0 auto' }}>
          {posts.map((x) => {
            const s = x.repost_of && !x.body ? x.repost_of : x
            return (
              <article key={x.id} className="post clickable" onClick={() => nav(`/community/post/${s.id}`)}>
                <span className="muted" style={{ fontSize: 13 }}>{x.repost_of && !x.body ? `Reposted ${x.repost_of.author.name} · ` : ''}{ago(x.at)}</span>
                {s.body && <p translate="no" style={{ margin: 0, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{s.body}</p>}
                <Photos urls={s.photo_urls} thumbs={s.thumb_urls} onOpen={setPhoto} />
                <Videos videos={s.videos} />
                <span className="muted" style={{ fontSize: 13.5, fontWeight: 700 }}>♥ {x.likes} · 💬 {x.comments}</span>
              </article>
            )
          })}
        </div>
      )}
      {next && (view === 'grid' || view === 'list') && <div style={{ textAlign: 'center', marginTop: 18 }}><button className="btn" onClick={() => loadPosts(next)}>Show more</button></div>}

      {createPortal(<AnimatePresence>{qr && <ProfileQr key="qr" url={`https://abvpconnect.org${profilePath(p)}`} name={p.full_name} handle={p.username ?? null} photo={p.photo_url} verified={p.verified} onClose={() => setQr(false)} />}</AnimatePresence>, document.body)}
      {createPortal(
        <AnimatePresence>
          {photo && (
            <motion.div className="scrim" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onClick={() => setPhoto(null)} role="dialog" aria-label="Photo">
              <img src={photo} alt="" style={{ maxWidth: '94vw', maxHeight: '90vh', borderRadius: 16 }} />
            </motion.div>
          )}
        </AnimatePresence>, document.body)}
      {toast && <div className="toast" role="status">{toast}</div>}
      {list && createPortal(<PeopleList memberId={p.member_id} list={list} name={p.full_name} onClose={() => setList(null)} />, document.body)}
    </div>
  )
}

/** One square in the grid: the first photo, the video thumbnail, or the text itself. */
function Tile({ x, i, onOpen }: { x: Post; i: number; onOpen: () => void }) {
  const s = x.repost_of && !x.body ? x.repost_of : x
  const img = s.thumb_urls?.[0] ?? s.photo_urls[0] ?? s.videos?.find((v) => v.thumb_url)?.thumb_url ?? null
  const isVideo = (s.videos?.length ?? 0) > 0
  return (
    <motion.button className="ig-tile" onClick={onOpen} initial={{ opacity: 0, scale: .96 }} animate={{ opacity: 1, scale: 1 }} transition={{ delay: Math.min(i, 12) * .03 }}
      aria-label={s.body ? s.body.slice(0, 80) : 'Open post'}>
      {img ? <img src={img} alt="" loading="lazy" />
        : isVideo ? <span className="ig-text vid">▶</span>
          : <span className="ig-text">{(s.body ?? '').slice(0, 140)}</span>}
      {s.photo_urls.length > 1 && <span className="ig-badge" aria-hidden>⧉</span>}
      {isVideo && img && <span className="ig-badge" aria-hidden>▶</span>}
      {x.repost_of && !x.body && <span className="ig-badge l" aria-hidden><Icon name="repeat" size={14} /></span>}
      <span className="ig-hover"><span>♥ {x.likes}</span><span>💬 {x.comments}</span></span>
    </motion.button>
  )
}

interface PersonRow { member_id: string; name: string; verified: boolean; place: string | null; photo_url: string | null; is_me: boolean; is_following: boolean }

/** Followers or following of a member, like Instagram's list: tap a person to open them, follow back from here. */
function PeopleList({ memberId, list, name, onClose }: { memberId: string; list: 'followers' | 'following'; name: string; onClose: () => void }) {
  const [rows, setRows] = useState<PersonRow[] | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [q, setQ] = useState('')
  useEffect(() => {
    api.get<PersonRow[]>(`/members/${encodeURIComponent(memberId)}/${list}`).then((r) => setRows(r.data)).catch(setErr)
    const k = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose() }
    window.addEventListener('keydown', k)
    document.body.style.overflow = 'hidden'
    return () => { window.removeEventListener('keydown', k); document.body.style.overflow = '' }
  }, [memberId, list, onClose])
  async function toggle(r: PersonRow) {
    try {
      const res = await api.post<{ following: boolean }>(`/members/${encodeURIComponent(r.member_id)}/follow`)
      setRows((cur) => cur?.map((x) => (x.member_id === r.member_id ? { ...x, is_following: res.data.following } : x)) ?? null)
    } catch { /* ignore */ }
  }
  const shown = (rows ?? []).filter((r) => !q || r.name.toLowerCase().includes(q.toLowerCase()))
  return (
    <div className="scrim" onClick={onClose}>
      <div className="modal people-modal" role="dialog" aria-modal="true" aria-label={`${name} – ${list}`} onClick={(e) => e.stopPropagation()}>
        <div className="people-head">
          <b>{list === 'followers' ? 'Followers' : 'Following'}</b>
          <button className="icon-btn sm" onClick={onClose} aria-label="Close"><Icon name="close" size={18} /></button>
        </div>
        {(rows?.length ?? 0) > 6 && <input className="input" placeholder="Search" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Search people" style={{ height: 42, marginBottom: 8 }} />}
        {err ? <p className="muted">Could not load the list.</p> : !rows ? <Skeleton h={56} n={4} /> : rows.length === 0 ? (
          <p className="muted" style={{ textAlign: 'center', padding: 24 }}>{list === 'followers' ? 'No followers yet.' : 'Not following anyone yet.'}</p>
        ) : (
          <div className="people-rows">
            {shown.map((r) => (
              <div key={r.member_id} className="people-row">
                <Link to={profilePath(r)} onClick={onClose} className="people-who">
                  <Avatar name={r.name} src={r.photo_url} size={44} />
                  <span><b>{r.name}{r.verified && <Tick size={15} />}</b><small className="muted">{[r.member_id, r.place].filter(Boolean).join(' · ')}</small></span>
                </Link>
                {!r.is_me && <button className={`btn sm ${r.is_following ? '' : 'primary'}`} onClick={() => toggle(r)}>{r.is_following ? 'Following' : 'Follow'}</button>}
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  )
}

export interface Socials { instagram: { handle: string; url: string } | null; facebook: { handle: string; url: string } | null }

/** Instagram and Facebook as buttons under the bio, like on an Instagram profile. */
export function SocialButtons({ s }: { s?: Socials | null }) {
  if (!s || (!s.instagram && !s.facebook)) return null
  return (
    <div className="social-btns">
      {s.instagram && (
        <a className="social-btn ig" href={s.instagram.url} target="_blank" rel="noopener noreferrer me" aria-label={`Instagram: @${s.instagram.handle}`}>
          <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="5" /><circle cx="12" cy="12" r="4" /><circle cx="17.5" cy="6.5" r="1" fill="currentColor" stroke="none" /></svg>
          <span>@{s.instagram.handle}</span>
        </a>
      )}
      {s.facebook && (
        <a className="social-btn fb" href={s.facebook.url} target="_blank" rel="noopener noreferrer me" aria-label={`Facebook: ${s.facebook.handle}`}>
          <svg width="13" height="13" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M14 8.5V6.8c0-.8.5-1 .9-1H17V2.1L14.1 2C10.9 2 10.2 4.4 10.2 6v2.5H8v3.8h2.2V22H14v-9.7h2.9l.4-3.8H14z" /></svg>
          <span>{s.facebook.handle}</span>
        </a>
      )}
    </div>
  )
}
