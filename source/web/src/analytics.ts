import { useEffect, useState } from 'react'
import { api } from './api'

/**
 * Google Analytics 4. The Measurement ID is set in the admin panel (Settings → Website), so it can be
 * turned on or changed without rebuilding the site. Nothing loads until an ID is set.
 * No names, mobiles or emails are ever sent – only page views and what kind of action happened.
 */
type Gtag = (...args: unknown[]) => void
declare global { interface Window { dataLayer?: unknown[]; gtag?: Gtag } }

let id: string | null = null
const queue: [string, Record<string, unknown>][] = []

/** Live / maintenance / coming soon, set in the admin panel (Settings → Site status). */
export interface SiteStatus { mode: 'live' | 'maintenance' | 'coming_soon'; title: string | null; message: string | null; until: string | null; web: boolean; app: boolean }
let status: SiteStatus | null = null
const listeners = new Set<(s: SiteStatus | null) => void>()
export const getSiteStatus = () => status
export function onSiteStatus(f: (s: SiteStatus | null) => void) { listeners.add(f); return () => { listeners.delete(f) } }

/** Play Store / App Store links, set in the admin panel (Settings → App store links). */
export interface AppLinks { android: string | null; ios: string | null }
let apps: AppLinks = { android: null, ios: null }
const appListeners = new Set<(a: AppLinks) => void>()
export const getAppLinks = () => apps
export function onAppLinks(f: (a: AppLinks) => void) { appListeners.add(f); return () => { appListeners.delete(f) } }
/** The pinned message at the top of the site, set in the admin panel (Settings → Banner & status). */
export interface Announcement { id: string; text: string; link: string | null; link_label: string | null; level: 'info' | 'urgent' | 'good'; web: boolean }
let announcement: Announcement | null = null
const annListeners = new Set<(a: Announcement | null) => void>()
export const getAnnouncement = () => announcement
export function onAnnouncement(f: (a: Announcement | null) => void) { annListeners.add(f); return () => { annListeners.delete(f) } }
/** The logo uploaded in the admin panel (Settings → Logo & app icon); null = the built-in emblem. */
let logo: string | null = null
const logoListeners = new Set<(u: string | null) => void>()
export const getLogo = () => logo
export function onLogo(f: (u: string | null) => void) { logoListeners.add(f); return () => { logoListeners.delete(f) } }
/** Occasion theme (Admin → Settings → Banner & status): a festive banner on the home page. */
export interface Theme { id: string; preset: string; image_url: string; title: string; subtitle: string; link: string | null; link_label: string | null; top: string; bottom: string; ground?: string | null; garland_url?: string | null; web: boolean; live?: boolean }
let theme: Theme | null = null
const themeListeners = new Set<(t: Theme | null) => void>()
export const getTheme = () => theme
export function onTheme(f: (t: Theme | null) => void) { themeListeners.add(f); return () => { themeListeners.delete(f) } }
/** YouTube live stream from Admin → Settings → Website; null when off. */
export interface Live { title: string | null; url: string; video_id: string | null }
let live: Live | null = null
/** Kwikpic "Find my photos" group link from Admin → Settings → Website; null when off. */
export interface Photos { title: string | null; url: string }
let photos: Photos | null = null
const photosListeners = new Set<(p: Photos | null) => void>()
export const getPhotos = () => photos
export function onPhotos(f: (p: Photos | null) => void) { photosListeners.add(f); return () => { photosListeners.delete(f) } }
const liveListeners = new Set<(l: Live | null) => void>()
export const getLive = () => live
export function onLive(f: (l: Live | null) => void) { liveListeners.add(f); return () => { liveListeners.delete(f) } }
/** Parts admin can switch off (Settings → Website → Features). On until /site says otherwise. */
export interface Features { journey: boolean }
let features: Features = { journey: true }
const featureListeners = new Set<(f: Features) => void>()
export const getFeatures = () => features
export function onFeatures(f: (x: Features) => void) { featureListeners.add(f); return () => { featureListeners.delete(f) } }
/** React hook: the current feature switches, updated when /site loads. */
export function useFeatures(): Features {
  const [f, setF] = useState(features)
  useEffect(() => onFeatures(setF), [])
  return f
}
// Only real store addresses are ever shown (the server checks too).
const safe = (u: unknown, host: RegExp) => (typeof u === 'string' && host.test(u) ? u : null)

