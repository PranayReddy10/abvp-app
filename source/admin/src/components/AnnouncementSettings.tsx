import { useEffect, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Ann { id?: string; on: boolean; live?: boolean; text: string; link: string | null; link_label: string | null; level: 'info' | 'urgent' | 'good'; until: string | null; web: boolean; app: boolean }

const toLocal = (iso: string | null) => {
  if (!iso) return ''
  return new Date(new Date(iso).getTime() + 5.5 * 3600 * 1000).toISOString().slice(0, 16) // India time for the input
}
const LEVELS = [['info', '📢 Information'], ['urgent', '⚠️ Urgent'], ['good', '✅ Good news']] as const

/** One pinned message at the top of the app and website, e.g. "Bus 4 leaves at 6 pm from Gate 2". */
export default function AnnouncementSettings() {
  const { data, error, reload } = useFetch<Ann | null>('/admin/announcement')
  const [f, setF] = useState<Ann>({ on: false, text: '', link: '', link_label: '', level: 'info', until: '', web: true, app: true })
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  useEffect(() => { if (data) setF({ ...data, link: data.link ?? '', link_label: data.link_label ?? '', until: toLocal(data.until) }) }, [data])

  async function save(on: boolean) {
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/announcement', { ...f, on, link: f.link?.trim() || null, link_label: f.link_label?.trim() || null, until: f.until || null })
      setMsg(on ? 'Pinned. People see it at the top of the app and website within a minute.' : 'Removed from the app and website.')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Announcement banner</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>One short message pinned at the top of the app and website, like “Bus 4 leaves at 6 pm from Gate 2”. People can close it; it comes back when you change the message.</p>
        </div>
        {data !== undefined && <span className={`pill ${data?.live ? 'ok' : 'mute'}`}>{data?.live ? 'Showing now' : 'Off'}</span>}
      </div>
      <ErrorBox error={error ?? err} />
      {data === undefined && !error && <Skeleton rows={4} />}
      {data !== undefined && (
        <>
          <div className="field"><label htmlFor="an-text">Message <small className="muted">{f.text.length}/200</small></label>
            <textarea id="an-text" className="input" rows={2} maxLength={200} value={f.text} placeholder="Bus 4 leaves at 6 pm from Gate 2" onChange={(e) => setF({ ...f, text: e.target.value })} /></div>
          <div className="chips" role="radiogroup" aria-label="Colour">
            {LEVELS.map(([k, l]) => <button key={k} type="button" role="radio" aria-checked={f.level === k} className={`chip ${f.level === k ? 'on' : ''}`} onClick={() => setF({ ...f, level: k })}>{l}</button>)}
          </div>
          <div style={{ display: "grid", gridTemplateColumns: "repeat(auto-fit, minmax(200px, 1fr))", gap: 12 }}>
            <div className="field"><label htmlFor="an-link">Link (optional)</label><input id="an-link" className="input" value={f.link ?? ''} placeholder="/guide or https://…" onChange={(e) => setF({ ...f, link: e.target.value })} /></div>
            <div className="field"><label htmlFor="an-label">Button text</label><input id="an-label" className="input" maxLength={30} value={f.link_label ?? ''} placeholder="Open" onChange={(e) => setF({ ...f, link_label: e.target.value })} /></div>
          </div>
          <div className="field"><label htmlFor="an-until">Remove by itself at – India time, optional</label><input id="an-until" type="datetime-local" className="input" value={f.until ?? ''} onChange={(e) => setF({ ...f, until: e.target.value })} /></div>
          <div style={{ display: 'flex', gap: 16, flexWrap: 'wrap' }}>
            <label className="check"><input type="checkbox" checked={f.app} onChange={(e) => setF({ ...f, app: e.target.checked })} /> App</label>
            <label className="check"><input type="checkbox" checked={f.web} onChange={(e) => setF({ ...f, web: e.target.checked })} /> Website</label>
          </div>
          {f.text.trim() && <div className={`ann-preview ${f.level}`}><span>{f.text}</span>{f.link && <b>{f.link_label || 'Open'} ›</b>}</div>}
          <div className="toolbar">
            <button className="btn primary" disabled={busy || !f.text.trim()} onClick={() => save(true)}>{busy ? 'Saving…' : data?.on ? 'Update banner' : 'Pin banner'}</button>
            {data?.on && <button className="btn" disabled={busy} onClick={() => save(false)}>Remove banner</button>}
          </div>
          {msg && <div className="notice" role="status">{msg}</div>}
        </>
      )}
    </section>
  )
}
