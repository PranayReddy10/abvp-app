import { api } from './api'

export interface SponsoredAd {
  id: number
  advertiser: string
  body: string | null
  media_type: 'none' | 'image' | 'video'
  media_url: string | null
  link_url: string | null
  cta_label: string | null
  placement: 'feed' | 'reels' | 'both'
}
export interface AdConfig { enabled: boolean; feed_every: number; reels_every: number; ads: SponsoredAd[] }

let cached: Promise<AdConfig> | null = null
let at = 0

/** The ads and how often to show them; fetched once per few minutes. */
export function loadAds(): Promise<AdConfig> {
  if (!cached || Date.now() - at > 5 * 60_000) {
    at = Date.now()
    cached = api.get<AdConfig>('/ads').then((r) => r.data).catch(() => ({ enabled: false, feed_every: 5, reels_every: 4, ads: [] }))
  }
  return cached
}

/** Ads for one place, in turn: slot 0 → first ad, slot 1 → second… */
export function adFor(cfg: AdConfig | null, where: 'feed' | 'reels', slot: number): SponsoredAd | null {
  if (!cfg?.enabled) return null
  const list = cfg.ads.filter((a) => a.placement === 'both' || a.placement === where).filter((a) => where === 'feed' || a.media_type === 'video')
  return list.length ? list[slot % list.length] : null
}

const seen = new Set<number>()
/** Count a view once per page load. */
export function adSeen(ad: SponsoredAd) {
  if (seen.has(ad.id)) return
  seen.add(ad.id)
  api.post(`/ads/${ad.id}/impression`).catch(() => {})
}

export function adClick(ad: SponsoredAd) {
  api.post(`/ads/${ad.id}/click`).catch(() => {})
  if (ad.link_url) window.open(ad.link_url, '_blank', 'noopener')
}
