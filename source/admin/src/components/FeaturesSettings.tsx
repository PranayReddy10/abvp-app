import { useEffect, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Data { journey: boolean }

/** Switch parts of the app and website on or off for everyone. */
export default function FeaturesSettings() {
  const { data, error, reload } = useFetch<Data>('/admin/settings/features')
  const [journey, setJourney] = useState(true)
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  useEffect(() => { if (data) setJourney(data.journey) }, [data])

  async function save(v: boolean) {
    setJourney(v); setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/settings/features', { journey: v })
      setMsg(v ? 'ABVP journey is on for everyone.' : 'ABVP journey is hidden in the app and website. Saved journeys are kept.')
      reload()
    } catch (x) { setErr(x); setJourney(!v) } finally { setBusy(false) }
  }

  return (
    <div className="card">
      <h2>Features</h2>
      <p className="muted">Show or hide parts of the app and website for everyone. Apps pick this up when they open.</p>
      {error ? <ErrorBox error={error} /> : !data ? <Skeleton rows={2} /> : (
        <label className="check" style={{ alignItems: 'flex-start' }}>
          <input type="checkbox" checked={journey} disabled={busy} onChange={(e) => save(e.target.checked)} />
          <span>
            <b>My ABVP journey</b>
            <br /><small className="muted">The journey card in Settings, Edit profile and the Guide, and the journey line on profiles. When off, it is hidden and can't be edited; what members already saved is kept and comes back when you turn it on.</small>
          </span>
        </label>
      )}
      {msg && <p className="ok-text">{msg}</p>}
      {err ? <ErrorBox error={err} /> : null}
    </div>
  )
}
