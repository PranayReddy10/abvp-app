import { useEffect, useRef, useState } from 'react'
import AnnouncementBar from './AnnouncementBar'
import { Link, Navigate, NavLink, Outlet, useLocation, useNavigate } from 'react-router-dom'
import { api, ApiError } from '../api'
import { nameOf, useAuth } from '../auth'
import SiteGate from './SiteGate'
import AppBadges, { AppBanner } from './AppBadges'
import type { GuideSummary, Me } from '../types'
import { useFetch } from '../useFetch'
import { Avatar, Icon } from './ui'
import { getLive, getPhotos, onLive, onPhotos, pageView, track, type Live, type Photos } from '../analytics'
import { LANGS, setLang, useLang, type Lang } from '../i18n'
import Logo from './Logo'
import { profilePath } from '../paths'

/** The next conference with a guide (public). */
// eslint-disable-next-line react-refresh/only-export-components
export function useConference() {
  const r = useFetch<GuideSummary[]>('/guide/events')
  return { conf: r.data?.[0] ?? null, loading: r.loading }
}

export function Brand() {
  // Signed in, the logo opens your own home (/me), not the public website.
  const { me } = useAuth()
  return (
    <Link to={me ? '/me' : '/'} className="brand" aria-label="ABVP Connect home">
      <span className="mark"><Logo size={38} /></span>
      ABVP Connect
    </Link>
  )
}

function Nav() {
  const { me, signOut } = useAuth()
  const { conf } = useConference()
  const { pathname } = useLocation()
  const [solid, setSolid] = useState(false)
  const [open, setOpen] = useState(false)
  const [live, setLive] = useState<Live | null>(getLive())
  useEffect(() => onLive(setLive), [])
  const [photos, setPhotos] = useState<Photos | null>(getPhotos())
  useEffect(() => onPhotos(setPhotos), [])
  const dark = pathname === '/' || pathname.startsWith('/guide')
  const form = pathname === '/login' || pathname === '/signup'
  useEffect(() => {
    const f = () => setSolid(window.scrollY > 24)
    f()
    window.addEventListener('scroll', f, { passive: true })
    return () => window.removeEventListener('scroll', f)
  }, [])
  useEffect(() => setOpen(false), [pathname])

  return (
    <header className={`nav ${solid || form ? 'solid' : ''} ${dark ? 'dark' : ''}`}>
      <div className="wrap">
        <Brand />
        <nav className={`nav-links ${open ? 'open' : ''}`} aria-label="Main">
          {me && <NavLink to="/me">Home</NavLink>}
          <NavLink to="/community">Community</NavLink>
          <NavLink to="/search">Explore</NavLink>
          <NavLink to="/events">Events</NavLink>
          {conf && <NavLink to={`/guide/${conf.event.id}`}>Guide</NavLink>}
          {conf && <NavLink to="/conference/team">Volunteer</NavLink>}
          {live && <a href={live.url} target="_blank" rel="noopener noreferrer" className="nav-live" title={live.title ?? 'Watch live on YouTube'}><i aria-hidden="true" />Live</a>}
          {conf && <NavLink to={`/support/${conf.event.id}`}>Help</NavLink>}
          {me?.sangathan && <NavLink to="/sangathan">Sangathan</NavLink>}
          {!me && <NavLink to="/app">Get the app</NavLink>}
          {me?.profile?.member_id && <NavLink to={profilePath(me.profile)} className="only-sm">My profile</NavLink>}
          {!me && <NavLink to="/login" className="only-sm">Sign in</NavLink>}
          {!me && <div className="only-sm menu-lang"><span>Language · भाषा · భాష</span><LangPicker light={false} /></div>}
          {me && <button type="button" className="only-sm nav-signout" onClick={signOut}>Sign out</button>}
        </nav>
        <div className="grow" />
        {/* Signed in: the top bar stays light – language and sign out live on Home and in the menu. */}
        {!me && <span className="top-lang"><LangPicker light={dark && !solid && !form} /></span>}
        <Link to="/search" className="icon-btn" aria-label="Search" title="Search" style={dark && !solid && !form ? { background: 'rgba(255,255,255,.16)', color: '#fff' } : undefined}><Icon name="search" size={18} /></Link>
        {photos && <a href={photos.url} target="_blank" rel="noopener noreferrer" className="icon-btn" aria-label="Photos" title={photos.title ?? 'Find my photos'} onClick={() => track('photos_open')} style={dark && !solid && !form ? { background: 'rgba(255,255,255,.16)', color: '#fff' } : undefined}><Icon name="image" size={18} /></a>}
        {me ? (
          <>
            {/* Like Instagram: my photo opens my profile and posts. */}
            <Link to={profilePath(me.profile)} title="My profile" className="btn sm hide-sm" style={dark && !solid ? { background: 'rgba(255,255,255,.16)', color: '#fff', boxShadow: 'none' } : undefined}>
              <Avatar name={nameOf(me) || '?'} src={me.profile?.photo_url} size={28} /> {nameOf(me).split(' ')[0] || 'Me'}
            </Link>
            {me.profile?.member_id && <Link to={profilePath(me.profile)} className="only-sm me-avatar" aria-label="My profile" title="My profile"><Avatar name={nameOf(me) || '?'} src={me.profile?.photo_url} size={36} /></Link>}
          </>
        ) : (
          <>
            <Link to="/login" className={`btn sm hide-sm ${dark && !solid && !form ? 'glass' : ''}`}>Sign in</Link>
            <Link to="/signup" className="btn sm primary">Sign up</Link>
          </>
        )}
        <button className="icon-btn menu-btn" onClick={() => setOpen(!open)} aria-label="Menu" aria-expanded={open}><Icon name={open ? 'close' : 'menu'} /></button>
      </div>
    </header>
  )
}

