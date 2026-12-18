import { useEffect, useState } from 'react'
import { Navigate, useSearchParams } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'

/** Hands the signed-in member over to ads.abvpconnect.org without a second sign-in. */
export default function Promote() {
  const { me, loading } = useAuth()
  const [params] = useSearchParams()
  const [error, setError] = useState('')
  useEffect(() => {
    if (!me) return
    api.post<{ url: string }>('/auth/handoff').then((r) => {
      const next = params.get('to')
      const url = next && /^\/[a-z0-9/?=&_-]*$/i.test(next) ? `${r.data.url}&next=${encodeURIComponent(next)}` : r.data.url
      window.location.replace(url)
    }).catch((e) => setError(e instanceof Error ? e.message : 'Something went wrong.'))
  }, [me]) // eslint-disable-line react-hooks/exhaustive-deps
  if (!loading && !me) return <Navigate to={`/login?next=${encodeURIComponent('/promote' + window.location.search)}`} replace />
  return (
    <div className="card" style={{ maxWidth: 440, margin: '60px auto', textAlign: 'center', display: 'grid', gap: 10 }}>
      <h2 style={{ fontSize: 20, fontWeight: 800 }}>{error ? 'Could not open ABVP Connect Ads' : 'Opening ABVP Connect Ads…'}</h2>
      <p className="muted">{error || 'Taking you to ads.abvpconnect.org, signed in.'}</p>
    </div>
  )
}
