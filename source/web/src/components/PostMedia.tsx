import { useEffect, useRef, useState } from 'react'
import { Icon } from './ui'

export interface Video { kind: 'file' | 'youtube' | 'link'; url: string; youtube_id: string | null; thumb_url: string | null }

/** A post's photos (whole, never cropped; several swipe). */
/** `thumbs` are the small feed copies; tapping opens the full photo. */
export function Photos({ urls, thumbs, onOpen }: { urls: string[]; thumbs?: string[]; onOpen: (u: string) => void }) {
  const [at, setAt] = useState(0)
  const strip = useRef<HTMLDivElement>(null)
  if (!urls.length) return null
  const go = (i: number) => strip.current?.scrollTo({ left: i * strip.current.clientWidth, behavior: 'smooth' })
  // The whole photo, never cropped: a soft blurred copy fills the space around it.
  const slide = (u: string, i: number) => (
    <button key={u} className="pg-slide" onClick={(e) => { e.stopPropagation(); onOpen(u) }} aria-label={`Open photo ${i + 1}`}>
      <span className="pg-blur" style={{ backgroundImage: `url("${thumbs?.[i] || u}")` }} />
      <img src={thumbs?.[i] || u} alt="" loading="lazy" />
    </button>
  )
  if (urls.length === 1) return <div className="pg one">{slide(urls[0], 0)}</div>
  return (
    <div className="pg many" onClick={(e) => e.stopPropagation()}>
      <div className="pg-strip" ref={strip} onScroll={(e) => setAt(Math.round(e.currentTarget.scrollLeft / e.currentTarget.clientWidth))}>
        {urls.map(slide)}
      </div>
      <span className="pg-count">{at + 1}/{urls.length}</span>
      {at > 0 && <button className="pg-arrow l" aria-label="Previous photo" onClick={() => go(at - 1)}>‹</button>}
      {at < urls.length - 1 && <button className="pg-arrow r" aria-label="Next photo" onClick={() => go(at + 1)}>›</button>}
      <div className="pg-dots">{urls.map((_, i) => <i key={i} className={i === at ? 'on' : ''} />)}</div>
    </div>
  )
}

/** A post's video: the clip itself, YouTube (plays here on tap), or a link card. */
export function Videos({ videos, onReel }: { videos?: Video[]; onReel?: () => void }) {
  const [play, setPlay] = useState(false)
  const v = videos?.[0]
  if (!v) return null
  if (v.kind === 'file' && onReel) return <ReelPreview url={v.url} onOpen={onReel} />
  if (v.kind === 'file') return <video className="post-video" src={v.url} controls preload="metadata" playsInline onClick={(e) => e.stopPropagation()} />
  if (v.kind === 'youtube' && v.youtube_id) {
    return play
      ? <iframe className="post-video" src={`https://www.youtube-nocookie.com/embed/${v.youtube_id}?autoplay=1`} title="YouTube video" allow="autoplay; encrypted-media; picture-in-picture" allowFullScreen onClick={(e) => e.stopPropagation()} />
      : <button className="post-video yt" style={{ backgroundImage: `url(${v.thumb_url})` }} onClick={(e) => { e.stopPropagation(); setPlay(true) }} aria-label="Play video"><span className="play">▶</span><span className="yt-badge">YouTube</span></button>
  }
  return <a className="link-card" href={v.url} target="_blank" rel="noreferrer" onClick={(e) => e.stopPropagation()}><Icon name="ne" size={16} /> {v.url.replace(/^https?:\/\//, '').slice(0, 60)}</a>
}

/** A clip in the feed: plays silently while on screen; a tap opens it full screen as reels. */
function ReelPreview({ url, onOpen }: { url: string; onOpen: () => void }) {
  const v = useRef<HTMLVideoElement>(null)
  const [tall, setTall] = useState(false)
  useEffect(() => {
    const el = v.current
    if (!el || !('IntersectionObserver' in window)) return
    const io = new IntersectionObserver(([e]) => { if (e.isIntersecting && e.intersectionRatio > .6) el.play().catch(() => {}); else el.pause() }, { threshold: [0, .6, 1] })
    io.observe(el)
    return () => io.disconnect()
  }, [])
  return (
    <button className={`post-video reel-preview ${tall ? 'tall' : ''}`} onClick={(e) => { e.stopPropagation(); onOpen() }} aria-label="Play video full screen">
      <video ref={v} src={url} muted loop playsInline preload="metadata" onLoadedMetadata={(e) => setTall(e.currentTarget.videoHeight > e.currentTarget.videoWidth)} />
      <span className="reel-badge">▶ Reels</span>
      <span className="reel-mute" aria-hidden="true">
        <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2"><path d="M11 5L6 9H2v6h4l5 4V5z" /><path d="M23 9l-6 6M17 9l6 6" /></svg>
      </span>
    </button>
  )
}
