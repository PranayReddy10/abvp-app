import { StrictMode, useEffect, useState } from 'react'
import { createRoot } from 'react-dom/client'
import { BrowserRouter, Link, Navigate, Route, Routes, useLocation } from 'react-router-dom'
import { token } from './api'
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

function Shell() {
  const signedIn = useSignedIn()
  const loc = useLocation()
  useEffect(() => { window.scrollTo(0, 0) }, [loc.pathname])
  return (
    <>
      <header className="top">
        <div className="wrap row">
          <Link to="/" className="brand"><img src="/abvp-emblem-r.png" alt="" /><span>ABVP Connect <em>Ads</em></span></Link>
          <span className="grow" />
          {signedIn && <Link to="/new" className="btn primary sm">+ Create promotion</Link>}
          {signedIn && <button className="btn ghost sm" onClick={() => { token.clear(); window.dispatchEvent(new Event('abvp-ads:signed-out')) }}>Sign out</button>}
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
