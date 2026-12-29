import { useMemo, useState } from 'react'
import { qs } from '../api'
import { useFetch } from '../useFetch'
import { fmtNum } from '../format'
import { ErrorBox, Skeleton } from './ui'
import { Columns, downloadCsv, HBars, Heatmap, Lines, Split } from './charts'

interface Area { id: number; name: string; type: string; members: number; new: number; growth: number | null; active_7d: number; active_rate: number | null; posts: number; comments: number; pending: number; female: number; male: number; has_children: boolean }
interface Insights {
  scope: { id: number; name: string; type: string; label: string }
  area_type: string | null
  days: number
  summary: { members: number; new: number; growth: number | null; active_1d: number; active_7d: number; posts: number; comments: number; likes: number; pending: number; blood_given: number }
  areas: Area[]
  series: { date: string; members: number; posts: number; comments: number }[]
  by_week: boolean
  heatmap: number[][]
  blood_groups: { label: string; count: number }[]
  gender: { label: string; count: number }[]
  platforms: { label: string; count: number }[]
}
type SortKey = 'members' | 'new' | 'growth' | 'active_rate' | 'posts' | 'pending'

const TYPE_LABEL: Record<string, string> = { state: 'Prant', vibhag: 'Vibhag', district: 'Jila', unit: 'Unit' }
const DAY = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short' })
const FULL = new Intl.DateTimeFormat('en-IN', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' })
const SERIES = ['var(--series-1)', 'var(--series-2)', 'var(--series-3)', 'var(--series-mute)']

function Growth({ g }: { g: number | null }) {
  if (g === null) return <span className="pill ok">New</span>
  if (g === 0) return <span className="muted">0%</span>
  return <span style={{ color: g > 0 ? 'var(--ok, #1baf7a)' : 'var(--bad, #d33)', fontWeight: 700, fontSize: 'inherit' }}>{g > 0 ? '▲' : '▼'} {Math.abs(g)}%</span>
}

/** Area-by-area comparison: Prants at national level, Vibhags inside a Prant, and so on. */
export default function AreaInsights() {
  const [days, setDays] = useState(30)
  const [unitId, setUnitId] = useState<number | null>(null)
  const [trail, setTrail] = useState<{ id: number | null; name: string }[]>([])
  const [sort, setSort] = useState<SortKey>('members')
  const { data: a, error, loading } = useFetch<Insights>(`/admin/insights/areas${qs({ days, unit_id: unitId })}`)
  const kind = TYPE_LABEL[a?.area_type ?? ''] ?? 'Area'
  const areas = useMemo(() => [...(a?.areas ?? [])].sort((x, y) => ((y[sort] ?? -1) as number) - ((x[sort] ?? -1) as number)), [a, sort])
  const s = a?.summary

  function open(r: Area) {
    if (!a) return
    setTrail([...trail, { id: unitId, name: a.scope.name }])
    setUnitId(r.id)
  }

  return (
    <>
      <div className="page-head" style={{ marginTop: 4 }}>
        <div className="crumbs">
          {trail.map((t, i) => <span key={i}><button onClick={() => { setUnitId(t.id); setTrail(trail.slice(0, i)) }}>{t.name}</button> ›</span>)}
          <span>{a?.scope.label ?? ''}</span>
        </div>
        <div className="chips" role="group" aria-label="Period">
          {[[7, '7 days'], [30, '30 days'], [90, '90 days'], [365, '1 year']].map(([d, l]) => (
            <button key={d} className={`chip ${days === d ? 'on' : ''}`} onClick={() => setDays(d as number)}>{l}</button>
          ))}
        </div>
      </div>
      <ErrorBox error={error} />
      {loading && !a && <Skeleton />}
      {a && s && (
        <>
          <div className="kpis six">
            <div className="kpi tone t-saffron"><div className="ic">👥</div><span>Members</span><b>{fmtNum(s.members)}</b><small>+{fmtNum(s.new)} new {s.growth !== null && <>· <Growth g={s.growth} /></>}</small></div>
            <div className="kpi tone t-green"><div className="ic">⚡</div><span>Active today</span><b>{fmtNum(s.active_1d)}</b><small>{s.members ? Math.round((s.active_1d / s.members) * 100) : 0}% of members</small></div>
            <div className="kpi tone t-teal"><div className="ic">📈</div><span>Active this week</span><b>{fmtNum(s.active_7d)}</b><small>{s.members ? Math.round((s.active_7d / s.members) * 100) : 0}% of members</small></div>
            <div className="kpi tone t-pink"><div className="ic">📝</div><span>Posts</span><b>{fmtNum(s.posts)}</b><small>{fmtNum(s.likes)} likes · {fmtNum(s.comments)} comments</small></div>
            <div className="kpi tone t-amber"><div className="ic">⏳</div><span>Waiting for approval</span><b>{fmtNum(s.pending)}</b><small>applications</small></div>
            <div className="kpi tone t-blue"><div className="ic">🗺</div><span>{kind}s</span><b>{fmtNum(a.areas.length)}</b><small>{a.areas.filter((x) => x.new > 0).length} grew in this period</small></div>
          </div>

          <section className="card">
            <h3>Growth and activity {a.by_week ? '(by week)' : '(by day)'}</h3>
            <Lines label="New members, posts and comments over time"
              dates={a.series.map((p) => ({ short: DAY.format(new Date(p.date)), full: (a.by_week ? 'Week of ' : '') + FULL.format(new Date(p.date)) }))}
              series={[
                { name: 'New members', color: 'var(--series-1)', values: a.series.map((p) => p.members) },
                { name: 'Posts', color: 'var(--series-2)', values: a.series.map((p) => p.posts) },
                { name: 'Comments', color: 'var(--series-3)', values: a.series.map((p) => p.comments) },
              ]} />
          </section>

          <section className="card">
            <div className="page-head">
              <h3>{kind}-wise comparison</h3>
              <div className="toolbar">
                <label className="muted" style={{ fontSize: 13 }}>Sort by{' '}
                  <select value={sort} onChange={(e) => setSort(e.target.value as SortKey)}>
                    <option value="members">Members</option><option value="new">New members</option><option value="growth">Growth</option>
                    <option value="active_rate">Active this week</option><option value="posts">Posts</option><option value="pending">Waiting</option>
                  </select>
                </label>
                <button className="btn small" onClick={() => downloadCsv(`abvp-${a.scope.name.toLowerCase().replace(/\s+/g, '-')}-${kind.toLowerCase()}s.csv`,
                  areas.map((r) => ({ [kind]: r.name, members: r.members, new: r.new, growth_percent: r.growth ?? '', active_this_week: r.active_7d, active_percent: r.active_rate ?? '', posts: r.posts, comments: r.comments, waiting: r.pending, female: r.female, male: r.male })))}>Download CSV</button>
              </div>
            </div>
            {areas.length === 0 ? <p className="muted">No {kind.toLowerCase()}s under {a.scope.name} yet.</p> : (
              <div className="table-wrap"><table>
                <thead><tr><th>#</th><th>{kind}</th><th>Members</th><th>New</th><th>Growth</th><th>Active this week</th><th>Posts</th><th>Women</th><th>Waiting</th><th /></tr></thead>
                <tbody>{areas.map((r, i) => {
                  const maxM = Math.max(1, ...areas.map((x) => x.members))
                  return (
                    <tr key={r.id}>
                      <td className="muted">{i + 1}</td>
                      <td><b>{r.name}</b></td>
                      <td><div className="inline-bar"><i style={{ width: `${(r.members / maxM) * 80}px` }} />{fmtNum(r.members)}</div></td>
                      <td>{r.new ? `+${fmtNum(r.new)}` : '–'}</td>
                      <td><Growth g={r.growth} /></td>
                      <td>{r.active_rate === null ? '–' : <><b>{r.active_rate}%</b> <span className="muted">({fmtNum(r.active_7d)})</span></>}</td>
                      <td>{r.posts || '–'}</td>
                      <td>{r.members ? `${Math.round((r.female / r.members) * 100)}%` : '–'}</td>
                      <td>{r.pending ? <span className="pill warn">{r.pending}</span> : '–'}</td>
                      <td>{r.has_children && <button className="btn small" onClick={() => open(r)}>Open</button>}</td>
                    </tr>
                  )
                })}</tbody>
              </table></div>
            )}
          </section>

          <div className="grid2">
            <section className="card">
              <h3>Members by {kind.toLowerCase()}</h3>
              <HBars rows={areas.filter((r) => r.members).slice(0, 15).map((r) => ({ label: r.name, value: r.members, hint: `${fmtNum(r.members)} members · +${r.new} new · ${r.active_7d} active this week` }))} />
            </section>
            <section className="card">
              <h3>Most active {kind.toLowerCase()}s <small className="muted">(% active this week)</small></h3>
              <HBars color="var(--series-3)" unit="%" rows={[...a.areas].filter((r) => r.members >= 1 && r.active_rate !== null).sort((x, y) => (y.active_rate ?? 0) - (x.active_rate ?? 0)).slice(0, 15)
                .map((r) => ({ label: r.name, value: r.active_rate ?? 0, hint: `${r.active_7d} of ${r.members} members` }))} />
            </section>
          </div>

          <div className="grid2">
            <section className="card">
              <h3>When members post <small className="muted">(India time)</small></h3>
              <Heatmap grid={a.heatmap} unit="posts" rows={['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']} cols={['12–3a', '3–6a', '6–9a', '9–12', '12–3p', '3–6p', '6–9p', '9–12p']} />
              <p className="muted" style={{ fontSize: 13, marginTop: 8 }}>Darker = more posts. Send circulars and notifications when members are most active.</p>
            </section>
            <section className="card">
              <h3>Where members use ABVP Connect</h3>
              <Split parts={a.platforms.map((p, i) => ({ label: p.label, value: p.count, color: SERIES[i] }))} />
              <h3 style={{ marginTop: 14 }}>Women and men</h3>
              <Split parts={a.gender.map((g, i) => ({ label: g.label, value: g.count, color: SERIES[i] }))} />
            </section>
          </div>

          <section className="card">
            <h3>Blood groups <small className="muted">({fmtNum(s.blood_given)} of {fmtNum(s.members)} members have added theirs)</small></h3>
            <Columns unit="members" data={a.blood_groups.map((b) => ({ label: b.label, full: `Blood group ${b.label}`, value: b.count }))} />
          </section>
        </>
      )}
    </>
  )
}
