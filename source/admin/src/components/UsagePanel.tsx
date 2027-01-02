import { useState } from 'react'
import { Link } from 'react-router-dom'
import { qs } from '../api'
import { fmtNum } from '../format'
import { useFetch } from '../useFetch'
import { Columns, downloadCsv, HBars, Split } from './charts'
import { ErrorBox, Skeleton } from './ui'

interface Day { day: string; active: number; signups: number; posts: number; comments: number; tickets: number }
interface Usage {
  scope: { id: number; name: string } | null
  days: number
  totals: { people: number; active_today: number; active_7d: number; active_30d: number; signups: number; posts: number; comments: number; tickets: number }
  series: Day[]
  platforms: { platform: string; label: string; people: number }[]
  app_versions?: { build: number | null; label: string; android: number; ios: number }[]
  top_units: { id: number; name: string; type: string; active: number; posts: number }[]
  top_posts: { id: number; body: string; author: string | null; likes: number; comments: number; photos: number; video: boolean }[]
}

const CHARTS = [['active', 'Active people', 'active'], ['signups', 'New sign-ups', 'new'], ['posts', 'Posts', 'posts'], ['comments', 'Comments', 'comments'], ['tickets', 'Help desk tickets', 'tickets']] as const
const COLORS = ['var(--series-1)', 'var(--series-2)', 'var(--series-3)', 'var(--series-mute)', 'var(--saffron)']
const RANGES = [[1, 'Today'], [3, 'Last 3 days'], [7, 'Last 7 days'], [30, 'Last 30 days'], [90, 'Last 90 days']] as const
/** "today", "in 3 days" … for the small print under each number. */
export const inDays = (d: number) => (d === 1 ? 'today' : `in ${d} days`)
const DAY = new Intl.DateTimeFormat('en-IN', { weekday: 'short', day: 'numeric', month: 'short' })

/** Analysis → App usage: people using ABVP Connect each day, sign-ups, posts, busiest districts. */
export default function UsagePanel({ unitId }: { unitId: number | null }) {
  const [days, setDays] = useState<number>(30)
  const [chart, setChart] = useState<(typeof CHARTS)[number][0]>('active')
  const { data: u, error, loading } = useFetch<Usage>(`/admin/analytics/usage${qs({ days, unit_id: unitId })}`)
  const t = u?.totals
  const unit = CHARTS.find((c) => c[0] === chart)![2]

  return (
    <>
      <div className="toolbar" style={{ justifyContent: 'space-between' }}>
        <div className="chips" role="group" aria-label="Period">
          {RANGES.map(([d, l]) => <button key={d} className={`chip ${days === d ? 'on' : ''}`} onClick={() => setDays(d)}>{l}</button>)}
        </div>
        {u && <button className="btn small" onClick={() => downloadCsv(`app-usage-${days}-days.csv`, u.series as unknown as Record<string, unknown>[])}>⬇ Download CSV</button>}
      </div>
      <ErrorBox error={error} />
      {loading && !u && <Skeleton />}
      {u && t && (
        <>
          <div className="kpis" style={{ gridTemplateColumns: "repeat(auto-fit, minmax(150px, 1fr))" }}>
            <div className="kpi"><span>Active today</span><b>{fmtNum(t.active_today)}</b><small>people who opened the app or website</small></div>
            <div className="kpi"><span>Active this week</span><b>{fmtNum(t.active_7d)}</b><small>last 7 days</small></div>
            <div className="kpi"><span>Active this month</span><b>{fmtNum(t.active_30d)}</b><small>{t.people ? Math.round((t.active_30d / t.people) * 100) : 0}% of {fmtNum(t.people)} people</small></div>
            <div className="kpi"><span>New sign-ups</span><b>{fmtNum(t.signups)}</b><small>{inDays(days)}</small></div>
            <div className="kpi"><span>Posts</span><b>{fmtNum(t.posts)}</b><small>{fmtNum(t.comments)} comments</small></div>
            <div className="kpi"><span>Help desk tickets</span><b>{fmtNum(t.tickets)}</b><small>{inDays(days)}</small></div>
          </div>

          {days > 1 && <section className="card">
            <div className="page-head">
              <h3>Day by day</h3>
              <div className="chips" role="group" aria-label="Chart">
                {CHARTS.map(([k, l]) => <button key={k} className={`chip ${chart === k ? 'on' : ''}`} onClick={() => setChart(k)}>{l}</button>)}
              </div>
            </div>
            <Columns data={u.series.map((s) => ({ label: days <= 30 ? s.day.slice(8) : (s.day.endsWith('01') ? s.day.slice(5, 7) + '/1' : ''), full: DAY.format(new Date(s.day)), value: s[chart] }))} unit={unit} />
          </section>}

          <div className="grid2">
            <section className="card">
              <h3>Busiest places</h3>
              <p className="muted" style={{ marginTop: 0, fontSize: 13 }}>Active people {days === 1 ? 'today' : `in the last ${days} days`}</p>
              <HBars rows={u.top_units.map((r) => ({ label: r.name, value: r.active, hint: `${fmtNum(r.active)} active · ${fmtNum(r.posts)} posts` }))} />
            </section>
            <section className="card">
              <h3>Where people use it</h3>
              <p className="muted" style={{ marginTop: 0, fontSize: 13 }}>One person can use more than one</p>
              <Split parts={u.platforms.map((p, i) => ({ label: p.label, value: p.people, color: COLORS[i % COLORS.length] }))} />
            </section>
          </div>

          <AppVersions rows={u.app_versions ?? []} days={days} />

          <section className="card">
            <h3>Most liked posts</h3>
            {u.top_posts.length === 0 ? <p className="muted">No posts in this period.</p> : (
              <ol className="top-posts">
                {u.top_posts.map((p) => (
                  <li key={p.id}>
                    <div><b>{p.author}</b> <span className="muted">{p.body || (p.video ? 'Video' : p.photos ? `${p.photos} photo${p.photos === 1 ? '' : 's'}` : '')}</span></div>
                    <span className="muted" style={{ whiteSpace: 'nowrap' }}>{fmtNum(p.likes)} likes, {fmtNum(p.comments)} comments</span>
                  </li>
                ))}
              </ol>
            )}
            <Link to="/moderation" className="btn small">Open Community</Link>
          </section>
        </>
      )}
    </>
  )
}

