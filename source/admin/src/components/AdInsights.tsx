import { useState } from 'react'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Part { name: string; views: number; people: number }
interface Overview {
  days: number
  totals: {
    views: number; own_views: number; paid_views: number; google_views: number; people: number; clicks: number
    google_clicks: number; ctr: number; earned_rupees: number; live_promotions: number; live_own: number
  }
  series: { day: string; own: number; paid: number; google: number; clicks: number }[]
  top: { id: number; name: string; kind: string; paid: boolean; views: number; people: number; clicks: number; ctr: number }[]
  states: Part[]
  platforms: Part[]
}
interface One {
  id: number; name: string; kind: string; paid: boolean; days: number
  totals: {
    views: number; people: number; clicks: number; ctr: number; per_person: number; all_time_views: number; all_time_clicks: number
    goal_views: number | null; paid_rupees: number | null; spent_rupees: number | null
  }
  series: { day: string; views: number; people: number; clicks: number }[]
  states: Part[]
  platforms: Part[]
}

const n = (x: number) => x.toLocaleString('en-IN')
const dayLabel = (d: string) => new Date(d + 'T00:00:00').toLocaleDateString('en-IN', { day: 'numeric', month: 'short' })
const PLATFORM: Record<string, string> = { android: 'Android', ios: 'iPhone', website: 'Website', app: 'App (older)', admin: 'Admin' }

function Range({ value, onChange, options }: { value: number; onChange: (d: number) => void; options: number[] }) {
  return (
    <div className="ins-range">
      {options.map((d) => (
        <button key={d} type="button" className={value === d ? 'on' : ''} onClick={() => onChange(d)}>{d === 1 ? 'Today' : `${d} days`}</button>
      ))}
    </div>
  )
}

function Stat({ label, value, sub }: { label: string; value: string; sub?: string }) {
  return (
    <div className="ins-stat">
      <span className="muted">{label}</span>
      <b>{value}</b>
      {sub && <small className="muted">{sub}</small>}
    </div>
  )
}

/** Stacked bars, one per day. */
function Bars({ rows, keys }: { rows: Record<string, number | string>[]; keys: { key: string; label: string; color: string }[] }) {
  const max = Math.max(1, ...rows.map((r) => keys.reduce((s, k) => s + (r[k.key] as number), 0)))
  return (
    <div>
      <div className="ins-bars">
        {rows.map((r) => {
          const total = keys.reduce((s, k) => s + (r[k.key] as number), 0)
          return (
            <div key={r.day as string} className="ins-bar" title={`${dayLabel(r.day as string)}: ${keys.map((k) => `${k.label} ${n(r[k.key] as number)}`).join(', ')}`}>
              <div className="ins-stack" style={{ height: `${(total / max) * 100}%` }}>
                {keys.map((k) => (r[k.key] as number) > 0 && <span key={k.key} style={{ flex: r[k.key] as number, background: k.color }} />)}
              </div>
              {rows.length <= 31 && <small>{rows.length > 14 ? (dayLabel(r.day as string).split(' ')[0]) : dayLabel(r.day as string)}</small>}
            </div>
          )
        })}
      </div>
      <div className="ins-legend">
        {keys.map((k) => <span key={k.key}><i style={{ background: k.color }} />{k.label}</span>)}
      </div>
    </div>
  )
}

function Parts({ title, rows, label }: { title: string; rows: Part[]; label?: (s: string) => string }) {
  const max = Math.max(1, ...rows.map((r) => r.views))
  return (
    <div>
      <h4 style={{ margin: '0 0 8px' }}>{title}</h4>
      {rows.length === 0 ? <p className="muted" style={{ margin: 0 }}>No views yet.</p> : rows.map((r) => (
        <div key={r.name} className="ins-part">
          <span>{label ? label(r.name) : r.name}</span>
          <div><i style={{ width: `${(r.views / max) * 100}%` }} /></div>
          <b>{n(r.views)}</b>
        </div>
      ))}
    </div>
  )
}

