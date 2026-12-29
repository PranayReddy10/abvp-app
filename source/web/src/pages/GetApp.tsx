import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { QRCodeCanvas } from 'qrcode.react'
import AppBadges, { platform, useAppLinks } from '../components/AppBadges'
import Logo from '../components/Logo'
import { track } from '../analytics'
import { useSeo } from '../seo'

const PLAY = 'https://play.google.com/store/apps/details?id=com.abvp.connect'
const APP_STORE = 'https://apps.apple.com/app/id6844540980'
const LINK = 'https://abvpconnect.org/app'

/**
 * abvpconnect.org/app – one link for everyone. Android: opens the app if it is installed, otherwise Google Play.
 * iPhone/iPad: the app opens by itself when installed (universal link); otherwise the App Store.
 * Laptops and desktops: this page, with both stores and a QR code to scan with the phone.
 */
export default function GetApp() {
  useSeo({ title: 'Get the ABVP Connect app', description: 'Download ABVP Connect on Android or iPhone: community, reels and live, events, circulars, Chhatra Shakti and the help desk in one smart app.', path: '/app' })
  const links = useAppLinks()
  const p = platform()
  const [tried, setTried] = useState(false)
  const play = links.android || PLAY
  const store = links.ios || APP_STORE

  useEffect(() => {
    if (p === 'desktop') return
    track('get_app', { platform: p })
    if (p === 'android') {
      // Chrome opens the installed app, or goes to the fallback (Play Store) when it is not installed.
      const intent = `intent://abvpconnect.org/app#Intent;scheme=https;package=com.abvp.connect;S.browser_fallback_url=${encodeURIComponent(play)};end`
      window.location.replace(intent)
      // In-app browsers that ignore intent links: Play Store after a moment.
      const t = window.setTimeout(() => { if (!document.hidden) window.location.replace(play) }, 1600)
      setTried(true)
      return () => window.clearTimeout(t)
    }
    window.location.replace(store)
    setTried(true)
  }, [p]) // eslint-disable-line react-hooks/exhaustive-deps

  return (
    <div className="page wrap get-app">
      <div className="get-app-card">
        <Logo size={72} />
        <h1>ABVP Connect</h1>
        <p className="muted">Your ABVP in one app – community, events, live, reels, Chhatra Shakti and your prant and vibhag updates.</p>
        {p === 'desktop' ? (
          <div className="get-app-grid">
            <div className="get-app-qr">
              <QRCodeCanvas value={LINK} size={168} marginSize={2} level="M" />
              <small className="muted">Scan with your phone camera</small>
            </div>
            <div className="get-app-stores">
              <AppBadges where="get-app" />
              <Link to="/" className="btn block">Continue on the website</Link>
            </div>
          </div>
        ) : (
          <div className="get-app-stores">
            <p>{tried ? 'Opening…' : ''}</p>
            <a className="btn primary block" href={p === 'android' ? play : store}>{p === 'android' ? 'Open Google Play' : 'Open the App Store'}</a>
            <Link to="/" className="btn block">Continue on the website</Link>
          </div>
        )}
      </div>
    </div>
  )
}
