import { useEffect, useState, type FormEvent } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Site {
  ga_id: string | null; google_verification: string | null; bing_verification: string | null
  firebase_api_key: string | null; firebase_project_id: string | null; firebase_sender_id: string | null
  firebase_android_app_id: string | null; firebase_ios_app_id: string | null; firebase_ios_api_key: string | null
}
const EMPTY = { ga_id: '', google_verification: '', bing_verification: '', firebase_api_key: '', firebase_project_id: '', firebase_sender_id: '', firebase_android_app_id: '', firebase_ios_app_id: '', firebase_ios_api_key: '' }
type Form = typeof EMPTY
const PACKAGE = 'com.abvp.connect'

/** Reads google-services.json (Android) or GoogleService-Info.plist (iPhone) pasted from Firebase. */
function fromFirebaseFile(text: string): Partial<Form> | string {
  const t = text.trim()
  if (t.startsWith('{')) {
    try {
      const j = JSON.parse(t)
      type Client = { client_info?: { mobilesdk_app_id?: string; android_client_info?: { package_name?: string } }; api_key?: { current_key?: string }[] }
      const clients: Client[] = j.client ?? []
      const c = clients.find((x) => x?.client_info?.android_client_info?.package_name === PACKAGE) ?? clients[0]
      if (!c) return 'No Android app found in this file.'
      const pkg = c.client_info?.android_client_info?.package_name
      if (pkg && pkg !== PACKAGE) return `This file is for ${pkg}. Add an Android app with package ${PACKAGE} in Firebase and download its file.`
      return {
        firebase_project_id: j.project_info?.project_id ?? '',
        firebase_sender_id: j.project_info?.project_number ?? '',
        firebase_android_app_id: c.client_info?.mobilesdk_app_id ?? '',
        firebase_api_key: c.api_key?.[0]?.current_key ?? '',
      }
    } catch { return 'That is not a valid google-services.json.' }
  }
  if (t.includes('GOOGLE_APP_ID')) {
    const v = (k: string) => t.match(new RegExp(`<key>${k}</key>\\s*<string>([^<]+)</string>`))?.[1] ?? ''
    // The iPhone file has its own API key: keep it apart from Android's.
    const bundle = v('BUNDLE_ID')
    if (bundle && bundle !== PACKAGE) return `This file is for ${bundle}. Add an iOS app with bundle ID ${PACKAGE} in Firebase and download its file.`
    return { firebase_ios_app_id: v('GOOGLE_APP_ID'), firebase_ios_api_key: v('API_KEY'), firebase_project_id: v('PROJECT_ID'), firebase_sender_id: v('GCM_SENDER_ID') }
  }
  return 'Paste the whole google-services.json (Android) or GoogleService-Info.plist (iPhone).'
}

