import { useEffect, useRef, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Theme {
  on: boolean; live?: boolean; preset: string; image_url: string | null; title: string; subtitle: string
  link: string | null; link_label: string | null; from: string | null; until: string | null; web: boolean; app: boolean
  has_custom_banner?: boolean; top?: string; bottom?: string; ground?: string | null; garland?: boolean; garland_url?: string | null
}
interface Preset { key: string; label: string; title: string; subtitle: string; image_url: string | null; garland: boolean; top: string; bottom: string }

const GARLAND = 'https://abvpconnect.org/themes/marigold-garland.png'
interface Data { theme: Theme; presets: Preset[] }

const toLocal = (iso: string | null) => (iso ? new Date(new Date(iso).getTime() + 5.5 * 3600 * 1000).toISOString().slice(0, 16) : '')

/** Dresses the top of the app and website home for the conference or a festival: Diwali, Sankranti… */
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
      top: data.theme.top === p?.top ? '' : data.theme.top, bottom: data.theme.bottom === p?.bottom ? '' : data.theme.bottom,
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
        garland: f.garland ?? preset?.garland ?? false, top: f.top || null, bottom: f.bottom || null,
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
    try { await api.post('/admin/theme/banner', form); setMsg('Picture uploaded. Check the preview and save.'); reload() } catch (e) { setErr(e) } finally { setBusy(false); if (file.current) file.current.value = '' }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Occasion theme</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Dresses the top of the app and website home for the conference or a festival: the header behind the member’s name takes these colours, a marigold garland and a skyline picture along its bottom. Changes without an app update.</p>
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
                <button key={p.key} type="button" className={`theme-preset ${f.preset === p.key ? 'on' : ''}`} onClick={() => setF({ ...f, preset: p.key, garland: p.garland, top: '', bottom: '' })}>
                  {p.image_url ? <img src={p.image_url} alt="" style={{ background: `linear-gradient(180deg, ${p.top}, ${p.bottom})` }} /> : <span className="theme-upload">⬆ Upload</span>}
                  <small>{p.label}</small>
                </button>
              ))}
            </div>
          </div>
          {f.preset === 'custom' && (
            <div className="field">
              <input ref={file} type="file" accept="image/png,image/jpeg,image/webp" hidden onChange={(e) => upload(e.target.files?.[0])} />
              <button className="btn" type="button" disabled={busy} onClick={() => file.current?.click()}>{data.theme.has_custom_banner ? 'Change picture' : 'Upload picture'}</button>
              <small className="muted"> A wide skyline on a see-through (transparent) PNG background, 1500 × 490 looks best (at least 1000 × 200), up to 3 MB. It sits along the bottom of the header, so keep the main shapes in the lower part.</small>
            </div>
          )}
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(220px, 1fr))', gap: 12 }}>
            <div className="field"><label htmlFor="th-title">Festive line</label><input id="th-title" className="input" maxLength={60} value={f.title} placeholder={preset?.title || 'Happy Diwali'} onChange={(e) => setF({ ...f, title: e.target.value })} /></div>
            <div className="field"><label htmlFor="th-link">Opens when tapped (optional)</label><input id="th-link" className="input" value={f.link ?? ''} placeholder="/guide or https://…" onChange={(e) => setF({ ...f, link: e.target.value })} /></div>
            <div className="field"><label htmlFor="th-top">Top colour</label><input id="th-top" type="color" className="input" value={f.top || preset?.top || '#7a1f0e'} onChange={(e) => setF({ ...f, top: e.target.value })} /></div>
            <div className="field"><label htmlFor="th-bottom">Bottom colour</label><input id="th-bottom" type="color" className="input" value={f.bottom || preset?.bottom || '#e8590c'} onChange={(e) => setF({ ...f, bottom: e.target.value })} /></div>
            <div className="field"><label htmlFor="th-from">Show from – India time, optional</label><input id="th-from" type="datetime-local" className="input" value={f.from ?? ''} onChange={(e) => setF({ ...f, from: e.target.value })} /></div>
            <div className="field"><label htmlFor="th-until">Until – optional</label><input id="th-until" type="datetime-local" className="input" value={f.until ?? ''} onChange={(e) => setF({ ...f, until: e.target.value })} /></div>
          </div>
          <div style={{ display: 'flex', gap: 16, flexWrap: 'wrap' }}>
            <label className="check"><input type="checkbox" checked={f.app} onChange={(e) => setF({ ...f, app: e.target.checked })} /> App</label>
            <label className="check"><input type="checkbox" checked={f.web} onChange={(e) => setF({ ...f, web: e.target.checked })} /> Website</label>
            <label className="check"><input type="checkbox" checked={f.garland ?? preset?.garland ?? false} onChange={(e) => setF({ ...f, garland: e.target.checked })} /> Marigold garland</label>
          </div>
          {image && (
            <div className="field">
              <label>Preview – app home</label>
              <div className="theme-preview" style={{ background: `linear-gradient(180deg, ${f.top || preset?.top || '#7a1f0e'}, ${f.bottom || preset?.bottom || '#e8590c'})` }}>
                {(f.garland ?? preset?.garland) && <div className="theme-preview-garland" style={{ backgroundImage: `url("${GARLAND}")` }} />}
                <div className="theme-preview-me"><span className="theme-preview-dot">AB</span><div><small>Namaste 🙏</small><b>Member name</b><small>ABVP-TS-HYD-000001</small></div></div>
                {(f.title || preset?.title) && <div className="theme-preview-line">✦ {f.title || preset?.title} ✦</div>}
                <img src={image} alt="" />
                {f.preset !== 'custom' && <div style={{ height: 10, background: data.theme.ground ?? '#3a1206', marginTop: -2 }} />}
              </div>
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
