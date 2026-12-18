import { AnimatePresence, motion } from 'framer-motion'
import { useCallback, useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { BLOCKED_EVENT, blockMember } from '../blocking'
import { Avatar, Icon, Tick, ago } from './ui'
import type { Video } from './PostMedia'
import { profilePath } from '../paths'
import { adClick, adFor, adSeen, loadAds, type AdConfig, type SponsoredAd } from '../ads'

export interface ReelPost {
  id: number
  body: string | null
  at: string
  likes: number
  views?: number
  comments: number
  liked: boolean
  is_mine: boolean
  following_author?: boolean
  share_url?: string
  videos?: Video[]
  author: { name: string; member_id: string | null; verified: boolean; place: string | null; photo_url: string | null }
}

const fileOf = (p: ReelPost) => p.videos?.find((v) => v.kind === 'file')?.url ?? null

/**
 * Community videos full screen, one at a time, like reels: scroll or swipe up for the next,
 * tap to pause, double-tap to like, sound on/off, comments, share, follow, report and block.
 */
export default function Reels({ start, onClose, onComments, onReport, onToast }: {
  start: ReelPost
  onClose: () => void
  onComments: (id: number) => void
  onReport: (p: ReelPost) => void
  onToast: (m: string) => void
}) {
  const [posts, setPosts] = useState<ReelPost[]>([start])
  const [next, setNext] = useState<number | null>(null)
  const [end, setEnd] = useState(false)
  const [at, setAt] = useState(0)
  const [muted, setMuted] = useState(false)
  const box = useRef<HTMLDivElement>(null)
  const loading = useRef(false)
  const [ads, setAds] = useState<AdConfig | null>(null)
  useEffect(() => { loadAds().then(setAds) }, [])

  // Reels with a sponsored video after every N (set in admin).
  type Item = { kind: 'post'; p: ReelPost } | { kind: 'ad'; ad: SponsoredAd; key: string; slot: number }
  const items: Item[] = []
  posts.forEach((p, i) => {
    items.push({ kind: 'post', p })
    if (ads?.enabled && (i + 1) % ads.reels_every === 0) {
      const slot = (i + 1) / ads.reels_every - 1
      const ad = adFor(ads, 'reels', slot)
      if (ad) items.push({ kind: 'ad', ad, key: `ad-${i}`, slot })
    }
  })

  const load = useCallback(async () => {
    if (loading.current || end) return
    loading.current = true
    try {
      const r = await api.get<ReelPost[]>(`/feed?videos=1${next ? `&before=${next}` : ''}`)
      setPosts((ps) => {
        const seen = new Set(ps.map((p) => p.id))
        return [...ps, ...r.data.filter((p) => !seen.has(p.id) && fileOf(p))]
      })
      const n = (r.meta.next_before as number | null) ?? null
      setNext(n); setEnd(n === null)
    } catch { /* keep what is here; scrolling on tries again */ } finally { loading.current = false }
  }, [next, end])

  useEffect(() => { load() }, []) // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => { if (at >= items.length - 2) load() }, [at, items.length, load])

  // Escape closes; arrow keys move between videos; the page behind does not scroll.
  useEffect(() => {
    const k = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
        e.preventDefault()
        const el = box.current
        if (el) el.scrollBy({ top: (e.key === 'ArrowDown' ? 1 : -1) * el.clientHeight, behavior: 'smooth' })
      }
    }
    window.addEventListener('keydown', k)
    const prev = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    return () => { window.removeEventListener('keydown', k); document.body.style.overflow = prev }
  }, [onClose])

  // After a block, that person's videos leave at once.
  useEffect(() => {
    const f = (e: Event) => {
      const id = (e as CustomEvent<string>).detail
      setPosts((ps) => {
        const left = ps.filter((p) => p.author.member_id !== id)
        if (left.length === 0) setTimeout(onClose)
        return left
      })
    }
    window.addEventListener(BLOCKED_EVENT, f)
    return () => window.removeEventListener(BLOCKED_EVENT, f)
  }, [onClose])

  const followed = (memberId: string) => setPosts((ps) => ps.map((p) => (p.author.member_id === memberId ? { ...p, following_author: true } : p)))
  const update = (id: number, f: (p: ReelPost) => ReelPost) => setPosts((ps) => ps.map((p) => (p.id === id ? f(p) : p)))

  return createPortal(
    <motion.div className="reels" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} role="dialog" aria-modal="true" aria-label="Videos">
      <div className="reels-top">
        <button className="reels-btn" onClick={onClose} aria-label="Close"><Icon name="back" size={22} /></button>
        <b>Reels</b>
        <button className="reels-btn" onClick={() => setMuted(!muted)} aria-label={muted ? 'Sound on' : 'Sound off'}>{muted ? <SoundOff /> : <SoundOn />}</button>
      </div>
      <div className="reels-strip" ref={box} onScroll={(e) => setAt(Math.round(e.currentTarget.scrollTop / e.currentTarget.clientHeight))}>
        {items.map((it, i) => it.kind === 'ad'
          ? <AdReel key={it.key} ad={it.ad} slot={it.slot} active={i === at} near={Math.abs(i - at) <= 1} muted={muted} />
          : <Reel key={it.p.id} p={it.p} active={i === at} near={Math.abs(i - at) <= 1} muted={muted} onFollowed={followed} onUpdate={update}
              onComments={() => onComments(it.p.id)} onReport={() => onReport(it.p)} onToast={onToast} />)}
        {end && posts.length > 1 && <div className="reels-end">You’re all caught up</div>}
      </div>
    </motion.div>,
    document.body,
  )
}