/** Settings → Website: Google Analytics and search-engine verification. The website reads these at start. */
export default function WebsiteSettings() {
  const { data, error, reload } = useFetch<Site>('/admin/settings/website')
  const [f, setF] = useState<Form>(EMPTY)
  const [paste, setPaste] = useState({ android: '', ios: '' })
  const [pasteMsg, setPasteMsg] = useState({ android: '', ios: '' })
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')
  useEffect(() => { if (data) setF(Object.fromEntries(Object.keys(EMPTY).map((k) => [k, (data as unknown as Record<string, string | null>)[k] ?? ''])) as Form) }, [data])
  if (!data) return <section className="card settings-card"><h3 style={{ margin: 0 }}>Website</h3><ErrorBox error={error} />{!error && <Skeleton rows={3} />}</section>

  async function save(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/settings/website', Object.fromEntries(Object.entries({ ...f, ga_id: f.ga_id.trim().toUpperCase() }).map(([k, v]) => [k, v.trim() || null])))
      setMsg('Saved. The website picks it up the next time a page is opened.')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <form className="card settings-card" onSubmit={save}>
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Website – analytics and Google</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Google Analytics for abvpconnect.org, and the codes Google and Bing give you to prove you own the site.</p>
        </div>
        <div style={{ display: 'grid', gap: 6, justifyItems: 'end' }}>
          <span className={`pill ${data.ga_id ? 'ok' : 'warn'}`}>{data.ga_id ? 'Website analytics on' : 'Website analytics off'}</span>
          <span className={`pill ${data.firebase_api_key && data.firebase_android_app_id ? 'ok' : 'warn'}`}>{data.firebase_api_key && data.firebase_android_app_id ? 'App analytics on' : 'App analytics off'}</span>
        </div>
      </div>
      <div className="field"><label htmlFor="ga">Google Analytics Measurement ID</label>
        <input id="ga" className="input" placeholder="G-ABC123XYZ" value={f.ga_id} onChange={(e) => setF({ ...f, ga_id: e.target.value })} />
        <small className="muted">From Firebase → Project settings → Your apps → Web app (measurementId), or Google Analytics → Admin → Data streams → Web. Leave empty to switch analytics off.</small>
      </div>
      <div className="field"><label htmlFor="gv">Google Search Console verification (HTML tag)</label>
        <input id="gv" className="input" placeholder='Paste the whole <meta name="google-site-verification" …> tag or just the code' value={f.google_verification} onChange={(e) => setF({ ...f, google_verification: e.target.value })} />
        <small className="muted">The DNS (TXT record) method in Hostinger is the most reliable; use this if you chose “HTML tag”.</small>
      </div>
      <div className="field"><label htmlFor="bv">Bing Webmaster verification (optional)</label>
        <input id="bv" className="input" placeholder="msvalidate.01 code" value={f.bing_verification} onChange={(e) => setF({ ...f, bing_verification: e.target.value })} />
      </div>
      <h4 style={{ margin: '10px 0 0' }}>App analytics (Firebase)</h4>
      <p className="muted" style={{ margin: 0, fontSize: 13.5 }}>Firebase → Project settings → Your apps. Download each app's file, open it, copy everything and paste it in its box. Paste both, then press Save. The app picks it up at its next start – no new app build needed.</p>
      <div className="grid2" style={{ gap: 10 }}>
        {(['android', 'ios'] as const).map((kind) => (
          <div className="field" key={kind}>
            <label htmlFor={`paste-${kind}`}>{kind === 'android' ? <>Android – <b>google-services.json</b></> : <>iPhone – <b>GoogleService-Info.plist</b></>}</label>
            <textarea id={`paste-${kind}`} className="input" rows={3}
              placeholder={kind === 'android' ? 'Paste google-services.json here' : 'Paste GoogleService-Info.plist here'}
              value={paste[kind]}
              onChange={(e) => {
                const text = e.target.value
                setPaste((x) => ({ ...x, [kind]: text }))
                if (!text.trim()) { setPasteMsg((x) => ({ ...x, [kind]: '' })); return }
                const isIos = text.includes('GOOGLE_APP_ID')
                const r = (kind === 'ios') !== isIos
                  ? `This looks like the ${isIos ? 'iPhone' : 'Android'} file – paste it in the other box.`
                  : fromFirebaseFile(text)
                if (typeof r === 'string') setPasteMsg((x) => ({ ...x, [kind]: r }))
                else {
                  setF((x) => ({ ...x, ...Object.fromEntries(Object.entries(r).filter(([, v]) => v)) }))
                  setPasteMsg((x) => ({ ...x, [kind]: '✓ Filled in below – press Save.' }))
                }
              }} />
            {pasteMsg[kind] && <small className="muted">{pasteMsg[kind]}</small>}
          </div>
        ))}
      </div>
      <div className="grid2" style={{ gap: 10 }}>
        <div className="field"><label htmlFor="fk">Android API key</label><input id="fk" className="input" placeholder="AIza…" value={f.firebase_api_key} onChange={(e) => setF({ ...f, firebase_api_key: e.target.value })} /></div>
        <div className="field"><label htmlFor="fp">Project ID</label><input id="fp" className="input" placeholder="abvp-connect" value={f.firebase_project_id} onChange={(e) => setF({ ...f, firebase_project_id: e.target.value })} /></div>
        <div className="field"><label htmlFor="fs">Sender ID (project number)</label><input id="fs" className="input" placeholder="1234567890" value={f.firebase_sender_id} onChange={(e) => setF({ ...f, firebase_sender_id: e.target.value })} /></div>
        <div className="field"><label htmlFor="fa">Android app ID</label><input id="fa" className="input" placeholder="1:123…:android:abc…" value={f.firebase_android_app_id} onChange={(e) => setF({ ...f, firebase_android_app_id: e.target.value })} /></div>
        <div className="field"><label htmlFor="fi">iPhone app ID</label><input id="fi" className="input" placeholder="1:123…:ios:abc…" value={f.firebase_ios_app_id} onChange={(e) => setF({ ...f, firebase_ios_app_id: e.target.value })} /></div>
        <div className="field"><label htmlFor="fik">iPhone API key</label><input id="fik" className="input" placeholder="AIza… (from GoogleService-Info.plist)" value={f.firebase_ios_api_key} onChange={(e) => setF({ ...f, firebase_ios_api_key: e.target.value })} /></div>
      </div>
      {msg && <div className="notice" role="status">{msg}</div>}
      <ErrorBox error={err} />
      <div><button className="btn primary" disabled={busy}>{busy ? 'Saving…' : 'Save'}</button></div>
    </form>
  )
}
