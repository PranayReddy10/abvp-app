import { useEffect, useRef, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Theme {
  on: boolean; live?: boolean; preset: string; image_url: string | null; title: string; subtitle: string
  link: string | null; link_label: string | null; from: string | null; until: string | null; web: boolean; app: boolean
  has_custom_banner?: boolean; top?: string; bottom?: string
}
interface Preset { key: string; label: string; title: string; subtitle: string; image_url: string | null }
interface Data { theme: Theme; presets: Preset[] }

const toLocal = (iso: string | null) => (iso ? new Date(new Date(iso).getTime() + 5.5 * 3600 * 1000).toISOString().slice(0, 16) : '')

/** A festive banner at the top of the app and website home: conference, Diwali, Sankranti… */
export default function ThemeSettings() {
  const { data, error, reload } = useFetch<Data>('/admin/theme')
  const [f, setF] = useState<Theme | null>(null)
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  const file = useRef<HTMLInputElement>(null)
  useEffect(() => {
    if (!data) return
    const p = data.presets.find((x) => x.key === data.theme.preset)
    setF({
      ...data.theme,
      title: data.theme.title === p?.title ? '' : data.theme.title,
      subtitle: data.theme.subtitle === p?.subtitle ? '' : data.theme.subtitle,
      link: data.theme.link ?? '', link_label: data.theme.link_label ?? '',
      from: toLocal(data.theme.from), until: toLocal(data.theme.until),
    })
  }, [data])

  const preset = data?.presets.find((p) => p.key === f?.preset)
  const image = f?.preset === 'custom' ? data?.theme.preset === 'custom' || data?.theme.has_custom_banner ? (data?.theme.image_url ?? null) : null : preset?.image_url ?? null

  async function save(on: boolean) {
    if (!f) return
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/theme', {
        on, preset: f.preset, title: f.title.trim() || null, subtitle: f.subtitle.trim() || null,
        link: f.link?.trim() || null, link_label: f.link_label?.trim() || null, from: f.from || null, until: f.until || null, web: f.web, app: f.app,
      })
      setMsg(on ? 'Theme is on. The app and website home show it the next time they open.' : 'Theme switched off.')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  async function upload(x: File | undefined) {
    if (!x) return
    const form = new FormData()
    form.append('banner', x)
    setBusy(true); setErr(null); setMsg('')
    try { await api.post('/admin/theme/banner', form); setMsg('Banner uploaded. Choose “Your own banner” and save.'); reload() } catch (e) { setErr(e) } finally { setBusy(false); if (file.current) file.current.value = '' }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Occasion theme</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>A festive banner at the top of the app and website home – for the conference or a festival. Changes without an app update.</p>
        </div>
        {data && <span className={`pill ${data.theme.live ? 'ok' : 'mute'}`}>{data.theme.live ? 'Showing now' : data.theme.on ? 'On – outside its dates' : 'Off'}</span>}
      </div>
      <ErrorBox error={error ?? err} />
      {!data && !error && <Skeleton rows={4} />}
      {data && f && (
        <>
          <div className="field">
            <label>Design</label>
            <div className="theme-presets">
              {data.presets.map((p) => (
                <button key={p.key} type="button" className={`theme-preset ${f.preset === p.key ? 'on' : ''}`} onClick={() => setF({ ...f, preset: p.key })}>
                  {p.image_url ? <img src={p.image_url} alt="" /> : <span className="theme-upload">⬆ Upload</span>}
                  <small>{p.label}</small>
                </button>
              ))}
            </div>
          </div>
          {f.preset === 'custom' && (
            <div className="field">
              <input ref={file} type="file" accept="image/png,image/jpeg,image/webp" hidden onChange={(e) => upload(e.target.files?.[0])} />
              <button className="btn" type="button" disabled={busy} onClick={() => file.current?.click()}>{data.theme.has_custom_banner ? 'Change banner' : 'Upload banner'}</button>
              <small className="muted"> Wide image, 1500 × 620 looks best (at least 1000 × 300), up to 3 MB. Keep faces and text away from the edges.</small>
            </div>
          )}
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: 12 }}>
            <div className="field"><label htmlFor="th-title">Title</label><input id="th-title" className="input" maxLength={60} value={f.title} placeholder={preset?.title || 'Happy Diwali'} onChange={(e) => setF({ ...f, title: e.target.value })} /></div>
            <div className="field"><label htmlFor="th-sub">Line under it</label><input id="th-sub" className="input" maxLength={120} value={f.subtitle} placeholder={preset?.subtitle || ''} onChange={(e) => setF({ ...f, subtitle: e.target.value })} /></div>
            <div className="field"><label htmlFor="th-link">Button link (optional)</label><input id="th-link" className="input" value={f.link ?? ''} placeholder="/guide or https://…" onChange={(e) => setF({ ...f, link: e.target.value })} /></div>
            <div className="field"><label htmlFor="th-label">Button text</label><input id="th-label" className="input" maxLength={30} value={f.link_label ?? ''} placeholder="Open guide" onChange={(e) => setF({ ...f, link_label: e.target.value })} /></div>
            <div className="field"><label htmlFor="th-from">Show from – India time, optional</label><input id="th-from" type="datetime-local" className="input" value={f.from ?? ''} onChange={(e) => setF({ ...f, from: e.target.value })} /></div>
            <div className="field"><label htmlFor="th-until">Until – optional</label><input id="th-until" type="datetime-local" className="input" value={f.until ?? ''} onChange={(e) => setF({ ...f, until: e.target.value })} /></div>
          </div>
          <div style={{ display: 'flex', gap: 16, flexWrap: 'wrap' }}>
            <label className="check"><input type="checkbox" checked={f.app} onChange={(e) => setF({ ...f, app: e.target.checked })} /> App</label>
            <label className="check"><input type="checkbox" checked={f.web} onChange={(e) => setF({ ...f, web: e.target.checked })} /> Website</label>
          </div>
          {image && (
            <div className="theme-preview" style={{ background: `linear-gradient(180deg, ${data.theme.top ?? '#7a1f0e'}, ${data.theme.bottom ?? '#e8590c'})` }}>
              <img src={image} alt="" />
              <div><b>{f.title || preset?.title}</b><span>{f.subtitle || preset?.subtitle}</span>{f.link && <em>{f.link_label || 'Open'} ›</em>}</div>
            </div>
          )}
          <div className="toolbar">
            <button className="btn primary" disabled={busy || !image} onClick={() => save(true)}>{busy ? 'Saving…' : data.theme.on ? 'Update theme' : 'Turn theme on'}</button>
            {data.theme.on && <button className="btn" disabled={busy} onClick={() => save(false)}>Turn off</button>}
          </div>
          {msg && <div className="notice" role="status">{msg}</div>}
        </>
      )}
    </section>
  )
}