function Reel({ p, active, near, muted, onFollowed, onUpdate, onComments, onReport, onToast }: {
  p: ReelPost; active: boolean; near: boolean; muted: boolean
  onFollowed: (memberId: string) => void; onUpdate: (id: number, f: (p: ReelPost) => ReelPost) => void
  onComments: () => void; onReport: () => void; onToast: (m: string) => void
}) {
  const v = useRef<HTMLVideoElement>(null)
  const [paused, setPaused] = useState(false)
  const [heart, setHeart] = useState(0)
  const [more, setMore] = useState(false)
  const [full, setFull] = useState(false)
  const [progress, setProgress] = useState(0)
  const viewed = useRef(false)
  const url = fileOf(p)

  // Counted as a view once it has played for two seconds (each person once).
  function onTime(t: number) {
    if (viewed.current || !active || t < 2) return
    viewed.current = true
    api.post<{ views: number }>(`/posts/${p.id}/view`)
      .then((r) => onUpdate(p.id, (x) => ({ ...x, views: r.data.views })))
      .catch(() => {})
  }

  useEffect(() => {
    const el = v.current
    if (!el) return
    if (active && !paused) {
      el.play().catch(() => {
        // Browsers block sound until the person interacts: start muted instead.
        el.muted = true
        el.play().catch(() => {})
      })
    } else el.pause()
  }, [active, paused, url])
  useEffect(() => { if (v.current) v.current.muted = muted }, [muted])
  useEffect(() => { if (!active) { setPaused(false); setMore(false); if (v.current) v.current.currentTime = 0 } }, [active])

  async function like(on?: boolean) {
    if (on && p.liked) return
    const r = await api.post<{ liked: boolean; likes_count: number }>(`/posts/${p.id}/like`)
    onUpdate(p.id, (x) => ({ ...x, liked: r.data.liked, likes: r.data.likes_count }))
  }
  async function follow() {
    if (!p.author.member_id) return
    try {
      const r = await api.post<{ following: boolean }>(`/members/${encodeURIComponent(p.author.member_id)}/follow`)
      if (r.data.following) onFollowed(p.author.member_id)
    } catch { onToast('Could not follow. Try again.') }
  }
  async function share() {
    const link = p.share_url ?? `${window.location.origin}/community/post/${p.id}`
    try { if (navigator.share) { await navigator.share({ url: link }); return } } catch { return }
    try { await navigator.clipboard.writeText(link); onToast('Link copied – paste it anywhere.') } catch { onToast(link) }
  }
  async function block() {
    setMore(false)
    if (!p.author.member_id) return
    try { if (await blockMember(p.author.member_id, p.author.name)) onToast(`${p.author.name} is blocked.`) } catch { onToast('Could not block. Try again.') }
  }

  // One tap pauses or plays; a quick second tap likes instead.
  const lastTap = useRef(0)
  const tapTimer = useRef<number | undefined>(undefined)
  const tap = () => {
    const now = Date.now()
    if (now - lastTap.current < 300) {
      window.clearTimeout(tapTimer.current)
      lastTap.current = 0
      setHeart((h) => h + 1); like(true)
      return
    }
    lastTap.current = now
    tapTimer.current = window.setTimeout(() => setPaused((x) => !x), 300)
  }

  return (
    <section className="reel">
      {url && near
        ? <video ref={v} className="reel-video" src={url} loop playsInline preload={active ? 'auto' : 'metadata'} muted={muted}
            onTimeUpdate={(e) => { const el = e.currentTarget; setProgress(el.duration ? el.currentTime / el.duration : 0); onTime(el.currentTime) }} onClick={tap} />
        : <div className="reel-video" />}
      <AnimatePresence>
        {paused && <motion.span key="pause" className="reel-paused" initial={{ opacity: 0, scale: .8 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0 }}>▶</motion.span>}
        {heart > 0 && <motion.span key={heart} className="reel-heart" initial={{ opacity: 0, scale: .4 }} animate={{ opacity: [0, 1, 1, 0], scale: [.4, 1.2, 1, 1.1] }} transition={{ duration: .8 }} onAnimationComplete={() => setHeart(0)}>♥</motion.span>}
      </AnimatePresence>

      <div className="reel-info">
        <div className="reel-who">
          {p.author.member_id
            ? <Link to={profilePath(p.author)} className="reel-name"><Avatar name={p.author.name} src={p.author.photo_url} size={36} /><b>{p.author.name}{p.author.verified && <Tick size={15} />}</b></Link>
            : <span className="reel-name"><Avatar name={p.author.name} src={p.author.photo_url} size={36} /><b>{p.author.name}</b></span>}
          {!p.is_mine && p.author.member_id && !p.following_author && <button className="reel-follow" onClick={follow}>Follow</button>}
        </div>
        <small>{[p.author.place, ago(p.at)].filter(Boolean).join(' · ')}</small>
        {p.body && <p className={full ? 'full' : ''} onClick={() => setFull(!full)}>{p.body}</p>}
      </div>

      <div className="reel-side">
        <div className="reel-views" aria-label={`${p.views ?? 0} views`}>
          <svg width="28" height="28" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><path d="M1.5 12S5.5 4.5 12 4.5 22.5 12 22.5 12 18.5 19.5 12 19.5 1.5 12 1.5 12z" /><circle cx="12" cy="12" r="3.2" /></svg>
          <span>{compact(p.views ?? 0)}</span>
        </div>
        <button onClick={() => like()} aria-label={p.liked ? 'Unlike' : 'Like'} className={p.liked ? 'on' : ''}>
          <svg width="30" height="30" viewBox="0 0 24 24" fill={p.liked ? 'currentColor' : 'none'} stroke="currentColor" strokeWidth="2"><path d="M20.8 4.6a5.5 5.5 0 00-7.8 0L12 5.7l-1-1.1a5.5 5.5 0 00-7.8 7.8l1 1.1L12 21l7.8-7.5 1-1.1a5.5 5.5 0 000-7.8z" /></svg>
          <span>{p.likes}</span>
        </button>
        <button onClick={() => { v.current?.pause(); onComments() }} aria-label="Comments"><Icon name="reply" size={28} /><span>{p.comments}</span></button>
        <button onClick={share} aria-label="Share"><Icon name="send" size={28} /><span>Share</span></button>
        {!p.is_mine && (
          <div style={{ position: 'relative' }}>
            <button onClick={() => setMore(!more)} aria-label="More options" aria-expanded={more}><span style={{ fontSize: 26, lineHeight: 1 }}>⋯</span></button>
            <AnimatePresence>{more && (
              <motion.div className="pop reel-pop" initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }}>
                <button onClick={() => { setMore(false); v.current?.pause(); onReport() }}><Icon name="flag" size={16} /> Report video</button>
                {p.author.member_id && <button className="bad-text" onClick={block}><Icon name="close" size={16} /> Block {p.author.name}</button>}
              </motion.div>
            )}</AnimatePresence>
          </div>
        )}
      </div>
      <div className="reel-progress"><i style={{ width: `${progress * 100}%` }} /></div>
    </section>
  )
}

