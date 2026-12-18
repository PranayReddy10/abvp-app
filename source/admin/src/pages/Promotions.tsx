import { useEffect, useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { Empty, ErrorBox, Skeleton } from '../components/ui'
import { AdInsightsDialog } from '../components/AdInsights'

interface KindSet { key: string; label: string; about: string; enabled: boolean; cpm: number; min_per_day: number }
interface Settings { enabled: boolean; ios_button: boolean; max_days: number; kinds: Record<string, KindSet>; cashfree: { mode: 'sandbox' | 'production'; app_id: string | null; has_secret: boolean } }
interface Preview { advertiser: string; body: string | null; media_type: string; media_url: string | null; link_url: string | null; cta_label: string | null }
interface Promo {
  id: number; kind: string; kind_label: string; status: string; review_note: string | null; payment_status: string | null
  preview: Preview; tag_text: string | null; per_day: number; days: number | null; amount_rupees: number; audience_states: string[] | null
  views_total: number | null; impressions: number; clicks: number; starts_at: string | null; ends_at: string | null; paid_at: string | null; created_at: string
  owner: { name: string | null; member_id: string | null; username: string | null }; cf_order_id: string | null
}
interface Data { settings: Settings; counts: { in_review: number; live: number; refund_failed: number; earned_rupees: number }; promotions: Promo[] }

const TABS: [string, string][] = [['in_review', 'Waiting for check'], ['live', 'Approved'], ['rejected', 'Rejected'], ['unpaid', 'Not paid'], ['all', 'All']]
const STATUS: Record<string, [string, string]> = {
  unpaid: ['Not paid', 'mute'], in_review: ['Waiting for check', 'warn'], rejected: ['Rejected', 'bad'], showing: ['Live', 'ok'],
  scheduled: ['Starts soon', 'info'], paused: ['Paused', 'mute'], ended: ['Finished', 'mute'], views_reached: ['Finished', 'mute'], completed: ['Finished', 'mute'],
}
const ICON: Record<string, string> = { post: '🚀', profile: '👤', tag: '🏷️', birthday: '🎂', link: '🔗', business: '🏪', app: '📱', event: '📣' }
const rs = (n: number) => '₹' + n.toLocaleString('en-IN', { maximumFractionDigits: 2 })
const day = (iso: string | null) => (iso ? new Date(iso).toLocaleDateString('en-IN', { day: 'numeric', month: 'short' }) : '—')

/** Admin → Promotions: paid promotions from ads.abvpconnect.org — check, approve or refund; prices and Cashfree keys. */
export default function Promotions() {
  const [tab, setTab] = useState('in_review')
  const { data, error, reload } = useFetch<Data>(`/admin/promotions?status=${tab}`)
  const [showSettings, setShowSettings] = useState(false)
  const changed = () => { reload(); window.dispatchEvent(new Event('abvp:queue-changed')) }

  return (
    <main className="content">
      <div className="page-head">
        <h1>Promotions</h1>
        <button className="btn" onClick={() => setShowSettings(!showSettings)}>{showSettings ? 'Close settings' : '⚙ Prices and payments'}</button>
      </div>
      <p className="muted" style={{ marginTop: -8 }}>Paid promotions bought on <a href="https://ads.abvpconnect.org" target="_blank" rel="noreferrer">ads.abvpconnect.org</a>. Each one waits here until you approve it; rejecting refunds the customer in full.</p>
      <ErrorBox error={error} />
      {!data && !error && <Skeleton rows={5} />}
      {data && (
        <div style={{ display: 'grid', gap: 16, maxWidth: 1000 }}>
          {!data.settings.enabled && <div className="card" style={{ background: 'var(--warn-soft)' }}><b>Promotions are off.</b> Customers cannot create new ones. Turn them on in Prices and payments.</div>}
          {showSettings && <PromoSettings s={data.settings} onSaved={reload} />}
          <div className="promo-stats">
            <div className="card"><b>{data.counts.in_review}</b><span className="muted">Waiting for check</span></div>
            <div className="card"><b>{data.counts.live}</b><span className="muted">Approved</span></div>
            <div className="card"><b>{rs(data.counts.earned_rupees)}</b><span className="muted">Paid, not refunded</span></div>
            {data.counts.refund_failed > 0 && <div className="card" style={{ background: 'var(--bad-soft)' }}><b>{data.counts.refund_failed}</b><span>Refunds failed</span></div>}
          </div>
          <div className="chips">
            {TABS.map(([k, l]) => <button key={k} className={`btn small ${tab === k ? 'primary' : ''}`} onClick={() => setTab(k)}>{l}{k === 'in_review' && data.counts.in_review ? ` (${data.counts.in_review})` : ''}</button>)}
          </div>
          {data.promotions.length === 0 && <Empty>{tab === 'in_review' ? 'Nothing waiting. New paid promotions show here.' : 'No promotions here.'}</Empty>}
          {data.promotions.map((p) => <PromoRow key={p.id} p={p} onChanged={changed} />)}
        </div>
      )}
    </main>
  )
}

function PromoRow({ p, onChanged }: { p: Promo; onChanged: () => void }) {
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [rejecting, setRejecting] = useState(false)
  const [reason, setReason] = useState('')
  const [insights, setInsights] = useState(false)
  const [label, tone] = STATUS[p.status] ?? [p.status, 'mute']
  const run = async (fn: () => Promise<unknown>) => { setBusy(true); setErr(null); try { await fn(); onChanged() } catch (x) { setErr(x) } finally { setBusy(false) } }
  const who = p.owner.username ? '@' + p.owner.username : p.owner.member_id

  return (
    <section className="card promo-row">
      <div className="promo-pv">
        {p.kind === 'tag'
          ? <div className="promo-tag">🏷️ {p.tag_text}</div>
          : <div className="ad-preview">
            <div className="ad-preview-head"><span className="ad-preview-av">{p.kind === 'birthday' ? '🎂' : (p.preview.advertiser || '?').slice(0, 1)}</span><div><b>{p.preview.advertiser}</b><small>Sponsored</small></div></div>
            {p.preview.body && <p className="ad-preview-text">{p.preview.body}</p>}
            {p.preview.media_url && (p.preview.media_type === 'video' ? <video src={p.preview.media_url} muted controls playsInline /> : <img src={p.preview.media_url} alt="" />)}
            {p.preview.cta_label && <div className="ad-preview-cta">{p.preview.cta_label} ›</div>}
          </div>}
      </div>
      <div className="promo-info">
        <div style={{ display: 'flex', gap: 8, alignItems: 'center', flexWrap: 'wrap' }}>
          <b>{ICON[p.kind]} {p.kind_label}</b><span className={`pill ${tone}`}>{label}</span>
          {p.payment_status === 'refunded' && <span className="pill mute">Refunded</span>}
          {p.payment_status === 'refund_failed' && <span className="pill bad">Refund failed</span>}
        </div>
        <div className="muted">By <b style={{ color: 'var(--text)' }}>{p.owner.name ?? 'Member'}</b>{who ? ` · ${who}` : ''}</div>
        <dl className="promo-dl">
          <dt>Paid</dt><dd>{rs(p.amount_rupees)} <span className="muted">({rs(p.per_day)} × {p.days} days{p.paid_at ? `, ${day(p.paid_at)}` : ''})</span></dd>
          {p.kind !== 'tag' && <><dt>Audience</dt><dd>{p.audience_states?.length ? p.audience_states.join(', ') : 'All states'}</dd></>}
          <dt>Runs</dt><dd>{p.starts_at ? `${day(p.starts_at)} – ${day(p.ends_at)}` : 'From approval'}</dd>
          {p.preview.link_url && <><dt>Link</dt><dd><a href={p.preview.link_url} target="_blank" rel="noreferrer noopener">{p.preview.link_url}</a></dd></>}
          {p.kind !== 'tag' && p.impressions > 0 && <><dt>Delivered</dt><dd>{p.impressions.toLocaleString('en-IN')}{p.views_total ? ` / ${p.views_total.toLocaleString('en-IN')}` : ''} views · {p.clicks} taps</dd></>}
          {p.review_note && <><dt>Reason</dt><dd>{p.review_note}</dd></>}
          {p.cf_order_id && <><dt>Order</dt><dd className="muted">{p.cf_order_id}</dd></>}
        </dl>
        <ErrorBox error={err} />
        {rejecting ? (
          <div style={{ display: 'grid', gap: 8 }}>
            <textarea className="input" rows={2} maxLength={300} value={reason} onChange={(e) => setReason(e.target.value)} placeholder="Why it is not approved (the customer sees this)" />
            <div style={{ display: 'flex', gap: 8 }}>
              <button className="btn danger" disabled={busy || reason.trim().length < 5} onClick={() => run(() => api.post(`/admin/promotions/${p.id}/reject`, { reason: reason.trim() }))}>Reject and refund {rs(p.amount_rupees)}</button>
              <button className="btn" disabled={busy} onClick={() => setRejecting(false)}>Cancel</button>
            </div>
          </div>
        ) : (
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            {p.status === 'in_review' && <button className="btn primary" disabled={busy} onClick={() => run(() => api.post(`/admin/promotions/${p.id}/approve`))}>✓ Approve</button>}
            {p.status === 'in_review' && <button className="btn danger" disabled={busy} onClick={() => setRejecting(true)}>Reject</button>}
            {['showing', 'scheduled'].includes(p.status) && <button className="btn" disabled={busy} onClick={() => run(() => api.post(`/admin/promotions/${p.id}/pause`, { paused: true }))}>Pause</button>}
            {p.status === 'paused' && <button className="btn" disabled={busy} onClick={() => run(() => api.post(`/admin/promotions/${p.id}/pause`, { paused: false }))}>Resume</button>}
            {p.payment_status === 'refund_failed' && <button className="btn primary" disabled={busy} onClick={() => run(() => api.post(`/admin/promotions/${p.id}/retry-refund`))}>Try refund again</button>}
            {p.kind !== 'tag' && p.paid_at && <button className="btn" onClick={() => setInsights(true)}>📊 Insights</button>}
          </div>
        )}
        {insights && <AdInsightsDialog id={p.id} onClose={() => setInsights(false)} />}
      </div>
    </section>
  )
}

function PromoSettings({ s, onSaved }: { s: Settings; onSaved: () => void }) {
  const [f, setF] = useState(() => ({ enabled: s.enabled, ios_button: s.ios_button, cf_mode: s.cashfree.mode, cf_app_id: s.cashfree.app_id ?? '', cf_secret: '', remove_secret: false, kinds: s.kinds }))
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  useEffect(() => setF({ enabled: s.enabled, ios_button: s.ios_button, cf_mode: s.cashfree.mode, cf_app_id: s.cashfree.app_id ?? '', cf_secret: '', remove_secret: false, kinds: s.kinds }), [s])
  const setKind = (k: string, patch: Partial<KindSet>) => setF({ ...f, kinds: { ...f.kinds, [k]: { ...f.kinds[k], ...patch } } })

  async function save() {
    setBusy(true); setErr(null); setMsg('')
    try {
      await api.put('/admin/promotions/settings', { ...f, cf_app_id: f.cf_app_id.trim() || null, cf_secret: f.cf_secret.trim() || null })
      setMsg('Saved.'); onSaved()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <section className="card settings-card">
      <h3 style={{ margin: '0 0 8px' }}>Prices and payments</h3>
      <label className="check"><input type="checkbox" checked={f.enabled} onChange={(e) => setF({ ...f, enabled: e.target.checked })} /><span><b>Open promotions</b> on ads.abvpconnect.org</span></label>
      <label className="check" style={{ margin: '6px 0 14px' }}><input type="checkbox" checked={f.ios_button} onChange={(e) => setF({ ...f, ios_button: e.target.checked })} />
        <span>Show the <b>Promote</b> button in the iPhone app <span className="muted">(Android always shows it. Apple can reject apps that link to outside payment, so keep this off unless you have checked with Apple.)</span></span></label>

      <h4 style={{ margin: '6px 0' }}>Cashfree</h4>
      <p className="muted" style={{ margin: '0 0 8px', fontSize: 13 }}>
        Cashfree dashboard → Developers → API keys. Webhook URL: <code>https://api.abvpconnect.org/api/v1/webhooks/cashfree</code> (event: Payment success). Start in Test mode with the test keys.
      </p>
      <div className="grid2" style={{ gridTemplateColumns: '1fr 1fr 1fr' }}>
        <div className="field"><label htmlFor="cf-mode">Mode</label>
          <select className="input" id="cf-mode" value={f.cf_mode} onChange={(e) => setF({ ...f, cf_mode: e.target.value as 'sandbox' | 'production' })}>
            <option value="sandbox">Test (sandbox)</option><option value="production">Live (real money)</option>
          </select></div>
        <div className="field"><label htmlFor="cf-app">App ID (client ID)</label><input className="input" id="cf-app" value={f.cf_app_id} onChange={(e) => setF({ ...f, cf_app_id: e.target.value })} /></div>
        <div className="field"><label htmlFor="cf-sec">Secret key</label>
          <input className="input" id="cf-sec" type="password" autoComplete="new-password" placeholder={s.cashfree.has_secret ? 'Saved — type to replace' : 'Paste the secret key'} value={f.cf_secret} onChange={(e) => setF({ ...f, cf_secret: e.target.value })} />
          {s.cashfree.has_secret && <label className="check" style={{ fontSize: 13 }}><input type="checkbox" checked={f.remove_secret} onChange={(e) => setF({ ...f, remove_secret: e.target.checked })} />Remove saved key</label>}
        </div>
      </div>

      <h4 style={{ margin: '14px 0 6px' }}>Promotion types and prices</h4>
      <p className="muted" style={{ margin: '0 0 8px', fontSize: 13 }}>Price per 1,000 views (like Meta and Google) decides how many views a budget buys: views a day = daily budget ÷ price × 1,000. For example ₹50 a day at ₹25 per 1,000 = about 2,000 views a day; at ₹50 per 1,000 = about 1,000. Lower the price to give more views for the same money. Changes apply to new promotions only; paid ones keep the price they were bought at. Profile tags have a fixed price per day.</p>
      <div className="promo-kinds">
        <div className="promo-kinds-head muted"><span>Type</span><span>On</span><span>₹ per 1,000 views</span><span>Minimum ₹ a day</span></div>
        {Object.values(f.kinds).map((k) => (
          <div key={k.key} className="promo-kind">
            <span><b>{ICON[k.key]} {k.label}</b><small className="muted">{k.about}</small></span>
            <input type="checkbox" checked={k.enabled} onChange={(e) => setKind(k.key, { enabled: e.target.checked })} aria-label={`${k.label} on`} />
            {k.key === 'tag' ? <span className="muted">—</span> : <input className="input" type="number" min={1} value={k.cpm} onChange={(e) => setKind(k.key, { cpm: Math.max(0, +e.target.value || 0) })} />}
            <input className="input" type="number" min={1} value={k.min_per_day} onChange={(e) => setKind(k.key, { min_per_day: Math.max(1, +e.target.value || 1) })} />
          </div>
        ))}
      </div>
      <ErrorBox error={err} />
      <div style={{ display: 'flex', gap: 10, alignItems: 'center', marginTop: 12 }}>
        <button className="btn primary" disabled={busy} onClick={save}>{busy ? 'Saving…' : 'Save'}</button>
        {msg && <span className="ok-text">{msg}</span>}
      </div>
    </section>
  )
}
