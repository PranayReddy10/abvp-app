import { StrictMode, useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { BrowserRouter, Link, Navigate, Route, Routes, useLocation } from 'react-router-dom'
import { api, token, type Options } from './api'
import Landing from './pages/Landing'
import Auth from './pages/Auth'
import Home from './pages/Home'
import New from './pages/New'
import Detail from './pages/Detail'
import './styles.css'

function useSignedIn() {
  const [signedIn, set] = useState(() => !!token.get())
  useEffect(() => {
    const off = () => set(false)
    const on = () => set(!!token.get())
    window.addEventListener('abvp-ads:signed-out', off)
    window.addEventListener('abvp-ads:signed-in', on)
    return () => { window.removeEventListener('abvp-ads:signed-out', off); window.removeEventListener('abvp-ads:signed-in', on) }
  }, [])
  return signedIn
}

type Me = Options['me']

/** The signed-in person (name, @username, photo) for the header. */
function useMe(signedIn: boolean) {
  const [me, setMe] = useState<Me | null>(null)
  useEffect(() => {
    if (!signedIn) { setMe(null); return }
    api.get<Options>('/promotions/options').then((o) => setMe(o.me)).catch(() => {})
  }, [signedIn])
  return me
}

function UserChip({ me }: { me: Me }) {
  const [open, setOpen] = useState(false)
  const initial = (me.name || '?').trim().slice(0, 1).toUpperCase()
  return (
    <div className="me-wrap">
      <button className="me-chip" onClick={() => setOpen(!open)} aria-expanded={open}>
        {me.photo_url ? <img src={me.photo_url} alt="" /> : <span className="me-av">{initial}</span>}
        <span className="me-txt"><b>{me.name}</b><small>{me.username ? '@' + me.username : me.member_id}</small></span>
        <span className="me-caret">▾</span>
      </button>
      {open && (
        <div className="me-menu" onMouseLeave={() => setOpen(false)}>
          <div className="me-head">
            {me.photo_url ? <img src={me.photo_url} alt="" /> : <span className="me-av lg">{initial}</span>}
            <div><b>{me.name}</b>{me.username && <div className="muted small">@{me.username}</div>}{me.member_id && <div className="muted small">{me.member_id}</div>}</div>
          </div>
          <Link to="/" onClick={() => setOpen(false)}>📊 Your promotions</Link>
          <Link to="/new" onClick={() => setOpen(false)}>＋ Create promotion</Link>
          <a href={me.username ? `https://abvpconnect.org/@${me.username}` : 'https://abvpconnect.org/me'}>👤 Your profile</a>
          <button onClick={() => { token.clear(); window.dispatchEvent(new Event('abvp-ads:signed-out')) }}>↩ Sign out</button>
        </div>
      )}
    </div>
  )
}

function Shell() {
  const signedIn = useSignedIn()
  const me = useMe(signedIn)
  const loc = useLocation()
  useEffect(() => { window.scrollTo(0, 0) }, [loc.pathname])
  return (
    <>
      <header className="top">
        <div className="wrap row">
          <Link to="/" className="brand"><img src="/abvp-emblem-r.png?v=3" alt="" /><span>ABVP Connect <em>Ads</em></span></Link>
          <span className="grow" />
          {signedIn && <Link to="/new" className="btn primary sm hide-xs">+ Create promotion</Link>}
          {signedIn && (me
            ? <UserChip me={me} />
            : <button className="btn ghost sm" onClick={() => { token.clear(); window.dispatchEvent(new Event('abvp-ads:signed-out')) }}>Sign out</button>)}
        </div>
      </header>
      <main className="wrap page">
        <Routes>
          <Route path="/auth" element={<Auth />} />
          <Route path="/" element={signedIn ? <Home /> : <Landing />} />
          <Route path="/new" element={signedIn ? <New /> : <Navigate to="/" replace />} />
          <Route path="/promotions/:id" element={signedIn ? <Detail /> : <Landing />} />
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </main>
      <footer className="wrap foot muted small">
        Every promotion is checked by the ABVP Connect team before it goes live. Not approved? Your money is refunded in full.
        · <a href="https://abvpconnect.org/terms">Terms</a> · <a href="https://abvpconnect.org/privacy">Privacy</a> · support@abvpconnect.org
      </footer>
    </>
  )
}

createRoot(document.getElementById('root')!).render(
  <StrictMode><BrowserRouter><Shell /></BrowserRouter></StrictMode>,
)