export async function initSite() {
  try {
    const r = await api.get<{ ga_id: string | null; google_verification: string | null; bing_verification: string | null; status?: SiteStatus; apps?: AppLinks; announcement?: Announcement | null; brand?: { logo_url: string | null }; live?: Live | null; photos?: Photos | null; theme?: Theme | null; features?: { journey?: boolean } }>('/site')
    const s = r.data
    announcement = s.announcement && s.announcement.web ? s.announcement : null
    annListeners.forEach((f) => f(announcement))
    logo = typeof s.brand?.logo_url === 'string' && /^https?:\/\//.test(s.brand.logo_url) ? s.brand.logo_url : null
    logoListeners.forEach((f) => f(logo))
    theme = s.theme && s.theme.live !== false && s.theme.web && /^https:\/\//.test(s.theme.image_url) ? s.theme : null
    themeListeners.forEach((f) => f(theme))
    live = s.live && typeof s.live.url === 'string' && /^https:\/\/([a-z]+\.)?(youtube\.com|youtu\.be)\//.test(s.live.url) ? s.live : null
    liveListeners.forEach((f) => f(live))
    photos = s.photos && typeof s.photos.url === 'string' && /^https:\/\/([a-z0-9-]+\.)*(kwikpic\.(in|com)|kwikpic[a-z0-9-]*\.app\.link)\//.test(s.photos.url) ? s.photos : null
    photosListeners.forEach((f) => f(photos))
    features = { journey: s.features?.journey !== false }
    featureListeners.forEach((f) => f(features))
    status = s.status ?? null
    listeners.forEach((f) => f(status))
    apps = { android: safe(s.apps?.android, /^https:\/\/play\.google\.com\//), ios: safe(s.apps?.ios, /^https:\/\/(apps|itunes)\.apple\.com\//) }
    appListeners.forEach((f) => f(apps))
    if (s.google_verification) addMeta('google-site-verification', s.google_verification)
    if (s.bing_verification) addMeta('msvalidate.01', s.bing_verification)
    if (s.ga_id && /^G-[A-Z0-9]+$/.test(s.ga_id)) start(s.ga_id)
  } catch { /* the site works without analytics */ }
}

function addMeta(name: string, content: string) {
  if (document.head.querySelector(`meta[name="${name}"]`)) return
  const m = document.createElement('meta'); m.name = name; m.content = content; document.head.appendChild(m)
}

function start(gaId: string) {
  id = gaId
  window.dataLayer = window.dataLayer || []
  // Google's tag needs the real `arguments` object, not an array.
  // eslint-disable-next-line prefer-rest-params
  window.gtag = function gtag() { window.dataLayer!.push(arguments) } as Gtag
  window.gtag('js', new Date())
  // Page views are sent by pageView() on every route change (this is a single-page site).
  window.gtag('config', gaId, { send_page_view: false })
  const s = document.createElement('script')
  s.async = true
  s.src = `https://www.googletagmanager.com/gtag/js?id=${encodeURIComponent(gaId)}`
  document.head.appendChild(s)
  pageView()
  queue.splice(0).forEach(([e, p]) => track(e, p))
}

let lastPath = ''
export function pageView() {
  const path = window.location.pathname + window.location.search
  if (!id || !window.gtag || path === lastPath) return
  lastPath = path
  // Small delay so the page has set its own title first.
  setTimeout(() => window.gtag?.('event', 'page_view', { page_location: window.location.href, page_path: path, page_title: document.title }), 50)
}

/** Key actions: sign_up, login, search, delegate_register, post_create, help_request, share. */
export function track(event: string, params: Record<string, unknown> = {}) {
  if (!id || !window.gtag) { if (queue.length < 20) queue.push([event, params]); return }
  window.gtag('event', event, params)
}