/** Admin → Ads: what all ads did in the chosen period. */
export function AdsOverview() {
  const [days, setDays] = useState(7)
  const { data, error } = useFetch<Overview>(`/admin/ads/insights?days=${days}`)
  const [open, setOpen] = useState<number | null>(null)
  const t = data?.totals
  return (
    <section className="card settings-card">
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
        <h3 style={{ margin: 0 }}>Insights</h3>
        <Range value={days} onChange={setDays} options={[1, 7, 30, 90]} />
      </div>
      <ErrorBox error={error} />
      {!data && !error && <Skeleton rows={3} />}
      {data && t && (
        <>
          <div className="ins-stats">
            <Stat label="Views" value={n(t.views)} sub={`${n(t.paid_views)} paid · ${n(t.own_views)} yours`} />
            <Stat label="People reached" value={n(t.people)} sub={t.people ? `${(t.views / t.people).toFixed(1)} views each` : undefined} />
            <Stat label="Taps" value={n(t.clicks)} sub={`${t.ctr}% of views`} />
            <Stat label="Google ads" value={n(t.google_views)} sub={`${n(t.google_clicks)} taps · earnings in AdMob`} />
            <Stat label="Paid promotions" value={`₹${n(t.earned_rupees)}`} sub={`${t.live_promotions} live now`} />
          </div>
          <Bars rows={data.series} keys={[
            { key: 'paid', label: 'Paid promotions', color: '#e8590c' },
            { key: 'own', label: 'Your ads', color: '#f6a84b' },
            { key: 'google', label: 'Google ads', color: '#4285F4' },
          ]} />
          <div className="ins-cols">
            <Parts title="By state" rows={data.states} />
            <Parts title="By device" rows={data.platforms} label={(s) => PLATFORM[s] ?? s} />
          </div>
          <h4 style={{ margin: '16px 0 8px' }}>Top ads</h4>
          {data.top.length === 0 ? <p className="muted" style={{ margin: 0 }}>No views in this period.</p> : (
            <div className="table-wrap"><table className="ins-table">
              <thead><tr><th>Ad</th><th>Views</th><th>People</th><th>Taps</th><th>Tapped</th><th /></tr></thead>
              <tbody>
                {data.top.map((a) => (
                  <tr key={a.id}>
                    <td><b>{a.name}</b><br /><small className={`pill ${a.paid ? 'warn' : 'info'}`}>{a.kind}</small></td>
                    <td>{n(a.views)}</td><td>{n(a.people)}</td><td>{n(a.clicks)}</td><td>{a.ctr}%</td>
                    <td><button className="btn small" onClick={() => setOpen(a.id)}>Details</button></td>
                  </tr>
                ))}
              </tbody>
            </table></div>
          )}
        </>
      )}
      {open !== null && <AdInsightsDialog id={open} onClose={() => setOpen(null)} />}
    </section>
  )
}

/** One ad or promotion, day by day, in a dialog. */
export function AdInsightsDialog({ id, onClose }: { id: number; onClose: () => void }) {
  const [days, setDays] = useState(30)
  const { data, error } = useFetch<One>(`/admin/ads/${id}/insights?days=${days}`)
  const t = data?.totals
  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="card ins-modal" onClick={(e) => e.stopPropagation()}>
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
          <div>
            <h3 style={{ margin: 0 }}>{data?.name ?? 'Insights'}</h3>
            {data && <small className={`pill ${data.paid ? 'warn' : 'info'}`}>{data.kind}</small>}
          </div>
          <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
            <Range value={days} onChange={setDays} options={[7, 30, 90]} />
            <button className="btn" onClick={onClose}>Close</button>
          </div>
        </div>
        <ErrorBox error={error} />
        {!data && !error && <Skeleton rows={3} />}
        {data && t && (
          <>
            <div className="ins-stats">
              <Stat label="Views" value={n(t.views)} sub={t.goal_views ? `${n(t.all_time_views)} of ${n(t.goal_views)} in total` : `${n(t.all_time_views)} in total`} />
              <Stat label="People reached" value={n(t.people)} sub={`${t.per_person} views each`} />
              <Stat label="Taps" value={n(t.clicks)} sub={`${t.ctr}% of views`} />
              {t.paid_rupees !== null && <Stat label="Used of budget" value={`₹${n(t.spent_rupees ?? 0)}`} sub={`of ₹${n(t.paid_rupees)} paid`} />}
            </div>
            <Bars rows={data.series} keys={[{ key: 'views', label: 'Views', color: '#e8590c' }, { key: 'clicks', label: 'Taps', color: '#0b7285' }]} />
            <div className="ins-cols">
              <Parts title="By state" rows={data.states} />
              <Parts title="By device" rows={data.platforms} label={(s) => PLATFORM[s] ?? s} />
            </div>
          </>
        )}
      </div>
    </div>
  )
}
