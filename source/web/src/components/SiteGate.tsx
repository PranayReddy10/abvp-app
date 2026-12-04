import { useEffect, useState, type ReactNode } from 'react'
import { Link, useLocation } from 'react-router-dom'
import { getSiteStatus, onSiteStatus, type SiteStatus } from '../analytics'
import { useAuth } from '../auth'
import { Icon, Orbs } from './ui'

/**
 * Maintenance or Coming soon, set in Admin → Settings → Site status. Everyone sees a full page;
 * admins still use the site (with a banner), and sign-in stays open so they can get in.
 */
export default function SiteGate({ children }: { children: ReactNode }) {
  const [s, setS] = useState<SiteStatus | null>(getSiteStatus())
  const { me } = useAuth()
  const { pathname } = useLocation()
  useEffect(() => onSiteStatus(setS), [])
  const closed = !!s && s.mode !== 'live' && s.web
  if (!closed) return <>{children}</>
  const admin = (me?.permissions ?? []).includes('admin.access')
  if (admin) {
    return (
      <>
        <div className="site-banner">{s.mode === 'maintenance' ? '🛠 Maintenance mode' : '🚀 Coming soon mode'} is on – only admins can see the site. Change it in Admin → Settings → Site status.</div>
        {children}
      </>
    )
  }
  // Sign-in (and the legal pages) stay reachable, so admins can get in and links keep working.
  if (['/login', '/privacy', '/terms', '/delete-account', '/child-safety'].includes(pathname)) return <>{children}</>
  return <ClosedPage s={s} />
}

function ClosedPage({ s }: { s: SiteStatus }) {
  const soon = s.mode === 'coming_soon'
  const [now, setNow] = useState(() => Date.now())
  useEffect(() => { const t = setInterval(() => setNow(Date.now()), 1000); return () => clearInterval(t) }, [])
  const left = s.until ? Math.max(0, new Date(s.until).getTime() - now) : 0
  const parts = [[Math.floor(left / 86400000), 'days'], [Math.floor(left / 3600000) % 24, 'hours'], [Math.floor(left / 60000) % 60, 'minutes'], [Math.floor(left / 1000) % 60, 'seconds']] as const
  return (
    <div className="closed-page">
      <Orbs />
      <div className="closed-card">
        <img src="/abvp-emblem.png" alt="ABVP" width={84} height={84} />
        <span className="closed-tag">{soon ? '🚀 Coming soon' : '🛠 Maintenance'}</span>
        <h1>{s.title || (soon ? 'ABVP Connect is coming soon' : 'We are making ABVP Connect better')}</h1>
        <p>{s.message || (soon ? 'Delegate registration, the conference guide and the members community open soon.' : 'We will be back shortly. Thank you for your patience.')}</p>
        {s.until && left > 0 && (
          <div className="closed-count" aria-label={soon ? 'Opens in' : 'Back in'}>
            {parts.map(([v, l]) => (l === 'days' && v === 0 ? null : <div key={l}><b>{String(v).padStart(2, '0')}</b><span>{l}</span></div>))}
          </div>
        )}
        {s.until && <small>{soon ? 'Opens' : 'Back'} {new Intl.DateTimeFormat('en-IN', { timeZone: 'Asia/Kolkata', weekday: 'long', day: 'numeric', month: 'long', hour: 'numeric', minute: '2-digit' }).format(new Date(s.until))}</small>}
        <div className="closed-links">
          <Link to="/login" className="btn sm glass"><Icon name="user" size={16} /> Admin sign-in</Link>
        </div>
      </div>
    </div>
  )
}