const SoundOn = () => <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2"><path d="M11 5L6 9H2v6h4l5 4V5z" /><path d="M15.5 8.5a5 5 0 010 7M19 5a10 10 0 010 14" /></svg>
const SoundOff = () => <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2"><path d="M11 5L6 9H2v6h4l5 4V5z" /><path d="M23 9l-6 6M17 9l6 6" /></svg>

/** 950, 1.2K, 3.4M – how Instagram writes view counts. */
function compact(n: number): string {
  const one = (v: number) => String(+v.toFixed(v < 10 ? 1 : 0))
  if (n >= 1_000_000) return `${one(n / 1_000_000)}M`
  if (n >= 1000) return `${one(n / 1000)}K`
  return String(n)
}


/** A sponsored video between reels: plays like a reel, marked "Sponsored", with its button. */
function AdReel({ ad, slot, active, near, muted }: { ad: SponsoredAd; slot: number; active: boolean; near: boolean; muted: boolean }) {
  const v = useRef<HTMLVideoElement>(null)
  useEffect(() => {
    const el = v.current
    if (!el) return
    if (active) { adSeen(ad, slot); el.play().catch(() => {}) } else { el.pause(); el.currentTime = 0 }
  }, [active, ad, slot])
  return (
    <section className="reel">
      {near && ad.media_url
        ? <video ref={v} className="reel-video" src={ad.media_url} loop playsInline preload={active ? 'auto' : 'metadata'} muted={muted} />
        : <div className="reel-video" />}
      <div className="reel-info">
        <div className="reel-who">
          <span className="reel-name"><span className="ad-av" style={{ width: 36, height: 36, fontSize: 15 }}>{ad.advertiser.slice(0, 1).toUpperCase()}</span><b>{ad.advertiser}</b></span>
        </div>
        <span className="reel-ad-tag">Sponsored</span>
        {ad.body && <p>{ad.body}</p>}
        {ad.link_url && <button className="reel-ad-cta" onClick={() => adClick(ad)}>{ad.cta_label || 'Learn more'} ›</button>}
      </div>
    </section>
  )
}
