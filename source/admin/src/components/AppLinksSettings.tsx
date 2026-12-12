import { useEffect, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Links { android: string | null; ios: string | null; ios_team_id?: string | null; android_sha256?: string | null }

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
  useEffect(() => { if (data) setF({ android: data.android ?? '', ios: data.ios ?? '', ios_team_id: data.ios_team_id ?? '', android_sha256: data.android_sha256 ?? '' }) }, [data])

  async function save() {
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/app-links', { android: f.android?.trim() || null, ios: f.ios?.trim() || null, ios_team_id: f.ios_team_id?.trim().toUpperCase() || null, android_sha256: f.android_sha256?.trim() || null })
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
          <h4 style={{ margin: '8px 0 0' }}>Open links in the app</h4>
          <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>Like WhatsApp: when someone taps an abvpconnect.org profile or post link, or scans a member's QR code, it opens in the app if they have it, and on the website if they don't.</p>
          <div className="field">
            <label htmlFor="al-team">Apple Team ID</label>
            <input id="al-team" className="input" maxLength={10} value={f.ios_team_id ?? ''} placeholder="ABCDE12345" onChange={(e) => setF({ ...f, ios_team_id: e.target.value })} />
            <small className="muted">developer.apple.com → Membership details → Team ID (10 letters and numbers).</small>
          </div>
          <div className="field">
            <label htmlFor="al-sha">Android SHA-256 fingerprint(s)</label>
            <textarea id="al-sha" className="input" rows={2} value={f.android_sha256 ?? ''} placeholder="AB:CD:12:…" onChange={(e) => setF({ ...f, android_sha256: e.target.value })} />
            <small className="muted">Play Console → your app → Test and release → App integrity → App signing → “App signing key certificate” SHA-256. Add your upload key's too, one per line, so test builds work.</small>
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