function Footer() {
  const { conf } = useConference()
  return (
    <footer>
      <div className="wrap">
        <div style={{ display: 'grid', gap: 10, maxWidth: 360 }}>
          <div className="brand" style={{ color: '#fff' }}><span className="mark"><Logo size={38} /></span>ABVP Connect</div>
          <p className="hi" style={{ fontSize: 17 }}>एक सदस्य · एक पहचान · हर कार्यक्रम</p>
          <p style={{ fontSize: 14 }}>The community app for ABVP karyakartas – posts, reels, Chhatra Shakti, Sangathan and events, in English, Hindi and Telugu.</p>
          <AppBadges where="footer" />
        </div>
        <div style={{ display: 'grid', gap: 8, fontSize: 15 }}>
          <b style={{ color: '#fff' }}>Explore</b>
          <Link to="/community">Community</Link>
          <Link to="/events">Events</Link>
          <Link to="/app">Get the app</Link>
          {conf && <Link to={`/guide/${conf.event.id}`}>Conference guide</Link>}
          {conf?.forms?.delegate && <Link to={`/conference/${conf.event.id}/register`}>Delegate form</Link>}
          {conf?.forms?.return && <Link to={`/guide/${conf.event.id}/return`}>Return travel form</Link>}
          <Link to="/conference/team">Volunteer</Link>
          {conf && <Link to={`/support/${conf.event.id}`}>Help and emergency</Link>}
          {conf?.event.helpline && <a href={`tel:${conf.event.helpline}`}>Helpline {conf.event.helpline}</a>}
        </div>
        <div style={{ display: 'grid', gap: 8, fontSize: 15 }}>
          <b style={{ color: '#fff' }}>Account</b>
          <Link to="/signup">Sign up</Link>
          <Link to="/login">Sign in</Link>
          <Link to="/me">Home</Link>
          <Link to="/events">Events</Link>
        </div>
        <div style={{ display: 'grid', gap: 8, fontSize: 15 }}>
          <b style={{ color: '#fff' }}>Legal</b>
          <Link to="/privacy">Privacy Policy</Link>
          <Link to="/terms">Terms of Use</Link>
          <Link to="/delete-account">Delete account</Link>
          <Link to="/child-safety">Child safety</Link>
        </div>
      </div>
      <div className="wrap" style={{ marginTop: 30, fontSize: 13, opacity: .6 }}>© {new Date().getFullYear()} Akhil Bharatiya Vidyarthi Parishad</div>
    </footer>
  )
}

export default function Layout() {
  const location = useLocation()
  useEffect(() => { window.scrollTo(0, 0) }, [location.pathname])
  useEffect(() => { pageView() }, [location.pathname, location.search])
  const bare = location.pathname === '/login' || location.pathname === '/signup'
  // Missing name, gender or area (for example after Google sign-up)? Ask once, before anything else.
  const { me } = useAuth()
  const free = ['/welcome', '/login', '/signup', '/privacy', '/terms', '/delete-account', '/child-safety'].includes(location.pathname)
  if (me?.missing?.length && !free) return <Navigate to={`/welcome?next=${encodeURIComponent(location.pathname + location.search)}`} replace />
  return (
    <SiteGate>
      {!bare && <AnnouncementBar />}
      {!bare && <AppBanner />}
      <Nav />
      {/* A CSS fade-in only: no exit animation to wait on, so a page can never be left blank
          (an interrupted exit – a redirect, a quick second tap, a paused tab – used to leave nothing on screen). */}
      <main key={location.pathname} className="page-in">
        <Outlet />
      </main>
      {!bare && <Footer />}
    </SiteGate>
  )
}

