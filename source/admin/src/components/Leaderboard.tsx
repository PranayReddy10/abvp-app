import { useState } from 'react'
import { qs } from '../api'
import { useFetch } from '../useFetch'
import { fmtNum } from '../format'
import { ErrorBox, Skeleton } from './ui'
import { downloadCsv, HBars } from './charts'

interface Row { rank: number; id: number; name: string; parent: string | null; members: number; joined: number; posts: number; likes: number; posters: number; score: number }
interface Data {
  scope: { id: number; name: string; type: string }
  level: 'vibhag' | 'district'; days: number; rows: Row[]
  totals: { areas: number; active_areas: number; posts: number; joined: number }
}

const medal = (r: number) => (r === 1 ? '🥇' : r === 2 ? '🥈' : r === 3 ? '🥉' : String(r))

/** Most active vibhags or jilas: posts and members joined in the period. Score = posts + 3 × joined. */
export default function Leaderboard() {
  const [level, setLevel] = useState<'district' | 'vibhag'>('district')
  const [days, setDays] = useState(30)
  const { data: d, error, loading } = useFetch<Data>(`/admin/insights/leaderboard${qs({ level, days })}`)
  const word = level === 'district' ? 'Jila' : 'Vibhag'
  const top = d?.rows.slice(0, 10) ?? []

  return (
    <div>
      <div className="toolbar" style={{ flexWrap: 'wrap', gap: 10, marginBottom: 16 }}>
        <div className="chips" role="group" aria-label="Level">
          <button className={`chip ${level === 'district' ? 'on' : ''}`} onClick={() => setLevel('district')}>Jilas</button>
          <button className={`chip ${level === 'vibhag' ? 'on' : ''}`} onClick={() => setLevel('vibhag')}>Vibhags</button>
        </div>
        <div className="chips" role="group" aria-label="Period">
          {[7, 30, 90, 365].map((n) => <button key={n} className={`chip ${days === n ? 'on' : ''}`} onClick={() => setDays(n)}>{n === 365 ? '1 year' : `${n} days`}</button>)}
        </div>
        <div style={{ flex: 1 }} />
        {d && d.rows.length > 0 && <button className="btn small" onClick={() => downloadCsv(`leaderboard-${level}-${days}d.csv`, d.rows.map(({ id, ...r }) => r))}>Download CSV</button>}
      </div>
      <ErrorBox error={error} />
      {loading && !d && <Skeleton />}
      {d && (
        <>
          <div className="kpis">
            <div className="kpi tone t-saffron"><div className="ic">🏆</div><span>{word}s in {d.scope.name}</span><b>{fmtNum(d.totals.areas)}</b><small>{fmtNum(d.totals.active_areas)} posted in this period</small></div>
            <div className="kpi tone t-teal"><div className="ic">📝</div><span>Posts</span><b>{fmtNum(d.totals.posts)}</b><small>last {d.days} days</small></div>
            <div className="kpi tone t-green"><div className="ic">🙋</div><span>Members joined</span><b>{fmtNum(d.totals.joined)}</b><small>approved in the period</small></div>
          </div>
          {d.rows.length === 0 ? (
            <div className="card muted">No {word.toLowerCase()}s in {d.scope.name} yet. Add them in Areas.</div>
          ) : (
            <>
              <div className="card" style={{ marginBottom: 16 }}>
                <h3 style={{ marginTop: 0 }}>Top 10 {word.toLowerCase()}s by score</h3>
                <p className="muted" style={{ marginTop: -6, fontSize: 13 }}>Score = posts + 3 × members joined</p>
                <HBars rows={top.map((r) => ({ label: `${medal(r.rank)} ${r.name}`, value: r.score, hint: `${r.posts} posts · ${r.joined} joined` }))} />
              </div>
              <div className="card">
                <div className="table-wrap"><table>
                  <thead><tr><th>#</th><th>{word}</th><th>Posts</th><th>Members joined</th><th>People posting</th><th>Likes</th><th>Total members</th><th>Score</th></tr></thead>
                  <tbody>{d.rows.map((r) => (
                    <tr key={r.id} style={r.rank <= 3 ? { background: 'var(--saffron-soft, #FFF4EA)' } : undefined}>
                      <td style={{ fontWeight: 800 }}>{medal(r.rank)}</td>
                      <td><b>{r.name}</b>{r.parent && <div className="muted" style={{ fontSize: 12 }}>{r.parent}</div>}</td>
                      <td>{fmtNum(r.posts)}</td><td>{fmtNum(r.joined)}</td><td>{fmtNum(r.posters)}</td>
                      <td>{fmtNum(r.likes)}</td><td>{fmtNum(r.members)}</td><td><b>{fmtNum(r.score)}</b></td>
                    </tr>
                  ))}</tbody>
                </table></div>
              </div>
            </>
          )}
        </>
      )}
    </div>
  )
}
