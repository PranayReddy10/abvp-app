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
  paid?: boolean
  /** How many more times this person may see it today. */
  left_today?: number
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

/**
 * The ad for slot 0, 1, 2… in one place. Paid promotions come first (the server sends them first),
 * each ad goes round once, then again while the person still has views left today; when every ad
 * has used its daily limit the slot stays empty.
 */
export function adFor(cfg: AdConfig | null, where: 'feed' | 'reels', slot: number): SponsoredAd | null {
  if (!cfg?.enabled) return null
  const list = cfg.ads.filter((a) => a.placement === 'both' || a.placement === where).filter((a) => where === 'feed' || a.media_type === 'video')
  const queue: SponsoredAd[] = []
  for (let round = 0; round < 20; round++) {
    const more = list.filter((a) => (a.left_today ?? 20) > round)
    if (!more.length) break
    queue.push(...more)
  }
  return queue[slot] ?? null
}

const seen = new Set<string>()
/** Count a view once per slot per page load. */
export function adSeen(ad: SponsoredAd, slot = 0) {
  const key = `${ad.id}:${slot}`
  if (seen.has(key)) return
  seen.add(key)
  api.post(`/ads/${ad.id}/impression`).catch(() => {})
}

/** abvpconnect.org pages an ad can open, as the website's own pages. */
function sitePage(link: string): string | null {
  let u: URL
  try { u = new URL(link) } catch { return null }
  if (!['abvpconnect.org', 'www.abvpconnect.org', window.location.hostname].includes(u.hostname)) return null
  const p = u.pathname.replace(/\/$/, '') || '/'
  if (p === '/promote') {
    const kind = u.searchParams.get('kind')
    return kind ? `/promote?to=${encodeURIComponent(`/new?kind=${kind}`)}` : '/promote'
  }
  const map: Record<string, string> = { '/community/new': '/community#new', '/reels': '/community', '/live': '/', '/me/qr': '/me', '/notifications': '/me' }
  return map[p] ?? p + u.search
}

export function adClick(ad: SponsoredAd) {
  api.post(`/ads/${ad.id}/click`).catch(() => {})
  if (!ad.link_url) return
  const page = sitePage(ad.link_url)
  if (page) window.location.assign(page)
  else window.open(ad.link_url, '_blank', 'noopener')
}
