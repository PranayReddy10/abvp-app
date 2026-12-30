import { useEffect, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Data { enabled: boolean; url: string | null; title: string | null }

/**
 * Event photos (Kwikpic). Switched on with the Kwikpic group link, the app and website show a
 * "Find my photos" button. It opens Kwikpic inside the app, where the person takes a selfie and
 * sees their photos. Off or empty: the button disappears.
 */
export default function EventPhotosSettings() {
  const { data, error, reload } = useFetch<Data>('/admin/event-photos')
  const [f, setF] = useState({ enabled: false, url: '', title: '' })
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  useEffect(() => { if (data) setF({ enabled: data.enabled, url: data.url ?? '', title: data.title ?? '' }) }, [data])

  async function save(enabled = f.enabled) {
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/event-photos', { enabled, url: f.url.trim() || null, title: f.title.trim() || null })
      setMsg(enabled ? 'On. The app and website show "Find my photos" within a minute (the app on its next open).' : 'Off. The button is hidden.')
      reload()
    } catch (x) { setErr(x); if (enabled !== f.enabled || enabled) setF((v) => ({ ...v, enabled: data?.enabled ?? false })) } finally { setBusy(false) }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Event photos (Kwikpic)</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Paste your Kwikpic group link and switch it on. The app and website show a <b>Find my photos</b> button. It opens Kwikpic inside the app; the person takes a selfie and Kwikpic shows only their photos to view and download.</p>
        </div>
        {data && <span className={`pill ${data.enabled ? 'ok' : ''}`}>{data.enabled ? 'On' : 'Off'}</span>}
      </div>
      <ErrorBox error={error ?? err} />
      {!data && !error && <Skeleton rows={2} />}
      {data && (
        <>
          <div className="gs-switch" style={{ marginBottom: 12 }}>
            <button type="button" role="switch" aria-checked={f.enabled} className={`switch ${f.enabled ? 'on' : ''}`} disabled={busy}
              onClick={() => { const v = !f.enabled; setF({ ...f, enabled: v }); save(v) }}><i /></button>
            <div><b>Find my photos {f.enabled ? 'is on' : 'is off'}</b><span className="muted">{f.enabled ? 'Everyone sees the button now.' : 'No button in the app or website.'}</span></div>
          </div>
          <div className="grid2">
            <div className="field">
              <label htmlFor="kp-url">Kwikpic group link</label>
              <input id="kp-url" className="input" inputMode="url" placeholder="https://kwikpic-in.app.link/…" value={f.url} onChange={(e) => setF({ ...f, url: e.target.value })} />
              <small className="muted">In Kwikpic, open your group → Share → copy the link and paste it here. A share link (kwikpic-in.app.link) is changed to the group's Kwikpic website page, so it opens inside our app instead of sending people to the Play Store or App Store.</small>
            </div>
            <div className="field">
              <label htmlFor="kp-title">Title <span className="muted">(optional)</span></label>
              <input id="kp-title" className="input" maxLength={120} placeholder="e.g. 72nd Rashtriya Adhiveshan photos" value={f.title} onChange={(e) => setF({ ...f, title: e.target.value })} />
            </div>
          </div>
          <div className="toolbar">
            <button className="btn primary" disabled={busy} onClick={() => save()}>{busy ? 'Saving…' : 'Save'}</button>
            {f.url.trim() && <a className="btn" href={f.url.trim()} target="_blank" rel="noopener noreferrer">Test link</a>}
            {msg && <span className="muted">{msg}</span>}
          </div>
        </>
      )}
    </section>
  )
}