/**
 * Which app version people use on Android and iPhone, newest first, so you can see how many
 * have updated before turning on "must update" in Settings.
 */
function AppVersions({ rows, days }: { rows: NonNullable<Usage['app_versions']>; days: number }) {
  const total = rows.reduce((n, r) => n + r.android + r.ios, 0)
  const newest = rows.find((r) => r.build != null)?.build ?? null
  return (
    <section className="card">
      <h3>App versions</h3>
      <p className="muted" style={{ marginTop: 0, fontSize: 13 }}>
        People who opened the Android or iPhone app {days === 1 ? 'today' : `in the last ${days} days`}, by the version they last used
      </p>
      {total === 0 ? (
        <p className="muted">No app versions recorded yet. They appear as people open the app after this update.</p>
      ) : (
        <div className="table-wrap">
          <table>
            <thead>
              <tr><th>Version</th><th style={{ textAlign: 'right' }}>Android</th><th style={{ textAlign: 'right' }}>iPhone</th><th style={{ textAlign: 'right' }}>Total</th><th style={{ width: '32%' }}>Share</th></tr>
            </thead>
            <tbody>
              {rows.map((r) => {
                const n = r.android + r.ios
                const pct = total ? Math.round((n / total) * 100) : 0
                return (
                  <tr key={r.build ?? 'old'}>
                    <td><b>{r.label}</b>{r.build != null && r.build === newest ? <span className="pill good" style={{ marginLeft: 8 }}>Newest</span> : null}</td>
                    <td style={{ textAlign: 'right', fontVariantNumeric: 'tabular-nums' }}>{fmtNum(r.android)}</td>
                    <td style={{ textAlign: 'right', fontVariantNumeric: 'tabular-nums' }}>{fmtNum(r.ios)}</td>
                    <td style={{ textAlign: 'right', fontVariantNumeric: 'tabular-nums' }}>{fmtNum(n)}</td>
                    <td>
                      <div className="inline-bar" title={`${pct}%`}><i style={{ width: `${pct}%` }} /><span className="muted" style={{ fontSize: 12 }}>{pct}%</span></div>
                    </td>
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>
      )}
      <Link to="/settings#website" className="btn small">App update settings</Link>
    </section>
  )
}
