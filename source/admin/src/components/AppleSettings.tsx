import { useEffect, useState, type FormEvent } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface A { apple_on: boolean; apple_enabled: boolean; apple_bundle_id: string | null }

/** Settings → Sign in with Apple: on or off, and the iPhone app's bundle ID. Shown only in the iPhone app. */
export default function AppleSettings() {
  const { data, error, reload } = useFetch<A>('/admin/settings/sign-in')
  const [on, setOn] = useState(false)
  const [bundle, setBundle] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')
  useEffect(() => { if (data) { setOn(data.apple_on); setBundle(data.apple_bundle_id ?? 'com.abvp.connect') } }, [data])
  if (!data) return <section className="card settings-card"><h3 style={{ margin: 0 }}>Sign in with Apple</h3><ErrorBox error={error} />{!error && <Skeleton rows={3} />}</section>

  async function save(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/settings/sign-in', { apple_bundle_id: bundle.trim() || null, apple_on: on })
      setMsg(on ? 'Saved. “Sign in with Apple” now shows in the iPhone app.' : 'Saved. Sign in with Apple is off.')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <form className="card settings-card" onSubmit={save}>
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Sign in with Apple</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Shown only in the iPhone app. Apple asks for it in apps that offer Google sign-in.</p>
        </div>
        <span className={`pill ${data.apple_enabled ? 'ok' : 'warn'}`}>{data.apple_enabled ? 'On' : 'Off'}</span>
      </div>
      <label style={{ display: 'flex', gap: 10, alignItems: 'center', fontWeight: 600 }}>
        <input type="checkbox" checked={on} onChange={(e) => setOn(e.target.checked)} /> Show “Sign in with Apple” on iPhones
      </label>
      <div className="field"><label htmlFor="ab">iPhone app bundle ID</label>
        <input id="ab" className="input mono" placeholder="com.abvp.connect" value={bundle} onChange={(e) => setBundle(e.target.value)} />
        <small className="muted">The same bundle ID as the app in App Store Connect. Apple's sign-in is accepted only for this app.</small>
      </div>
      <details>
        <summary style={{ cursor: 'pointer', fontWeight: 600 }}>How to set it up (5 minutes)</summary>
        <ol style={{ margin: '8px 0 0', paddingLeft: 20, display: 'grid', gap: 6, fontSize: 13.5 }}>
          <li>developer.apple.com → <b>Certificates, Identifiers &amp; Profiles → Identifiers</b> → the app <code>com.abvp.connect</code> → tick <b>Sign In with Apple</b> → Save.</li>
          <li>Regenerate the app's provisioning profile and build the iPhone app (the app already includes the Sign in with Apple capability).</li>
          <li>Tick the box above and save. No keys or secrets are needed on the server.</li>
        </ol>
      </details>
      {msg && <div className="notice" role="status">{msg}</div>}
      <ErrorBox error={err} />
      <div><button className="btn primary" disabled={busy}>{busy ? 'Saving…' : 'Save'}</button></div>
    </form>
  )
}
