import { useEffect, useRef, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { Empty, ErrorBox, Skeleton } from '../components/ui'
import { AdInsightsDialog, AdsOverview } from '../components/AdInsights'

/** Google's public test units for native ads: they always show a test ad, never real ones. */
const GOOGLE_TEST_UNITS = {
  android_feed: 'ca-app-pub-3940256099942544/2247696110',
  android_reels: 'ca-app-pub-3940256099942544/1044960115',
  ios_feed: 'ca-app-pub-3940256099942544/3986624511',
  ios_reels: 'ca-app-pub-3940256099942544/2521693316',
}

interface AdMob { enabled: boolean; android_feed: string | null; android_reels: string | null; ios_feed: string | null; ios_reels: string | null }
interface Settings { enabled: boolean; feed_every: number; reels_every: number; per_person_daily: number; google_every: number; admob: AdMob }
interface Ad {
  id: number; advertiser: string; body: string | null; media_type: 'none' | 'image' | 'video'; media_url: string | null
  link_url: string | null; cta_label: string | null; placement: 'feed' | 'reels' | 'both'
  is_active: boolean; live: boolean; starts_at: string | null; ends_at: string | null; impressions: number; clicks: number
  status: Status; max_views: number | null; completed_at: string | null
}
type Status = 'showing' | 'scheduled' | 'paused' | 'ended' | 'views_reached' | 'completed'
const STATUS: Record<Status, [string, string]> = {
  showing: ['Showing', 'ok'],
  scheduled: ['Scheduled', 'info'],
  paused: ['Paused', 'mute'],
  ended: ['Ended – end date passed', 'mute'],
  views_reached: ['Ended – view limit reached', 'mute'],
  completed: ['Completed', 'mute'],
}
interface Data { settings: Settings; ctas: string[]; ads: Ad[] }

const PLACES: Record<Ad['placement'], string> = { both: 'Community and reels', feed: 'Community feed only', reels: 'Reels only' }
const NETWORKS = [
  { name: 'Google AdMob', short: 'G', color: '#4285F4', link: 'https://admob.google.com', linkLabel: 'Open AdMob',
    how: 'The main network. Paste your Native advanced ad unit IDs below. Facebook and AppLovin run through it.' },
  { name: 'Facebook (Meta Audience Network)', short: 'f', color: '#1877F2', link: 'https://business.facebook.com/pub/start', linkLabel: 'Open Meta Audience Network',
    how: 'Create Native placements for Android and iPhone, then add them in AdMob → Mediation → your group → Add ad source → Meta Audience Network.' },
  { name: 'AppLovin', short: 'A', color: '#0B1F3B', link: 'https://dash.applovin.com', linkLabel: 'Open AppLovin',
    how: 'Copy your SDK key and ad unit IDs, then add them in AdMob → Mediation → your group → Add ad source → AppLovin.' },
]

/** Pages inside ABVP Connect an ad's button can open (the app opens its own screen; the website its page). */
const APP_PAGES: { path: string; label: string; cta: string }[] = [
  { path: '/promote?kind=business', label: '📣 Promote your business (Android app + website)', cta: 'Advertise now' },
  { path: '/promote', label: '📣 Create a promotion – choose type (Android app + website)', cta: 'Promote now' },
  { path: '/promote?kind=post', label: '🚀 Boost a post or reel (Android app + website)', cta: 'Promote now' },
  { path: '/promote?kind=profile', label: '👤 Boost your profile (Android app + website)', cta: 'Promote now' },
  { path: '/promote?kind=birthday', label: '🎂 Birthday wishes (Android app + website)', cta: 'Promote now' },
  { path: '/promote?kind=event', label: '🎟️ Promote an event (Android app + website)', cta: 'Promote now' },
  { path: '/community/new', label: '✍️ New post / upload a reel', cta: 'Post now' },
  { path: '/reels', label: '🎬 Reels', cta: 'Watch reels' },
  { path: '/live', label: '🔴 Live stream', cta: 'Watch live' },
  { path: '/events', label: '📅 Events', cta: 'See events' },
  { path: '/me/edit', label: '📝 Edit profile', cta: 'Update profile' },
  { path: '/me/journey', label: '🧭 ABVP journey form', cta: 'Open' },
  { path: '/me/qr', label: '▦ My QR code', cta: 'Open' },
]
const SITE = 'https://abvpconnect.org'
const appPageOf = (url: string) => {
  try {
    const u = new URL(url)
    if (!['abvpconnect.org', 'www.abvpconnect.org'].includes(u.hostname)) return null
    return APP_PAGES.find((p) => p.path === u.pathname + u.search) ?? null
  } catch { return null }
}

const local = (iso: string | null) => (iso ? new Date(new Date(iso).getTime() - new Date().getTimezoneOffset() * 60000).toISOString().slice(0, 16) : '')

/** Admin → Ads: sponsored posts between Community posts and reels, plus Google AdMob. */
export default function Ads() {
  const { data, error, reload } = useFetch<Data>('/admin/ads')
  const [editing, setEditing] = useState<Ad | 'new' | null>(null)
  const [insights, setInsights] = useState<number | null>(null)

  return (
    <main className="content">
      <div className="page-head">
        <h1>Ads</h1>
        <button className="btn primary" onClick={() => setEditing('new')}>+ New ad</button>
      </div>
      <ErrorBox error={error} />
      {!data && !error && <Skeleton rows={5} />}
      {data && (
        <div style={{ display: 'grid', gap: 16, maxWidth: 980 }}>
          <AdsOverview />
          <AdSettings s={data.settings} onSaved={reload} />
          {editing && <AdForm ad={editing === 'new' ? null : editing} ctas={data.ctas} onClose={() => setEditing(null)} onSaved={() => { setEditing(null); reload() }} />}
          <section className="card settings-card">
            <h3 style={{ margin: '0 0 4px' }}>Your sponsored posts</h3>
            <p className="muted" style={{ margin: '0 0 12px' }}>Shown as “Sponsored” posts in turn, after paid promotions. Each person sees one ad at most the daily limit set above; after that the slot goes to the next ad, then Google (if switched on), or is skipped.</p>
            {data.ads.length === 0 ? <Empty>No ads yet. Click “+ New ad”.</Empty> : (
              <div className="ad-list">
                {data.ads.map((a) => (
                  <div key={a.id} className="ad-row">
                    <div className="ad-thumb">
                      {a.media_type === 'image' && a.media_url && <img src={a.media_url} alt="" />}
                      {a.media_type === 'video' && a.media_url && <video src={a.media_url} muted preload="metadata" />}
                      {a.media_type === 'none' && <span>Aa</span>}
                    </div>
                    <div style={{ minWidth: 0 }}>
                      <div style={{ display: 'flex', gap: 8, alignItems: 'center', flexWrap: 'wrap' }}>
                        <b>{a.advertiser}</b>
                        <span className={`pill ${STATUS[a.status][1]}`}>{STATUS[a.status][0]}</span>
                        <span className="pill info">{PLACES[a.placement]}</span>
                      </div>
                      {a.body && <p className="muted ad-body">{a.body}</p>}
                      <p className="muted" style={{ margin: 0, fontSize: 13 }}>
                        {a.impressions.toLocaleString()}{a.max_views ? ` / ${a.max_views.toLocaleString()}` : ''} views · {a.clicks.toLocaleString()} clicks
                        {a.impressions > 0 && ` · ${((a.clicks / a.impressions) * 100).toFixed(1)}% clicked`}
                        {a.ends_at && ` · ends ${new Date(a.ends_at).toLocaleDateString()}`}
                      </p>
                    </div>
                    <div className="toolbar" style={{ margin: 0 }}>
                      <button className="btn" onClick={() => setInsights(a.id)}>Insights</button>
                      <button className="btn" onClick={() => setEditing(a)}>Edit</button>
                      <CompleteButton ad={a} onDone={reload} />
                    </div>
                  </div>
                ))}
              </div>
            )}
          </section>
          {insights !== null && <AdInsightsDialog id={insights} onClose={() => setInsights(null)} />}
        </div>
      )}
    </main>
  )
}

/** Stops an ad for good ("Completed"), or shows a completed ad again. */
function CompleteButton({ ad, onDone }: { ad: Ad; onDone: () => void }) {
  const [busy, setBusy] = useState(false)
  const done = ad.status === 'completed'
  async function go() {
    if (!done && !window.confirm(`Mark “${ad.advertiser}” as completed? It stops showing in the app and website at once.`)) return
    setBusy(true)
    try { await api.post(`/admin/ads/${ad.id}/complete`, { completed: !done }); onDone() } catch (x) { window.alert(x instanceof Error ? x.message : 'Could not save.') } finally { setBusy(false) }
  }
  return <button className={`btn ${done ? '' : 'primary'}`} disabled={busy} onClick={go}>{busy ? '…' : done ? 'Show again' : '✓ Mark completed'}</button>
}

function AdSettings({ s, onSaved }: { s: Settings; onSaved: () => void }) {
  const [f, setF] = useState<Settings>(s)
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  useEffect(() => setF(s), [s])
  const unit = (k: keyof AdMob, label: string) => (
    <div className="field">
      <label htmlFor={`am-${k}`}>{label}</label>
      <input className="input" id={`am-${k}`} placeholder="ca-app-pub-0000000000000000/0000000000" value={(f.admob[k] as string) ?? ''}
        onChange={(e) => setF({ ...f, admob: { ...f.admob, [k]: e.target.value.trim() || null } })} />
    </div>
  )

  async function save() {
    setBusy(true); setErr(null); setMsg('')
    try { await api.put('/admin/ads/settings', f); setMsg('Saved. Apps and the website use it the next time Community opens.'); onSaved() } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <section className="card settings-card">
      <h3 style={{ margin: '0 0 4px' }}>Where and how often</h3>
      <label className="check" style={{ margin: '8px 0 12px' }}>
        <input type="checkbox" checked={f.enabled} onChange={(e) => setF({ ...f, enabled: e.target.checked })} />
        <span><b>Show ads</b> in Community and reels (app and website)</span>
      </label>
      <div className="grid2" style={{ gridTemplateColumns: '1fr 1fr' }}>
        <div className="field">
          <label htmlFor="ad-feed">Community feed: one ad after every</label>
          <select className="input" id="ad-feed" value={f.feed_every} onChange={(e) => setF({ ...f, feed_every: +e.target.value })}>
            {[2, 3, 4, 5, 6, 8, 10, 15, 20].map((n) => <option key={n} value={n}>{n} posts</option>)}
          </select>
        </div>
        <div className="field">
          <label htmlFor="ad-reels">Reels: one ad after every</label>
          <select className="input" id="ad-reels" value={f.reels_every} onChange={(e) => setF({ ...f, reels_every: +e.target.value })}>
            {[2, 3, 4, 5, 6, 8, 10].map((n) => <option key={n} value={n}>{n} reels</option>)}
          </select>
        </div>
        <div className="field">
          <label htmlFor="ad-cap">Same ad to one person, at most</label>
          <select className="input" id="ad-cap" value={f.per_person_daily} onChange={(e) => setF({ ...f, per_person_daily: +e.target.value })}>
            {[1, 2, 3, 4, 5, 8, 10, 20].map((n) => <option key={n} value={n}>{n === 1 ? 'once a day' : `${n} times a day`}</option>)}
          </select>
          <small className="muted">After that, they get the next ad, then Google.</small>
        </div>
        <div className="field">
          <label htmlFor="ad-google">Google ads</label>
          <select className="input" id="ad-google" value={f.google_every} onChange={(e) => setF({ ...f, google_every: +e.target.value })}>
            <option value={0}>Only when no other ad is left</option>
            {[2, 3, 4, 5].map((n) => <option key={n} value={n}>{`Every ${n === 2 ? '2nd' : n === 3 ? '3rd' : `${n}th`} ad slot`}</option>)}
          </select>
          <small className="muted">Needs “Fill empty slots with ad network ads” below.</small>
        </div>
      </div>

      <h4 style={{ margin: '18px 0 4px' }}>Ad networks <span className="muted" style={{ fontWeight: 400 }}>(app only)</span></h4>
      <p className="muted" style={{ margin: '0 0 8px', fontSize: 13 }}>
        Fills a slot with a paid ad when none of your own ads fits. Google AdMob asks every network below for each slot and shows whichever pays most,
        so Facebook and AppLovin are set up inside AdMob (Mediation), not here. Needs the app build with your AdMob app ID.
      </p>
      <label className="check" style={{ margin: '4px 0 10px' }}>
        <input type="checkbox" checked={f.admob.enabled} onChange={(e) => setF({ ...f, admob: { ...f.admob, enabled: e.target.checked } })} />
        <span>Fill empty slots with ad network ads (Google, Facebook, AppLovin)</span>
      </label>
      <div className="ad-networks">
        {NETWORKS.map((n) => (
          <div key={n.name} className="ad-network">
            <span className="ad-network-logo" style={{ background: n.color }}>{n.short}</span>
            <div style={{ minWidth: 0 }}>
              <b>{n.name}</b>
              <span className={`pill ${f.admob.enabled ? 'ok' : 'mute'}`} style={{ marginLeft: 8 }}>{f.admob.enabled ? 'In the app' : 'Off'}</span>
              <p className="muted" style={{ margin: '4px 0 0', fontSize: 13 }}>{n.how}</p>
              <a href={n.link} target="_blank" rel="noreferrer" style={{ fontSize: 13, fontWeight: 600 }}>{n.linkLabel} ↗</a>
            </div>
          </div>
        ))}
      </div>
      {f.admob.enabled && (
        <div className="grid2" style={{ gridTemplateColumns: '1fr 1fr' }}>
          {unit('android_feed', 'Android – Community ad unit')}
          {unit('ios_feed', 'iPhone – Community ad unit')}
          {unit('android_reels', 'Android – Reels ad unit')}
          {unit('ios_reels', 'iPhone – Reels ad unit')}
        </div>
      )}
      {f.admob.enabled && (
        <p className="muted" style={{ fontSize: 13 }}>
          Testing? Until the app is built with your own AdMob app ID, only Google's test ad units work.{' '}
          <button type="button" className="btn small" onClick={() => setF({ ...f, admob: { ...f.admob, ...GOOGLE_TEST_UNITS } })}>Fill Google test IDs</button>
          {' '}Replace them with your own Native ad units before release.
        </p>
      )}
      <ErrorBox error={err} />
      {msg && <p className="ok-text">{msg}</p>}
      <div className="toolbar"><button className="btn primary" disabled={busy} onClick={save}>{busy ? 'Saving…' : 'Save'}</button></div>
    </section>
  )
}

function AdForm({ ad, ctas, onClose, onSaved }: { ad: Ad | null; ctas: string[]; onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({
    advertiser: ad?.advertiser ?? '', body: ad?.body ?? '', link_url: ad?.link_url ?? '', cta_label: ad?.cta_label ?? 'Learn more',
    placement: ad?.placement ?? 'both', is_active: ad?.is_active ?? true, starts_at: local(ad?.starts_at ?? null), ends_at: local(ad?.ends_at ?? null),
    max_views: ad?.max_views ? String(ad.max_views) : '',
  })
  const [opens, setOpens] = useState<'web' | 'app'>(ad?.link_url && appPageOf(ad.link_url) ? 'app' : 'web')
  const [file, setFile] = useState<File | null>(null)
  const [preview, setPreview] = useState<string | null>(ad?.media_url ?? null)
  const [kind, setKind] = useState<Ad['media_type']>(ad?.media_type ?? 'none')
  const [remove, setRemove] = useState(false)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const input = useRef<HTMLInputElement>(null)

  function pick(x: File | undefined) {
    if (!x) return
    setFile(x); setRemove(false)
    setKind(x.type.startsWith('video/') ? 'video' : 'image')
    setPreview(URL.createObjectURL(x))
  }

  async function save() {
    setBusy(true); setErr(null)
    const form = new FormData()
    form.append('advertiser', f.advertiser)
    form.append('body', f.body)
    form.append('link_url', f.link_url)
    form.append('cta_label', f.cta_label)
    form.append('placement', f.placement)
    form.append('is_active', f.is_active ? '1' : '0')
    if (f.starts_at) form.append('starts_at', new Date(f.starts_at).toISOString())
    if (f.ends_at) form.append('ends_at', new Date(f.ends_at).toISOString())
    if (f.max_views.trim()) form.append('max_views', f.max_views.trim())
    if (file) form.append('media', file)
    if (remove) form.append('remove_media', '1')
    try { await api.post(ad ? `/admin/ads/${ad.id}` : '/admin/ads', form); onSaved() } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  async function del() {
    if (!ad || !window.confirm(`Delete the ad “${ad.advertiser}”? Its views and clicks are lost.`)) return
    setBusy(true)
    try { await api.del(`/admin/ads/${ad.id}`); onSaved() } catch (x) { setErr(x); setBusy(false) }
  }

  return (
    <section className="card settings-card ad-form">
      <div className="ad-form-grid">
        <div style={{ display: 'grid', gap: 12 }}>
          <h3 style={{ margin: 0 }}>{ad ? 'Edit ad' : 'New ad'}</h3>
          <div className="field">
            <label htmlFor="ad-adv">Shown as (name at the top)</label>
            <input className="input" id="ad-adv" maxLength={120} value={f.advertiser} placeholder="e.g. ABVP Telangana" onChange={(e) => setF({ ...f, advertiser: e.target.value })} />
          </div>
          <div className="field">
            <label htmlFor="ad-body">Text</label>
            <textarea className="input" id="ad-body" rows={3} maxLength={2000} value={f.body} onChange={(e) => setF({ ...f, body: e.target.value })} />
          </div>
          <div className="field">
            <label>Photo or video <span className="muted">(square or 4:5 photo; vertical 9:16 video for reels; up to 50 MB)</span></label>
            <input className="input" ref={input} type="file" accept="image/jpeg,image/png,image/webp,video/mp4,video/quicktime,video/webm" hidden onChange={(e) => pick(e.target.files?.[0])} />
            <div className="toolbar" style={{ margin: 0 }}>
              <button className="btn" type="button" onClick={() => input.current?.click()}>{preview && !remove ? 'Change' : 'Choose file'}</button>
              {preview && !remove && <button className="btn" type="button" onClick={() => { setRemove(true); setFile(null); setPreview(null); setKind('none') }}>Remove</button>}
            </div>
          </div>
          <div className="field">
            <label>Button opens</label>
            <div className="chips">
              <button type="button" className={`chip ${opens === 'web' ? 'on' : ''}`} onClick={() => { setOpens('web'); if (appPageOf(f.link_url)) setF({ ...f, link_url: '' }) }}>🌐 A website link</button>
              <button type="button" className={`chip ${opens === 'app' ? 'on' : ''}`} onClick={() => {
                setOpens('app')
                if (!appPageOf(f.link_url)) setF({ ...f, link_url: SITE + APP_PAGES[0].path, cta_label: APP_PAGES[0].cta })
              }}>📱 A page in ABVP Connect</button>
            </div>
          </div>
          <div className="grid2" style={{ gridTemplateColumns: '1.4fr 1fr' }}>
            {opens === 'web' ? (
              <div className="field">
                <label htmlFor="ad-link">Button link <span className="muted">(optional)</span></label>
                <input className="input" id="ad-link" type="url" placeholder="https://" value={f.link_url} onChange={(e) => setF({ ...f, link_url: e.target.value })} />
              </div>
            ) : (
              <div className="field">
                <label htmlFor="ad-page">Page</label>
                <select className="input" id="ad-page" value={appPageOf(f.link_url)?.path ?? APP_PAGES[0].path}
                  onChange={(e) => { const pg = APP_PAGES.find((x) => x.path === e.target.value)!; setF({ ...f, link_url: SITE + pg.path, cta_label: pg.cta }) }}>
                  {APP_PAGES.map((p) => <option key={p.path} value={p.path}>{p.label}</option>)}
                </select>
                <small className="muted">Opens inside the app (and on the website). Promote ads are never shown in the iPhone app, because of Apple's payment rules.</small>
              </div>
            )}
            <div className="field">
              <label htmlFor="ad-cta">Button text</label>
              <select className="input" id="ad-cta" value={f.cta_label} onChange={(e) => setF({ ...f, cta_label: e.target.value })}>
                {ctas.map((c) => <option key={c}>{c}</option>)}
              </select>
            </div>
          </div>
          <div className="field">
            <label>Show in</label>
            <div className="chips">
              {(Object.keys(PLACES) as Ad['placement'][]).map((p) => (
                <button key={p} type="button" className={`chip ${f.placement === p ? 'on' : ''}`} onClick={() => setF({ ...f, placement: p })}>{PLACES[p]}</button>
              ))}
            </div>
          </div>
          <div className="grid2" style={{ gridTemplateColumns: '1fr 1fr' }}>
            <div className="field"><label htmlFor="ad-from">Start <span className="muted">(optional)</span></label><input className="input" id="ad-from" type="datetime-local" value={f.starts_at} onChange={(e) => setF({ ...f, starts_at: e.target.value })} /></div>
            <div className="field"><label htmlFor="ad-to">End <span className="muted">(optional)</span></label><input className="input" id="ad-to" type="datetime-local" value={f.ends_at} onChange={(e) => setF({ ...f, ends_at: e.target.value })} /></div>
          </div>
          <div className="field">
            <label htmlFor="ad-max">Stop after this many views <span className="muted">(optional)</span></label>
            <input className="input" id="ad-max" type="number" min={1} inputMode="numeric" placeholder="e.g. 5000 – leave empty for no limit" value={f.max_views}
              onChange={(e) => setF({ ...f, max_views: e.target.value.replace(/\D/g, '') })} />
            {ad && <small className="muted">{ad.impressions.toLocaleString()} views so far. The ad stops on its own at the end date or this many views, whichever comes first.</small>}
          </div>
          <label className="check"><input type="checkbox" checked={f.is_active} onChange={(e) => setF({ ...f, is_active: e.target.checked })} /><span>Active</span></label>
          <ErrorBox error={err} />
          <div className="toolbar" style={{ margin: 0 }}>
            <button className="btn primary" disabled={busy || !f.advertiser.trim()} onClick={save}>{busy ? 'Saving…' : ad ? 'Save changes' : 'Create ad'}</button>
            <button className="btn" disabled={busy} onClick={onClose}>Cancel</button>
            {ad && <button className="btn danger" disabled={busy} onClick={del} style={{ marginLeft: 'auto' }}>Delete</button>}
          </div>
        </div>
        <div>
          <p className="muted" style={{ margin: '0 0 6px', fontSize: 13 }}>Preview</p>
          <div className="ad-preview">
            <div className="ad-preview-head"><span className="ad-preview-av">{(f.advertiser || 'A').slice(0, 1).toUpperCase()}</span><div><b>{f.advertiser || 'Advertiser'}</b><small>Sponsored</small></div></div>
            {f.body && <p className="ad-preview-text">{f.body}</p>}
            {preview && kind === 'image' && <img src={preview} alt="" />}
            {preview && kind === 'video' && <video src={preview} muted autoPlay loop playsInline />}
            {f.link_url && <div className="ad-preview-cta">{f.cta_label} ›</div>}
          </div>
        </div>
      </div>
    </section>
  )
}
