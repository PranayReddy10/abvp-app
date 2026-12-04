import { useEffect, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Status { mode: 'live' | 'maintenance' | 'coming_soon'; title: string | null; message: string | null; until: string | null; web: boolean; app: boolean }

const toLocal = (iso: string | null) => {
  if (!iso) return ''
  const d = new Date(new Date(iso).getTime() + 5.5 * 3600 * 1000) // India time for the input
  return d.toISOString().slice(0, 16)
}

/**
 * Website and app status: Live, Maintenance (with a "back at" time) or Coming soon (with a launch
 * countdown). People see a full page; admins still get in, with a banner. The admin panel stays open.
 */
export default function SiteStatusSettings() {
  const { data, error, reload } = useFetch<Status>('/admin/site-status')
  const [f, setF] = useState<Status | null>(null)
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  useEffect(() => { if (data) setF({ ...data, until: toLocal(data.until) }) }, [data])

  async function save() {
    if (!f) return
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/site-status', { ...f, until: f.until || null })
      setMsg(f.mode === 'live' ? 'The website and app are live for everyone.' : 'Saved. People now see the page; you still get in as an admin.')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Site status</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Show a Maintenance or Coming soon page on the website and in the app. Admins still get in; this panel always works.</p>
        </div>
        {data && <span className={`pill ${data.mode === 'live' ? 'ok' : 'warn'}`}>{data.mode === 'live' ? 'Live' : data.mode === 'maintenance' ? 'Maintenance' : 'Coming soon'}</span>}
      </div>
      <ErrorBox error={error ?? err} />
      {!f && !error && <Skeleton rows={4} />}
      {f && (
        <>
          <div className="chips" role="radiogroup" aria-label="Status">
            {([['live', '🟢 Live'], ['maintenance', '🛠 Maintenance'], ['coming_soon', '🚀 Coming soon']] as const).map(([k, l]) => (
              <button key={k} type="button" role="radio" aria-checked={f.mode === k} className={`chip ${f.mode === k ? 'on' : ''}`} onClick={() => setF({ ...f, mode: k })}>{l}</button>
            ))}
          </div>
          {f.mode !== 'live' && (
            <>
              <div className="field"><label htmlFor="ss-title">Heading</label><input id="ss-title" className="input" maxLength={120} value={f.title ?? ''} placeholder={f.mode === 'maintenance' ? 'We are making ABVP Connect better' : 'ABVP Connect is coming soon'} onChange={(e) => setF({ ...f, title: e.target.value })} /></div>
              <div className="field"><label htmlFor="ss-msg">Message</label><textarea id="ss-msg" className="input" rows={3} maxLength={600} value={f.message ?? ''} placeholder={f.mode === 'maintenance' ? 'Back in a little while. For urgent help call the helpline.' : 'Delegate registration and the conference guide open soon.'} onChange={(e) => setF({ ...f, message: e.target.value })} /></div>
              <div className="field"><label htmlFor="ss-until">{f.mode === 'maintenance' ? 'Back at (ends by itself)' : 'Launch time (countdown)'} – India time, optional</label><input id="ss-until" type="datetime-local" className="input" value={f.until ?? ''} onChange={(e) => setF({ ...f, until: e.target.value })} /></div>
              <div style={{ display: 'flex', gap: 16, flexWrap: 'wrap' }}>
                <label className="check"><input type="checkbox" checked={f.web} onChange={(e) => setF({ ...f, web: e.target.checked })} /> Website</label>
                <label className="check"><input type="checkbox" checked={f.app} onChange={(e) => setF({ ...f, app: e.target.checked })} /> App</label>
              </div>
            </>
          )}
          <div><button className="btn primary" disabled={busy} onClick={save}>{busy ? 'Saving…' : 'Save status'}</button></div>
          {msg && <div className="notice" role="status">{msg}</div>}
        </>
      )}
    </section>
  )
}
