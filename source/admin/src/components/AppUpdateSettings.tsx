import { useEffect, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface One { min: string | null; latest: string | null; url: string | null }
interface Data { android: One; ios: One; message: string | null }

/**
 * App updates. Minimum version: older apps are blocked with an "Update now" screen.
 * Latest version: older apps get a prompt they can skip. Leave empty to switch off.
 */
export default function AppUpdateSettings() {
  const { data, error, reload } = useFetch<Data>('/admin/app-update')
  const [f, setF] = useState({ min_android: '', latest_android: '', min_ios: '', latest_ios: '', message: '' })
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  useEffect(() => {
    if (data) setF({ min_android: data.android.min ?? '', latest_android: data.android.latest ?? '', min_ios: data.ios.min ?? '', latest_ios: data.ios.latest ?? '', message: data.message ?? '' })
  }, [data])

  async function save() {
    if ((f.min_android || f.min_ios) && !window.confirm('Apps older than the minimum version will be blocked until they update. Continue?')) return
    setBusy(true); setErr(null); setMsg('')
    try {
      const body = Object.fromEntries(Object.entries(f).map(([k, v]) => [k, v.trim() || null]))
      await api.put('/admin/app-update', body)
      setMsg('Saved. Apps check this when they open or come back to the screen.')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  const forced = !!(data?.android.min || data?.ios.min)
  const row = (os: 'android' | 'ios', label: string) => (
    <div className="grid2">
      <div className="field">
        <label htmlFor={`au-min-${os}`}>{label}: minimum version <span className="muted">(force update)</span></label>
        <input id={`au-min-${os}`} className="input" maxLength={20} placeholder="e.g. 1.1.5" value={f[`min_${os}`]} onChange={(e) => setF({ ...f, [`min_${os}`]: e.target.value })} />
        <small className="muted">Older apps can't be used until they update.</small>
      </div>
      <div className="field">
        <label htmlFor={`au-latest-${os}`}>{label}: latest version <span className="muted">(optional prompt)</span></label>
        <input id={`au-latest-${os}`} className="input" maxLength={20} placeholder="e.g. 1.2.0" value={f[`latest_${os}`]} onChange={(e) => setF({ ...f, [`latest_${os}`]: e.target.value })} />
        <small className="muted">Older apps see "Update available" – they can skip it.</small>
      </div>
    </div>
  )

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>App updates</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Ask people on an old app to update. Use the version shown in Play Console / App Store Connect (like 1.2.0, without the build number). Leave a box empty to switch it off.</p>
        </div>
        {data && <span className={`pill ${forced ? 'warn' : 'ok'}`}>{forced ? 'Force update on' : 'No force update'}</span>}
      </div>
      <ErrorBox error={error ?? err} />
      {!data && !error && <Skeleton rows={3} />}
      {data && (
        <>
          {row('android', 'Android')}
          {row('ios', 'iPhone')}
          <div className="field">
            <label htmlFor="au-msg">Message on the update screen <span className="muted">(optional)</span></label>
            <textarea id="au-msg" className="input" rows={2} maxLength={300} placeholder="What's new, e.g. New campus map and help desk." value={f.message} onChange={(e) => setF({ ...f, message: e.target.value })} />
          </div>
          {(!data.android.url || !data.ios.url) && (
            <p className="muted" style={{ fontSize: 13 }}>⚠️ Add the {[!data.android.url && 'Google Play', !data.ios.url && 'App Store'].filter(Boolean).join(' and ')} link in “App store links” below, so the Update button opens the store.</p>
          )}
          <div className="toolbar">
            <button className="btn primary" disabled={busy} onClick={save}>{busy ? 'Saving…' : 'Save'}</button>
            {msg && <span className="muted">{msg}</span>}
          </div>
        </>
      )}
    </section>
  )
}