/** Google Identity Services button. On a new Google account it hands back a link token for sign-up. */
export function GoogleButton({ onNew }: { onNew: (d: { link_token: string; email: string; name: string | null }) => void }) {
  const box = useRef<HTMLDivElement>(null)
  const { signIn } = useAuth()
  const navigate = useNavigate()
  const [err, setErr] = useState<string | null>(null)
  const [note, setNote] = useState(false)
  // Google client ID: admin panel → Settings → Google sign-in (read from the server); the build value is the fallback.
  const [clientId, setClientId] = useState<string | undefined>(import.meta.env.VITE_GOOGLE_CLIENT_ID)
  useEffect(() => {
    api.get<{ google_web_client_id?: string | null }>('/auth/options').then((r) => { if (r.data.google_web_client_id) setClientId(r.data.google_web_client_id) }).catch(() => null)
  }, [])

  useEffect(() => {
    if (!clientId) return
    const onCredential = async ({ credential }: { credential: string }) => {
      setErr(null)
      try {
        const r = await api.post<{ linked: boolean; token?: string; user?: Me; link_token?: string; email?: string; name?: string | null }>('/auth/google', { id_token: credential, device_name: 'web' })
        if (r.data.linked && r.data.token && r.data.user) { signIn(r.data.token, r.data.user); track('login', { method: 'google' }); navigate('/me') }
        else if (r.data.link_token) onNew({ link_token: r.data.link_token, email: r.data.email ?? '', name: r.data.name ?? null })
      } catch (e) { setErr(e instanceof ApiError ? e.message : 'Google sign-in did not finish.') }
    }
    const render = () => {
      if (!window.google || !box.current) return
      window.google.accounts.id.initialize({ client_id: clientId, callback: onCredential })
      window.google.accounts.id.renderButton(box.current, { theme: 'outline', size: 'large', shape: 'pill', width: 360, text: 'continue_with' })
    }
    if (window.google) { render(); return }
    const s = document.createElement('script')
    s.src = 'https://accounts.google.com/gsi/client'
    s.async = true
    s.onload = render
    document.head.appendChild(s)
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [clientId])

  return (
    <div style={{ display: 'grid', gap: 10 }}>
      {clientId ? <div ref={box} style={{ display: 'grid', placeItems: 'center', minHeight: 44 }} /> : (
        <button type="button" className="btn block" onClick={() => setNote(true)}>
          <svg width="20" height="20" viewBox="0 0 48 48" aria-hidden="true"><path fill="#FFC107" d="M43.6 20.5H42V20H24v8h11.3C33.7 32.7 29.2 36 24 36c-6.6 0-12-5.4-12-12s5.4-12 12-12c3.1 0 5.8 1.2 7.9 3l5.7-5.7C34 6.1 29.3 4 24 4 12.9 4 4 12.9 4 24s8.9 20 20 20 20-8.9 20-20c0-1.3-.1-2.4-.4-3.5z" /><path fill="#FF3D00" d="M6.3 14.7l6.6 4.8C14.7 15.1 19 12 24 12c3.1 0 5.8 1.2 7.9 3l5.7-5.7C34 6.1 29.3 4 24 4 16.3 4 9.7 8.3 6.3 14.7z" /><path fill="#4CAF50" d="M24 44c5.2 0 9.9-2 13.4-5.2l-6.2-5.2C29.2 35.1 26.7 36 24 36c-5.2 0-9.6-3.3-11.3-7.9l-6.5 5C9.5 39.6 16.2 44 24 44z" /><path fill="#1976D2" d="M43.6 20.5H42V20H24v8h11.3c-.8 2.2-2.2 4.2-4.1 5.6l6.2 5.2C37 39.2 44 34 44 24c0-1.3-.1-2.4-.4-3.5z" /></svg>
          Continue with Google
        </button>
      )}
      {note && <div className="hint">Google sign-in is not switched on yet. Use your mobile number for now.</div>}
      {err && <div className="error">{err}</div>}
    </div>
  )
}

/** English / हिंदी / తెలుగు – remembered on this device. */
export function LangPicker({ light }: { light: boolean }) {
  const lang = useLang()
  return (
    <label className={`lang-pick ${light ? 'light' : ''}`} translate="no" title="Language · भाषा · భాష">
      <span className="sr-only">Language</span>
      <select value={lang} onChange={(e) => setLang(e.target.value as Lang)} aria-label="Language · भाषा · భాష">
        {LANGS.map((l) => <option key={l.code} value={l.code}>{l.label}</option>)}
      </select>
      <span aria-hidden="true">{LANGS.find((l) => l.code === lang)?.short}</span>
    </label>
  )
}
