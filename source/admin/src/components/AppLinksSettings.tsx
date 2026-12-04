import { useEffect, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Links { android: string | null; ios: string | null }

/**
 * Play Store and App Store links for the website. Android phones see Google Play, iPhones and
 * iPads see the App Store, computers see both. Leave one empty to hide it.
 */
export default function AppLinksSettings() {
  const { data, error, reload } = useFetch<Links>('/admin/app-links')
  const [f, setF] = useState<Links>({ android: '', ios: '' })
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  useEffect(() => { if (data) setF({ android: data.android ?? '', ios: data.ios ?? '' }) }, [data])

  async function save() {
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/app-links', { android: f.android?.trim() || null, ios: f.ios?.trim() || null })
      setMsg('Saved. The website shows these within a minute.')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>App store links</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>The website shows Google Play to Android phones, the App Store to iPhones and iPads, and both on computers. Leave one empty to hide it.</p>
        </div>
        {data && <span className={`pill ${data.android || data.ios ? 'ok' : 'warn'}`}>{[data.android && 'Android', data.ios && 'iOS'].filter(Boolean).join(' + ') || 'Not set'}</span>}
      </div>
      <ErrorBox error={error ?? err} />
      {!data && !error && <Skeleton rows={3} />}
      {data && (
        <>
          <div className="field">
            <label htmlFor="al-android">Google Play link (Android)</label>
            <input id="al-android" className="input" inputMode="url" maxLength={300} value={f.android ?? ''} placeholder="https://play.google.com/store/apps/details?id=com.abvp.connect" onChange={(e) => setF({ ...f, android: e.target.value })} />
          </div>
          <div className="field">
            <label htmlFor="al-ios">App Store link (iPhone and iPad)</label>
            <input id="al-ios" className="input" inputMode="url" maxLength={300} value={f.ios ?? ''} placeholder="https://apps.apple.com/in/app/abvp-connect/id1234567890" onChange={(e) => setF({ ...f, ios: e.target.value })} />
          </div>
          <div className="toolbar">
            <button className="btn primary" disabled={busy} onClick={save}>{busy ? 'Saving…' : 'Save links'}</button>
            {data.android && <a className="btn small" href={data.android} target="_blank" rel="noreferrer noopener">Open Play Store page</a>}
            {data.ios && <a className="btn small" href={data.ios} target="_blank" rel="noreferrer noopener">Open App Store page</a>}
          </div>
          {msg && <div className="notice" role="status">{msg}</div>}
        </>
      )}
    </section>
  )
}
