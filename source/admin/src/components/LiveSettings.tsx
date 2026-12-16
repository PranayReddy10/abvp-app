import { useEffect, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Data { enabled: boolean; url: string | null; title: string | null; video_id: string | null; youtube_key_set: boolean }

/**
 * YouTube Live. Switched on with a link, the app shows a red Live button in its bottom menu
 * (it plays inside the app) and the website a Live link. Off or empty: both disappear.
 */
export default function LiveSettings() {
  const { data, error, reload } = useFetch<Data>('/admin/live')
  const [f, setF] = useState({ enabled: false, url: '', title: '', key: '' })
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  useEffect(() => { if (data) setF({ enabled: data.enabled, url: data.url ?? '', title: data.title ?? '', key: '' }) }, [data])

  async function save(enabled = f.enabled, removeKey = false) {
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/live', { enabled, url: f.url.trim() || null, title: f.title.trim() || null, youtube_key: f.key.trim() || null, remove_youtube_key: removeKey })
      setMsg(enabled ? 'Live is on. The app and website show it within a minute (the app on its next open).' : 'Live is off. The Live button is hidden.')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>YouTube Live</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Paste the YouTube live link and switch it on. The app shows a red <b>Live</b> button in its bottom menu and plays it inside the app; the website shows a Live link. Switch off when the stream ends.</p>
        </div>
        {data && <span className={`pill ${data.enabled ? 'bad' : 'ok'}`}>{data.enabled ? '● Live now' : 'Off'}</span>}
      </div>
      <ErrorBox error={error ?? err} />
      {!data && !error && <Skeleton rows={2} />}
      {data && (
        <>
          <div className="gs-switch" style={{ marginBottom: 12 }}>
            <button type="button" role="switch" aria-checked={f.enabled} className={`switch ${f.enabled ? 'on' : ''}`} disabled={busy}
              onClick={() => { const v = !f.enabled; setF({ ...f, enabled: v }); save(v) }}><i /></button>
            <div><b>Live {f.enabled ? 'is on' : 'is off'}</b><span className="muted">{f.enabled ? 'Everyone sees the Live button now.' : 'No Live button in the app or website.'}</span></div>
          </div>
          <div className="grid2">
            <div className="field">
              <label htmlFor="live-url">YouTube live link</label>
              <input id="live-url" className="input" inputMode="url" placeholder="https://www.youtube.com/live/…" value={f.url} onChange={(e) => setF({ ...f, url: e.target.value })} />
              <small className="muted">From YouTube Studio → Share. A video or /live/ link plays inside the app; a channel's /live page opens YouTube.</small>
            </div>
            <div className="field">
              <label htmlFor="live-title">Title <span className="muted">(optional)</span></label>
              <input id="live-title" className="input" maxLength={120} placeholder="e.g. Inauguration – 72nd Rashtriya Adhiveshan" value={f.title} onChange={(e) => setF({ ...f, title: e.target.value })} />
            </div>
          </div>
          <div className="field">
            <label htmlFor="live-key">YouTube API key <span className="muted">(optional, for the full viewer count)</span></label>
            <div className="toolbar" style={{ gap: 8 }}>
              <input id="live-key" className="input" type="password" autoComplete="off" style={{ flex: 1 }}
                placeholder={data.youtube_key_set ? 'Saved – type a new key to replace it' : 'AIza…'} value={f.key} onChange={(e) => setF({ ...f, key: e.target.value })} />
              {data.youtube_key_set && <button type="button" className="btn" disabled={busy} onClick={() => save(f.enabled, true)}>Remove key</button>}
            </div>
            <small className="muted">
              {data.youtube_key_set
                ? 'The app shows YouTube\'s live count: everyone watching, in the app and on YouTube.'
                : 'Without a key the app counts people watching inside the app. With one, it shows YouTube\'s full count. Get a free key: console.cloud.google.com → APIs & Services → enable "YouTube Data API v3" → Credentials → Create API key.'}
            </small>
          </div>
          {data.video_id && <img src={`https://i.ytimg.com/vi/${data.video_id}/mqdefault.jpg`} alt="Stream preview" style={{ width: 240, borderRadius: 10, marginBottom: 12 }} />}
          <div className="toolbar">
            <button className="btn primary" disabled={busy} onClick={() => save()}>{busy ? 'Saving…' : 'Save'}</button>
            {msg && <span className="muted">{msg}</span>}
          </div>
        </>
      )}
    </section>
  )
}
