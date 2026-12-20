import { useCallback, useEffect, useState } from 'react'
import { api } from '../api'
import { fmtNum } from '../format'
import { Columns, HBars } from './charts'
import { ErrorBox, Skeleton } from './ui'

interface Meta {
  ok: boolean; error?: string; errors?: string[]; currency?: string
  sent?: number; delivered?: number; cost?: number
  daily?: { date: string; sent: number; delivered: number }[]
  by_category?: { category: string; volume: number; free: number; cost: number }[]
  phone?: { number: string | null; name: string | null; quality: string | null; tier: string; daily_limit: number | null; unlimited: boolean; name_status: string | null }
}
interface Ours {
  announcements: number; announcement_messages: number; reached: number; delivered: number; read: number; failed: number
  inbox_in: number; inbox_people: number; inbox_replies: number; inbox_templates: number; opted_out: number
  top_failures: { error: string; count: number }[]
}
interface Insights { days: number; meta: Meta; ours: Ours; checked_at: string }

const CATEGORY: Record<string, string> = {
  authentication: 'Sign-in codes (OTP)', utility: 'Updates (utility)', marketing: 'Promotions (marketing)', service: 'Replies to people (service)',
  authentication_international: 'Sign-in codes, abroad', referral_conversion: 'Free entry point',
}
const QUALITY: Record<string, [string, string]> = { GREEN: ['ok', 'High'], YELLOW: ['warn', 'Medium'], RED: ['bad', 'Low'] }

