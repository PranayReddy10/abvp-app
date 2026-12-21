import { useRef, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Data { logo_url: string | null; logo_version: string | null; app_icon: string }

const ICONS: { id: string; name: string; note: string }[] = [
  { id: 'default', name: 'Default', note: 'Saffron' },
  { id: 'night', name: 'Night', note: 'Navy blue' },
  { id: 'tiranga', name: 'Tiranga', note: 'Independence / Republic Day' },
  { id: 'utsav', name: 'Utsav', note: 'Festivals and conferences' },
  { id: 'adhiveshan', name: 'Adhiveshan', note: '72nd Rashtriya Adhiveshan, Dec 2026' },
]

/**
 * Logo shown inside the app and on the website (uploaded here, no new app build),
 * and which built-in home-screen icon the app uses.
 */
export default function BrandingSettings() {
  const { data, error, reload } = useFetch<Data>('/admin/branding')
  const file = useRef<HTMLInputElement>(null)
  const [busy, setBusy] = useState('')
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)

  async function run(label: string, fn: () => Promise<unknown>, done: string) {
    setBusy(label); setErr(null); setMsg('')
    try { await fn(); setMsg(done); reload() } catch (x) { setErr(x) } finally { setBusy('') }
  }

  function upload(f: File | undefined) {
    if (!f) return
    const form = new FormData()
    form.append('logo', f)
    run('logo', () => api.post('/admin/branding/logo', form), 'Logo saved. Apps pick it up the next time they open; the website on the next page load.')
    if (file.current) file.current.value = ''
  }

  function removeLogo() {
    if (!window.confirm('Go back to the built-in ABVP emblem?')) return
    run('remove', () => api.del('/admin/branding/logo'), 'Back to the built-in emblem.')
  }

  function pickIcon(id: string) {
    if (id === data?.app_icon) return
    run('icon', () => api.put('/admin/branding/icon', { app_icon: id }), 'App icon changed. Phones switch when the app is next opened (Android: after the app is closed).')
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Logo &amp; app icon</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>The logo inside the app and on the website, and the icon on people's home screen.</p>
        </div>
      </div>
      <ErrorBox error={error ?? err} />
      {!data && !error && <Skeleton rows={3} />}
      {data && (
        <>
          <h4 style={{ margin: '6px 0 8px' }}>Logo</h4>
          <div className="brand-logo-row">
            <div className="brand-logo-preview">
              <img src={data.logo_url ?? '/abvp-emblem-r.png?v=3'} alt="Current logo" />
            </div>
            <div>
              <p style={{ margin: '0 0 6px' }}><b>{data.logo_url ? 'Your uploaded logo' : 'Built-in ABVP emblem'}</b></p>
              <p className="muted" style={{ margin: '0 0 10px', fontSize: 13 }}>
                Shown on the opening screen, sign-in, the conference header, the update screen, the profile QR and the website header.
                Use a square PNG, at least 512 × 512 pixels, up to 2 MB. It is shown in a circle.
              </p>
              <input ref={file} type="file" accept="image/png,image/jpeg,image/webp" hidden onChange={(e) => upload(e.target.files?.[0])} />
              <div className="toolbar" style={{ margin: 0 }}>
                <button className="btn primary" disabled={!!busy} onClick={() => file.current?.click()}>{busy === 'logo' ? 'Uploading…' : data.logo_url ? 'Change logo' : 'Upload logo'}</button>
                {data.logo_url && <button className="btn" disabled={!!busy} onClick={removeLogo}>{busy === 'remove' ? 'Removing…' : 'Use built-in emblem'}</button>}
              </div>
            </div>
          </div>

          <h4 style={{ margin: '22px 0 8px' }}>Home-screen app icon</h4>
          <div className="brand-icons">
            {ICONS.map((i) => (
              <button key={i.id} type="button" className={`brand-icon${data.app_icon === i.id ? ' on' : ''}`} disabled={!!busy} onClick={() => pickIcon(i.id)} aria-pressed={data.app_icon === i.id}>
                <img src={`/app-icons/app-icon-${i.id}.png?v=3`} alt="" />
                <b>{i.name}</b>
                <small className="muted">{i.note}</small>
                {data.app_icon === i.id && <span className="pill ok">In use</span>}
              </button>
            ))}
          </div>
          <p className="muted" style={{ fontSize: 13, marginTop: 10 }}>
            Phones only allow icons that are built into the app, so these are the choices (a new design needs a new app build).
            The change reaches people the next time they open the app: on iPhone it shows a short "You have changed the icon" message;
            on Android the icon changes after they close the app. Works on app builds that include this update.
          </p>
          {msg && <p className="muted">{msg}</p>}
        </>
      )}
    </section>
  )
}
