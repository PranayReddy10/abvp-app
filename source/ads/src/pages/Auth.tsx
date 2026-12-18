import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { api, signInUrl, token } from '../api'
import { ErrorBox } from '../lib'

/** ads.abvpconnect.org/auth#code=… : swaps the one-time code from the app or website for a sign-in. */
export default function Auth() {
  const nav = useNavigate()
  const [err, setErr] = useState<unknown>(null)
  useEffect(() => {
    const p = new URLSearchParams(window.location.hash.slice(1))
    const code = p.get('code')
    const next = p.get('next') || '/'
    history.replaceState(null, '', '/auth') // keep the code out of history
    if (!code) { nav('/', { replace: true }); return }
    api.post<{ token: string }>('/auth/handoff/exchange', { code })
      .then((r) => { token.set(r.token); window.dispatchEvent(new Event('abvp-ads:signed-in')); nav(next.startsWith('/') ? next : '/', { replace: true }) })
      .catch(setErr)
  }, [nav])
  return (
    <div className="center">
      {err ? <><ErrorBox error={err} /><a className="btn primary" href={signInUrl()}>Sign in again</a></> : <p className="muted">Signing you in…</p>}
    </div>
  )
}
