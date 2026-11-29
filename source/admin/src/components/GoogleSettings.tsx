import { useEffect, useState, type FormEvent } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface G { google_enabled: boolean; google_web_client_id: string | null; google_ios_client_id: string | null }

/** Settings → Google sign-in: the OAuth client IDs. The website, admin panel and app read them at start – no rebuild. */
export default function GoogleSettings() {
  const { data, error, reload } = useFetch<G>('/admin/settings/sign-in')
  const [web, setWeb] = useState('')
  const [ios, setIos] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')
  useEffect(() => { if (data) { setWeb(data.google_web_client_id ?? ''); setIos(data.google_ios_client_id ?? '') } }, [data])
  if (!data) return <section className="card settings-card"><h3 style={{ margin: 0 }}>Google sign-in</h3><ErrorBox error={error} />{!error && <Skeleton rows={3} />}</section>

  async function save(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/settings/sign-in', { google_web_client_id: web.trim() || null, google_ios_client_id: ios.trim() || null })
      setMsg(web.trim() ? 'Saved. “Continue with Google” now shows on the website, admin panel and app.' : 'Saved. Google sign-in is off.')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <form className="card settings-card" onSubmit={save}>
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Google sign-in</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>“Continue with Google” on the website, admin panel and Android/iPhone app.</p>
        </div>
        <span className={`pill ${data.google_enabled ? 'ok' : 'warn'}`}>{data.google_enabled ? 'On' : 'Off'}</span>
      </div>
      <div className="field"><label htmlFor="gw">Web client ID</label>
        <input id="gw" className="input mono" placeholder="1234567890-abc123.apps.googleusercontent.com" value={web} onChange={(e) => setWeb(e.target.value)} />
        <small className="muted">Google Cloud Console → APIs &amp; Services → Credentials → OAuth client “Web application”. Used by the website, the admin panel and the Android app.</small>
      </div>
      <div className="field"><label htmlFor="gi">iPhone client ID (optional)</label>
        <input id="gi" className="input mono" placeholder="1234567890-xyz.apps.googleusercontent.com" value={ios} onChange={(e) => setIos(e.target.value)} />
      </div>
      <details>
        <summary style={{ cursor: 'pointer', fontWeight: 600 }}>How to set it up (10 minutes)</summary>
        <ol style={{ margin: '8px 0 0', paddingLeft: 20, display: 'grid', gap: 6, fontSize: 13.5 }}>
          <li>console.cloud.google.com → select or create a project (the Firebase project works) → <b>APIs &amp; Services → OAuth consent screen</b>: External, app name ABVP Connect, support email, add abvpconnect.org as an authorised domain, publish.</li>
          <li><b>Credentials → Create credentials → OAuth client ID → Web application</b>. Authorised JavaScript origins: <code>https://abvpconnect.org</code> and <code>https://admin.abvpconnect.org</code>. Copy the client ID here.</li>
          <li><b>Create OAuth client ID → Android</b>: package <code>com.abvp.connect</code> and the SHA-1 of the app signing key (Play Console → Setup → App signing) – add another Android client for your upload key's SHA-1 for test builds. Nothing to paste here; Google matches it by package and SHA-1.</li>
          <li>iPhone only: <b>Create OAuth client ID → iOS</b>, bundle ID <code>com.abvp.connect</code>; paste its ID above.</li>
        </ol>
      </details>
      {msg && <div className="notice" role="status">{msg}</div>}
      <ErrorBox error={err} />
      <div><button className="btn primary" disabled={busy}>{busy ? 'Saving…' : 'Save'}</button></div>
    </form>
  )
}