/** WhatsApp usage: Meta's own numbers (all messages, OTPs too, and the cost) and this server's. */
export default function WhatsAppInsights() {
  const [days, setDays] = useState(30)
  const [data, setData] = useState<Insights | null>(null)
  const [error, setError] = useState<unknown>(null)
  const [busy, setBusy] = useState(false)

  const load = useCallback(async (fresh = false) => {
    setBusy(true)
    try {
      const r = await api.get<Insights>(`/admin/whatsapp-insights?days=${days}${fresh ? '&fresh=1' : ''}`)
      setData(r.data); setError(null)
    } catch (e) { setError(e) } finally { setBusy(false) }
  }, [days])
  useEffect(() => { load() }, [load])

  const m = data?.meta
  const o = data?.ours
  const money = (n?: number) => n === undefined ? '–' : new Intl.NumberFormat('en-IN', { style: 'currency', currency: m?.currency || 'INR', maximumFractionDigits: 2 }).format(n)
  const pct = (a?: number, b?: number) => (a !== undefined && b ? `${Math.round((a / b) * 100)}%` : '–')

  return (
    <section className="card wa-ins" aria-label="WhatsApp usage and cost">
      <div className="page-head" style={{ gap: 8 }}>
        <div>
          <h3 style={{ margin: 0 }}>Usage &amp; cost</h3>
          <small className="muted">Meta’s numbers include every message from your WhatsApp number: sign-in codes, announcements and inbox replies. Meta updates them a few hours late.</small>
        </div>
        <div className="chips">
          {[[1, 'Today'], [7, '7 days'], [30, '30 days'], [90, '90 days']].map(([d, l]) => (
            <button key={d} type="button" className={`chip ${days === d ? 'on' : ''}`} onClick={() => setDays(d as number)}>{l}</button>
          ))}
          <button type="button" className="chip" disabled={busy} onClick={() => load(true)}>{busy ? 'Loading…' : '↻ Refresh'}</button>
        </div>
      </div>

      <ErrorBox error={error} />
      {!data && !error && <Skeleton rows={4} />}
      {data && m && o && <>
        {m.error && <div className="notice warn">{m.error}</div>}
        {m.errors && m.errors.length > 0 && <div className="notice warn">Some of Meta’s numbers could not be loaded: {m.errors.join(' · ')}. The token needs the <b>whatsapp_business_management</b> permission.</div>}

        <div className="kpis">
          <div className="kpi"><span>Messages sent (Meta)</span><b>{fmtNum(m.sent)}</b><small>{fmtNum(m.delivered)} delivered · {pct(m.delivered, m.sent)}</small></div>
          <div className="kpi"><span>Cost (Meta)</span><b>{money(m.cost)}</b><small>Taxes not included. Billed by Meta</small></div>
          <div className="kpi"><span>People reached by announcements</span><b>{fmtNum(o.reached)}</b><small>{fmtNum(o.announcements)} announcements · {fmtNum(o.read)} read</small></div>
          <div className="kpi"><span>Inbox</span><b>{fmtNum(o.inbox_in)}</b><small>messages from {fmtNum(o.inbox_people)} people · {fmtNum(o.inbox_replies + o.inbox_templates)} replies</small></div>
        </div>

        {m.daily && m.daily.length > 0 && (
          <div>
            <h4 className="hd-h4" style={{ marginBottom: 8 }}>Messages sent per day</h4>
            <Columns unit="sent" data={m.daily.map((d, i) => ({ value: d.sent, full: `${new Date(d.date).toLocaleDateString('en-IN', { day: 'numeric', month: 'short' })} · ${d.delivered} delivered`, label: i % Math.ceil(m.daily!.length / 8) === 0 ? new Date(d.date).toLocaleDateString('en-IN', { day: 'numeric' }) : '' }))} />
          </div>
        )}

        <div className="grid2 wa-ins-split">
          <div>
            <h4 className="hd-h4" style={{ marginBottom: 8 }}>By type (Meta)</h4>
            {m.by_category
              ? <HBars rows={m.by_category.map((c) => ({ label: CATEGORY[c.category] ?? c.category, value: c.volume, hint: `${fmtNum(c.volume)} messages · ${fmtNum(c.free)} free · ${money(c.cost)}` }))} />
              : <p className="muted">Not available.</p>}
            {m.by_category && m.by_category.length > 0 && (
              <div className="table-wrap" style={{ marginTop: 8 }}><table className="wa-cost">
                <thead><tr><th>Type</th><th>Messages</th><th>Free</th><th>Cost</th></tr></thead>
                <tbody>{m.by_category.map((c) => <tr key={c.category}><td>{CATEGORY[c.category] ?? c.category}</td><td>{fmtNum(c.volume)}</td><td>{fmtNum(c.free)}</td><td>{money(c.cost)}</td></tr>)}</tbody>
              </table></div>
            )}
          </div>
          <div style={{ display: 'grid', gap: 10, alignContent: 'start' }}>
            <h4 className="hd-h4" style={{ margin: 0 }}>Your WhatsApp number</h4>
            {m.phone ? (
              <dl className="hd-facts">
                <dt>Number</dt><dd>{m.phone.number} {m.phone.name && <span className="muted">· {m.phone.name}</span>}</dd>
                <dt>Quality</dt><dd>{m.phone.quality && QUALITY[m.phone.quality] ? <span className={`pill ${QUALITY[m.phone.quality][0]}`}>{QUALITY[m.phone.quality][1]}</span> : (m.phone.quality ?? '–')}</dd>
                <dt>Daily limit</dt><dd>{m.phone.unlimited ? 'Unlimited' : m.phone.daily_limit ? `${fmtNum(m.phone.daily_limit)} new people a day` : m.phone.tier || '–'}</dd>
              </dl>
            ) : <p className="muted" style={{ margin: 0 }}>Not available.</p>}
            <small className="muted">The daily limit counts different people you start a chat with (templates) in 24 hours. Meta raises it as you send more with good quality. Low quality (many blocks or reports) can lower it.</small>
            <h4 className="hd-h4" style={{ margin: '6px 0 0' }}>Announcements (this server)</h4>
            <dl className="hd-facts">
              <dt>Sent</dt><dd>{fmtNum(o.announcement_messages)}</dd>
              <dt>Delivered</dt><dd>{fmtNum(o.delivered)} · {pct(o.delivered, o.announcement_messages)}</dd>
              <dt>Read</dt><dd>{fmtNum(o.read)} · {pct(o.read, o.announcement_messages)}</dd>
              <dt>Not delivered</dt><dd>{fmtNum(o.failed)}</dd>
              <dt>Replied STOP</dt><dd>{fmtNum(o.opted_out)} in total</dd>
            </dl>
            {o.top_failures.length > 0 && <>
              <small className="muted">Why messages were not delivered:</small>
              <ul style={{ margin: 0, paddingLeft: 18, fontSize: 13 }}>{o.top_failures.map((f) => <li key={f.error}>{f.error} <span className="muted">× {fmtNum(f.count)}</span></li>)}</ul>
            </>}
          </div>
        </div>
        <small className="muted">Updated {new Date(data.checked_at).toLocaleTimeString('en-IN', { hour: 'numeric', minute: '2-digit' })}. Exact charges are on your bill in Meta Business Suite → Billing.</small>
      </>}
    </section>
  )
}
