import { Link } from 'react-router-dom'
import { useAuth } from '../auth'
import { Icon, type IconName } from '../components/icons'
import { Avatar, ErrorBox, Skeleton } from '../components/ui'
import { ACTION_LABEL, fmtNum, fmtTime } from '../format'
import type { Dashboard as D } from '../types'
import { useFetch } from '../useFetch'
import { Columns, HBars, Lines, Split } from '../components/charts'

interface Areas {
  area_type: string | null
  summary: { members: number; new: number; growth: number | null; active_7d: number; posts: number }
  areas: { id: number; name: string; members: number; new: number; active_7d: number; active_rate: number | null }[]
  series: { date: string; members: number; posts: number; comments: number }[]
  platforms: { label: string; count: number }[]
  blood_groups: { label: string; count: number }[]
}
const AREA_KIND: Record<string, string> = { state: 'prant', vibhag: 'vibhag', district: 'jila', unit: 'unit' }
const SHORT_DAY = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short' })
interface Week { totals: { active_today: number; active_7d: number; people: number }; series: { day: string; active: number; signups: number; posts: number; comments: number; tickets: number }[] }
const WEEKDAY = new Intl.DateTimeFormat('en-IN', { weekday: 'short' })
const LONG_DAY = new Intl.DateTimeFormat('en-IN', { weekday: 'short', day: 'numeric', month: 'short' })
const EVENT_DAY = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short' })
const EVENT_TIME = new Intl.DateTimeFormat('en-IN', { hour: 'numeric', minute: '2-digit' })

function Stat({ tone, icon, label, value, to, children }: { tone: 1 | 2 | 3 | 4; icon: IconName; label: string; value: number; to: string; children?: React.ReactNode }) {
  return (
    <Link to={to} className={`stat t${tone}`}>
      <span className="ico"><Icon name={icon} size={22} /></span>
      <span className="label">{label}</span>
      <b className="num">{fmtNum(value)}</b>
      <span className="foot">{children}</span>
    </Link>
  )
}

const DECISION_TONE: Record<string, string> = { approved: 'ok', returned: 'warn', rejected: 'bad' }

