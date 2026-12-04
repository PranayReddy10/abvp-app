import { useEffect, useState } from 'react'
import { getAppLinks, onAppLinks, track, type AppLinks } from '../analytics'

export type Platform = 'android' | 'ios' | 'desktop'

/** Android phones get Google Play, iPhones and iPads the App Store, everything else both. */
export function platform(): Platform {
  const ua = navigator.userAgent
  if (/android/i.test(ua)) return 'android'
  // iPadOS reports itself as a Mac; a touch screen tells them apart.
  if (/iphone|ipad|ipod/i.test(ua) || (/macintosh/i.test(ua) && navigator.maxTouchPoints > 1)) return 'ios'
  return 'desktop'
}

export function useAppLinks(): AppLinks {
  const [a, setA] = useState(getAppLinks)
  useEffect(() => onAppLinks(setA), [])
  return a
}

/** The store buttons that fit this device; nothing when no matching link is set. */
export function useStoreLinks() {
  const a = useAppLinks()
  const p = platform()
  return {
    android: p !== 'ios' ? a.android : null,
    ios: p !== 'android' ? a.ios : null,
    platform: p,
  }
}

const PlayIcon = () => (
  <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden><path fill="#34A853" d="M3.6 1.8 13.4 12l-9.8 10.2c-.4-.2-.6-.6-.6-1.1V2.9c0-.5.2-.9.6-1.1Z" /><path fill="#FBBC04" d="m16.8 8.6-3.4 3.4 3.4 3.4 3.8-2.2c.9-.5.9-1.9 0-2.4l-3.8-2.2Z" /><path fill="#4285F4" d="M3.6 22.2 13.4 12l3.4 3.4L5 22.1c-.5.3-1 .3-1.4.1Z" /><path fill="#EA4335" d="M3.6 1.8c.4-.2.9-.2 1.4.1l11.8 6.7-3.4 3.4L3.6 1.8Z" /></svg>
)
const AppleIcon = () => (
  <svg viewBox="0 0 24 24" width="22" height="22" aria-hidden><path fill="currentColor" d="M16.4 12.6c0-2.6 2.1-3.8 2.2-3.9-1.2-1.8-3.1-2-3.8-2-1.6-.2-3.1.9-3.9.9-.8 0-2.1-.9-3.4-.9-1.7 0-3.3 1-4.2 2.6-1.8 3.1-.5 7.7 1.3 10.2.8 1.2 1.8 2.6 3.1 2.6 1.2 0 1.7-.8 3.2-.8s1.9.8 3.2.8c1.3 0 2.2-1.2 3-2.4.9-1.4 1.3-2.7 1.3-2.8-.1 0-2.6-1-2.6-4.1ZM14 4.9c.7-.8 1.1-1.9 1-3-1 0-2.1.6-2.8 1.4-.6.7-1.2 1.8-1 2.9 1.1.1 2.1-.5 2.8-1.3Z" /></svg>
)

/** "Get it on Google Play" / "Download on the App Store", depending on the device. */
export default function AppBadges({ where, className = '' }: { where: string; className?: string }) {
  const { android, ios } = useStoreLinks()
  if (!android && !ios) return null
  const open = (store: string) => () => track('app_store_click', { store, where })
  return (
    <div className={`store-badges ${className}`}>
      {android && (
        <a className="store-badge" href={android} target="_blank" rel="noopener noreferrer" onClick={open('play')} aria-label="Get ABVP Connect on Google Play">
          <PlayIcon /><span><small>GET IT ON</small><b>Google Play</b></span>
        </a>
      )}
      {ios && (
        <a className="store-badge" href={ios} target="_blank" rel="noopener noreferrer" onClick={open('app_store')} aria-label="Download ABVP Connect on the App Store">
          <AppleIcon /><span><small>Download on the</small><b>App Store</b></span>
        </a>
      )}
    </div>
  )
}

/** A slim bar on phones: "Get the ABVP Connect app". Closing hides it for two weeks. */
export function AppBanner() {
  const { android, ios, platform: p } = useStoreLinks()
  const [hidden, setHidden] = useState(() => {
    try { return Number(localStorage.getItem('abvp.appbanner') || 0) > Date.now() } catch { return false }
  })
  const link = p === 'android' ? android : p === 'ios' ? ios : null
  if (hidden || !link) return null
  const close = () => {
    setHidden(true)
    try { localStorage.setItem('abvp.appbanner', String(Date.now() + 14 * 864e5)) } catch { /* private mode */ }
  }
  return (
    <div className="app-banner" role="region" aria-label="Get the app">
      <button className="app-banner-x" onClick={close} aria-label="Close">×</button>
      <img src="/abvp-emblem.png" alt="" width={36} height={36} />
      <span><b>ABVP Connect app</b><small>{p === 'android' ? 'Free on Google Play' : 'Free on the App Store'}</small></span>
      <a className="btn sm primary" href={link} target="_blank" rel="noopener noreferrer" onClick={() => track('app_store_click', { store: p === 'android' ? 'play' : 'app_store', where: 'banner' })}>Get</a>
    </div>
  )
}
