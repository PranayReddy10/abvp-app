import { useEffect, useRef } from 'react'
import type { SponsoredAd } from '../ads'
import { adClick, adSeen } from '../ads'

/** A sponsored post in the Community feed: same look as a post, marked "Sponsored". */
export function AdCard({ ad, slot = 0 }: { ad: SponsoredAd; slot?: number }) {
  const el = useRef<HTMLElement>(null)
  useEffect(() => {
    const node = el.current
    if (!node || !('IntersectionObserver' in window)) return
    const o = new IntersectionObserver(([e]) => { if (e.isIntersecting && e.intersectionRatio >= 0.5) { adSeen(ad, slot); o.disconnect() } }, { threshold: 0.5 })
    o.observe(node)
    return () => o.disconnect()
  }, [ad, slot])

  return (
    <article ref={el} className="post ad-post">
      <div className="who">
        <span className="ad-av" aria-hidden>{ad.advertiser.slice(0, 1).toUpperCase()}</span>
        <div style={{ minWidth: 0 }}>
          <b>{ad.advertiser}</b>
          <div className="muted" style={{ fontSize: 13.5 }}>Sponsored</div>
        </div>
      </div>
      {ad.body && <p style={{ fontSize: 16, lineHeight: 1.6, whiteSpace: 'pre-line', overflowWrap: 'anywhere' }}>{ad.body}</p>}
      {ad.media_type === 'image' && ad.media_url && <img className="ad-media" src={ad.media_url} alt="" loading="lazy" onClick={() => ad.link_url && adClick(ad)} />}
      {ad.media_type === 'video' && ad.media_url && <video className="ad-media" src={ad.media_url} controls muted playsInline preload="metadata" />}
      {ad.link_url && <button className="ad-cta" onClick={() => adClick(ad)}>{ad.cta_label || 'Learn more'} <span aria-hidden>›</span></button>}
    </article>
  )
}