export default function Dashboard() {
  const { me, can } = useAuth()
  const { data: d, error, loading } = useFetch<D>('/admin/dashboard')
  // The last 7 days of app use, for admins who can see Analysis.
  const { data: w } = useFetch<Week>(can('analytics.view') ? '/admin/analytics/usage?days=7' : null)
  const { data: ar } = useFetch<Areas>(can('analytics.view') ? '/admin/insights/areas?days=30' : null)
  const kind = AREA_KIND[ar?.area_type ?? ''] ?? 'area'
  const today = w?.series[w.series.length - 1]
  const max = Math.max(1, ...(d?.pending_by_unit.map((u) => u.pending) ?? [1]))
  const first = (me?.profile?.full_name || me?.name || '').split(' ')[0]
  const hour = new Date().getHours()
  const greet = hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening'

  return (
    <main className="content">
      <div className="page-head">
        <div>
          <h1>{greet}{first ? `, ${first}` : ''} 👋</h1>
          <p className="page-sub">Here is what needs you today{d?.scope ? ` in ${d.scope.label}` : ''}.</p>
        </div>
        <Link className="btn primary" to="/approvals"><Icon name="approvals" size={17} /> Review applications</Link>
      </div>
      <ErrorBox error={error} />
      {loading && !d && <section className="card"><Skeleton /></section>}
      {d && (
        <>
          <div className="kpis">
            <Stat tone={1} icon="members" label="Approved members" value={d.approved_members} to="/members">
              <span className="delta"><Icon name="trend" size={14} /> +{fmtNum(d.approved_this_month)}</span> this month
              {d.active_now !== undefined && <span className="active-now" style={{ marginLeft: 10 }}>{fmtNum(d.active_now)} active now</span>}
            </Stat>
            <Stat tone={3} icon="approvals" label="Waiting for approval" value={d.pending_applications} to="/approvals">
              {d.pending_over_7_days > 0
                ? <><span className="delta down"><Icon name="clock" size={14} /> {fmtNum(d.pending_over_7_days)}</span> waiting over 7 days</>
                : <><span className="delta flat">On time</span> none over 7 days</>}
            </Stat>
            <Stat tone={4} icon="reports" label="Returned for correction" value={d.returned_for_correction} to="/approvals">
              Waiting on applicants
            </Stat>
            <Stat tone={2} icon="clock" label="Decided today" value={d.decided_today} to="/approvals">
              Approved, returned or rejected
            </Stat>
          </div>
          {d.announcement && (
            <Link to="/settings#status" className={`dash-banner ${d.announcement.level}`}>
              <span>📌 Banner showing now</span><b>{d.announcement.text}</b>
              <small>{d.announcement.until ? `until ${fmtTime(d.announcement.until)}` : 'Edit'} ›</small>
            </Link>
          )}

          <div className="grid2">
            <section className="card">
              <div className="card-head">
                <div><h3>To do</h3><p className="sub">Things waiting for someone in your team</p></div>
              </div>
              {(() => {
                const items: { n: number; label: string; to: string; tone: string }[] = [
                  { n: d.pending_applications, label: 'Membership applications to review', to: '/approvals', tone: 'warn' },
                  { n: d.pending_posts ?? 0, label: 'Community posts waiting for approval', to: '/moderation?status=pending', tone: 'warn' },
                  { n: d.open_help ?? 0, label: 'Help desk tickets still open', to: '/help-desk', tone: 'warn' },
                  { n: d.reported_posts ?? 0, label: 'Reported posts to check', to: '/moderation?status=reported', tone: 'bad' },
                  { n: d.returned_for_correction, label: 'Applications sent back – waiting on applicants', to: '/approvals', tone: 'mute' },
                ].filter((i) => i.n > 0)
                return items.length === 0
                  ? <p className="muted">✅ All caught up. Nothing is waiting.</p>
                  : <div className="todo-list">{items.map((i) => (
                      <Link key={i.label} to={i.to} className="todo"><b className={`pill ${i.tone}`}>{fmtNum(i.n)}</b><span>{i.label}</span><span className="chev">›</span></Link>
                    ))}</div>
              })()}
            </section>
            {w && today ? (
              <section className="card">
                <div className="card-head">
                  <div><h3>App today</h3><p className="sub">People using the app and website</p></div>
                  <Link className="btn small" to="/analytics">Open analysis</Link>
                </div>
                <div className="today-nums">
                  <div><b>{fmtNum(w.totals.active_today)}</b><span>active today</span></div>
                  <div><b>{fmtNum(today.signups)}</b><span>new sign-ups</span></div>
                  <div><b>{fmtNum(today.posts)}</b><span>posts</span></div>
                  <div><b>{fmtNum(today.tickets)}</b><span>help desk tickets</span></div>
                </div>
                <Columns data={w.series.map((s) => ({ label: WEEKDAY.format(new Date(s.day)), full: LONG_DAY.format(new Date(s.day)), value: s.active }))} unit="active" />
                <p className="muted" style={{ margin: '6px 0 0', fontSize: 13 }}>{fmtNum(w.totals.active_7d)} of {fmtNum(w.totals.people)} people active in the last 7 days</p>
              </section>
            ) : <section className="card"><div className="card-head"><div><h3>Decided today</h3><p className="sub">Approved, returned or rejected</p></div></div><b style={{ fontSize: 34 }}>{fmtNum(d.decided_today)}</b></section>}
          </div>

          {ar && (
            <>
              <section className="card">
                <div className="card-head">
                  <div><h3>Last 30 days</h3><p className="sub">+{fmtNum(ar.summary.new)} new members{ar.summary.growth !== null ? ` (${ar.summary.growth > 0 ? '▲' : ar.summary.growth < 0 ? '▼' : ''} ${Math.abs(ar.summary.growth)}% vs the 30 days before)` : ''} · {fmtNum(ar.summary.posts)} posts</p></div>
                  <Link to="/analytics" className="btn small">Full analysis</Link>
                </div>
                <Lines label="New members and posts in the last 30 days"
                  dates={ar.series.map((p) => ({ short: SHORT_DAY.format(new Date(p.date)), full: LONG_DAY.format(new Date(p.date)) }))}
                  series={[
                    { name: 'New members', color: 'var(--series-1)', values: ar.series.map((p) => p.members) },
                    { name: 'Posts', color: 'var(--series-2)', values: ar.series.map((p) => p.posts) },
                  ]} />
              </section>
              <div className="grid2">
                <section className="card">
                  <div className="card-head"><div><h3>Members by {kind}</h3><p className="sub">Top {Math.min(10, ar.areas.length)} · +new in 30 days</p></div></div>
                  <HBars rows={[...ar.areas].sort((x, y) => y.members - x.members).filter((x) => x.members).slice(0, 10)
                    .map((x) => ({ label: x.name, value: x.members, hint: `+${x.new} new · ${x.active_rate ?? 0}% active this week` }))} />
                </section>
                <section className="card">
                  <div className="card-head"><div><h3>Where members use the app</h3><p className="sub">{fmtNum(ar.summary.active_7d)} of {fmtNum(ar.summary.members)} active this week</p></div></div>
                  <Split parts={ar.platforms.map((p, i) => ({ label: p.label, value: p.count, color: ['var(--series-1)', 'var(--series-2)', 'var(--series-3)'][i] }))} />
                  <h3 style={{ margin: '16px 0 6px' }}>Blood groups</h3>
                  <Columns unit="members" data={ar.blood_groups.map((b) => ({ label: b.label, full: `Blood group ${b.label}`, value: b.count }))} />
                </section>
              </div>
            </>
          )}

          <div className="grid2">
            <section className="card">
              <div className="card-head">
                <div><h3>Waiting for approval, by area</h3><p className="sub">Areas with the most applications in the queue</p></div>
                <Link className="btn small" to="/approvals">Open queue</Link>
              </div>
              {d.pending_by_unit.length === 0 ? (
                <p className="muted">Nothing is waiting. New applications will appear here.</p>
              ) : (
                <div className="bars">
                  {d.pending_by_unit.map((u) => (
                    <div className="bar" key={u.org_unit.id}>
                      <span>{u.org_unit.name}</span>
                      <div className="t"><i style={{ width: `${(u.pending / max) * 100}%` }} /></div>
                      <b>{fmtNum(u.pending)}</b>
                    </div>
                  ))}
                </div>
              )}
            </section>
            <section className="card">
              <div className="card-head">
                <div><h3>Recent decisions</h3><p className="sub">Latest approvals, returns and rejections</p></div>
                {d.reported_posts ? <Link className="pill warn" to="/moderation?status=reported">{d.reported_posts} reported post{d.reported_posts === 1 ? '' : 's'}</Link> : null}
              </div>
              {d.recent_decisions.length === 0 ? <p className="muted">No decisions yet.</p> : (
                <div>
                  {d.recent_decisions.map((r, i) => (
                    <div className="act" key={i}>
                      <Avatar name={r.actor ?? '?'} size={38} />
                      <div className="who"><b>{r.actor ?? 'Someone'}</b><span>{fmtTime(r.at)}</span></div>
                      <span className={`pill ${DECISION_TONE[r.action] ?? 'mute'}`}>{ACTION_LABEL[r.action] ?? r.action}</span>
                    </div>
                  ))}
                </div>
              )}
            </section>
          </div>

          <div className="grid2">
            <section className="card">
              <div className="card-head">
                <div><h3>New members</h3><p className="sub">Latest approved{d.scope ? ` in ${d.scope.label}` : ''}</p></div>
                <Link className="btn small" to="/members">All members</Link>
              </div>
              {!d.new_members?.length ? <p className="muted">No approved members yet.</p> : (
                <div>
                  {d.new_members.map((m) => (
                    <Link className="act link" key={m.user_id} to={`/people/${m.user_id}`}>
                      <Avatar name={m.name} src={m.photo_url} size={38} />
                      <div className="who"><b>{m.name ?? 'Member'}</b><span>{[m.username ? `@${m.username}` : m.member_id, m.place].filter(Boolean).join(' · ')}</span></div>
                      <span className="muted" style={{ fontSize: 12.5 }}>{fmtTime(m.at)}</span>
                    </Link>
                  ))}
                </div>
              )}
            </section>
            <section className="card">
              <div className="card-head">
                <div><h3>Upcoming events</h3><p className="sub">Published and not finished yet</p></div>
                <Link className="btn small" to="/events">All events</Link>
              </div>
              {!d.upcoming_events?.length ? <p className="muted">No upcoming events. <Link to="/events">Create one</Link>.</p> : (
                <div>
                  {d.upcoming_events.map((e) => (
                    <Link className="act link" key={e.id} to={`/events/${e.id}`}>
                      <span className="ev-date">{e.starts_at ? <><b>{EVENT_DAY.format(new Date(e.starts_at)).split(' ')[0]}</b><small>{EVENT_DAY.format(new Date(e.starts_at)).split(' ')[1]}</small></> : '–'}</span>
                      <div className="who"><b>{e.title}</b><span>{[e.starts_at ? EVENT_TIME.format(new Date(e.starts_at)) : null, e.venue].filter(Boolean).join(' · ')}</span></div>
                      {e.live ? <span className="pill ok">Happening now</span> : <span className="pill mute">{fmtNum(e.registered)} registered</span>}
                    </Link>
                  ))}
                </div>
              )}
            </section>
          </div>
        </>
      )}
    </main>
  )
}
