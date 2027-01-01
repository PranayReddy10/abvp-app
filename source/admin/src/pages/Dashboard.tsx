import { Link } from 'react-router-dom'
import { useAuth } from '../auth'
import { Icon } from '../components/icons'
import { Avatar, ErrorBox, Skeleton } from '../components/ui'
import { ACTION_LABEL, fmtNum, fmtTime } from '../format'
import type { Dashboard as D } from '../types'
import { useFetch } from '../useFetch'
import { Columns, HBars, Lines, Split } from '../components/charts'
import './dashboard.css'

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

  const queue = d ? [
    { n: d.pending_applications, label: 'Membership applications to review', to: '/approvals', tone: 'warn' },
    { n: d.pending_posts ?? 0, label: 'Community posts waiting for approval', to: '/moderation?status=pending', tone: 'warn' },
    { n: d.open_help ?? 0, label: 'Help desk tickets still open', to: '/help-desk', tone: 'warn' },
    { n: d.reported_posts ?? 0, label: 'Reported posts to check', to: '/moderation?status=reported', tone: 'bad' },
    { n: d.returned_for_correction, label: 'Applications sent back – waiting on applicants', to: '/approvals', tone: 'mute' },
  ].filter((i) => i.n > 0) : []
  const waiting = queue.filter((i) => i.tone !== 'mute').reduce((a, i) => a + i.n, 0)

  return (
    <main className="content dash">
      <div className="dash-head">
        <div>
          <h1>{greet}{first ? `, ${first}` : ''}</h1>
          <p>Here is what needs you today{d?.scope ? ` in ${d.scope.label}` : ''}.</p>
        </div>
        <Link className="dash-btn" to="/approvals"><Icon name="approvals" size={17} /> Review applications</Link>
      </div>
      <ErrorBox error={error} />
      {loading && !d && <section className="d-panel"><Skeleton /></section>}
      {d && (
        <>
          {d.announcement && (
            <Link to="/settings#status" className={`dash-banner ${d.announcement.level}`}>
              <span>Banner showing now</span><b>{d.announcement.text}</b>
              <small>{d.announcement.until ? `until ${fmtTime(d.announcement.until)}` : 'Edit'}</small>
            </Link>
          )}

          <div className="dash-top">
            <section className="d-queue" aria-labelledby="q-title">
              <div className="d-queue-head">
                <div><h2 id="q-title">To do</h2><p>Things waiting for someone in your team</p></div>
                {waiting > 0 && <span className="d-queue-total" aria-label={`${waiting} waiting`}>{fmtNum(waiting)}</span>}
              </div>
              {queue.length === 0
                ? <p className="d-queue-done">All caught up. Nothing is waiting.</p>
                : <div className="d-queue-list">{queue.map((i) => (
                    <Link key={i.label} to={i.to} className={`d-queue-row ${i.tone}`}><b>{fmtNum(i.n)}</b><span>{i.label}</span><span className="d-go">Open</span></Link>
                  ))}</div>}
            </section>
            <div className="d-figures">
              <Link to="/members" className="d-figure">
                <span>Approved members</span>
                <b>{fmtNum(d.approved_members)}</b>
                <small><span><em className="good">+{fmtNum(d.approved_this_month)}</em> this month</span>{d.active_now !== undefined && <span><em>{fmtNum(d.active_now)}</em> active now</span>}</small>
              </Link>
              <Link to="/approvals" className="d-figure">
                <span>Waiting for approval</span>
                <b>{fmtNum(d.pending_applications)}</b>
                <small>{d.pending_over_7_days > 0 ? <span><em className="warn">{fmtNum(d.pending_over_7_days)}</em> waiting over 7 days</span> : <span>On time, none over 7 days</span>}</small>
              </Link>
              <Link to="/approvals" className="d-figure">
                <span>Returned for correction</span>
                <b>{fmtNum(d.returned_for_correction)}</b>
                <small>Waiting on applicants</small>
              </Link>
              <Link to="/approvals" className="d-figure">
                <span>Decided today</span>
                <b>{fmtNum(d.decided_today)}</b>
                <small>Approved, returned or rejected</small>
              </Link>
            </div>
          </div>

          {w && today && (
            <div className="dash-grid">
              <section className="d-panel">
                <div className="d-panel-head">
                  <div><h3>App today</h3><p>People using the app and website</p></div>
                  <Link className="dash-link" to="/analytics">Open analysis</Link>
                </div>
                <div className="d-today">
                  <div><b>{fmtNum(w.totals.active_today)}</b><span>active today</span></div>
                  <div><b>{fmtNum(today.signups)}</b><span>new sign-ups</span></div>
                  <div><b>{fmtNum(today.posts)}</b><span>posts</span></div>
                  <div><b>{fmtNum(today.tickets)}</b><span>help desk tickets</span></div>
                </div>
                <Columns data={w.series.map((s) => ({ label: WEEKDAY.format(new Date(s.day)), full: LONG_DAY.format(new Date(s.day)), value: s.active }))} unit="active" />
                <p className="d-foot-note">{fmtNum(w.totals.active_7d)} of {fmtNum(w.totals.people)} people active in the last 7 days</p>
              </section>
              {ar ? (
                <section className="d-panel">
                  <div className="d-panel-head"><div><h3>Where members use the app</h3><p>{fmtNum(ar.summary.active_7d)} of {fmtNum(ar.summary.members)} active this week</p></div></div>
                  <Split parts={ar.platforms.map((p, i) => ({ label: p.label, value: p.count, color: ['var(--series-1)', 'var(--series-2)', 'var(--series-3)'][i] }))} />
                  <h3 className="d-panel-sub">Blood groups</h3>
                  <Columns unit="members" data={ar.blood_groups.map((b) => ({ label: b.label, full: `Blood group ${b.label}`, value: b.count }))} />
                </section>
              ) : <section className="d-panel"><div className="d-panel-head"><div><h3>Decided today</h3><p>Approved, returned or rejected</p></div></div><b className="num" style={{ fontSize: 34 }}>{fmtNum(d.decided_today)}</b></section>}
            </div>
          )}

          {ar && (
            <section className="d-panel">
              <div className="d-panel-head">
                <div><h3>Last 30 days</h3><p>+{fmtNum(ar.summary.new)} new members{ar.summary.growth !== null ? ` (${ar.summary.growth > 0 ? 'up' : ar.summary.growth < 0 ? 'down' : ''} ${Math.abs(ar.summary.growth)}% on the 30 days before)` : ''}, {fmtNum(ar.summary.posts)} posts</p></div>
                <Link to="/analytics" className="dash-link">Full analysis</Link>
              </div>
              <Lines label="New members and posts in the last 30 days"
                dates={ar.series.map((p) => ({ short: SHORT_DAY.format(new Date(p.date)), full: LONG_DAY.format(new Date(p.date)) }))}
                series={[
                  { name: 'New members', color: 'var(--series-1)', values: ar.series.map((p) => p.members) },
                  { name: 'Posts', color: 'var(--series-2)', values: ar.series.map((p) => p.posts) },
                ]} />
            </section>
          )}

          <div className="dash-grid">
            {ar && (
              <section className="d-panel">
                <div className="d-panel-head"><div><h3>Members by {kind}</h3><p>Top {Math.min(10, ar.areas.length)}, with new members in 30 days</p></div></div>
                <HBars rows={[...ar.areas].sort((x, y) => y.members - x.members).filter((x) => x.members).slice(0, 10)
                  .map((x) => ({ label: x.name, value: x.members, hint: `+${x.new} new, ${x.active_rate ?? 0}% active this week` }))} />
              </section>
            )}
            <section className="d-panel">
              <div className="d-panel-head">
                <div><h3>Waiting for approval, by area</h3><p>Areas with the most applications in the queue</p></div>
                <Link className="dash-link" to="/approvals">Open queue</Link>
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
          </div>

          <div className="dash-grid three">
            <section className="d-panel">
              <div className="d-panel-head">
                <div><h3>Recent decisions</h3><p>Latest approvals, returns and rejections</p></div>
                {d.reported_posts ? <Link className="pill warn" to="/moderation?status=reported">{d.reported_posts} reported post{d.reported_posts === 1 ? '' : 's'}</Link> : null}
              </div>
              {d.recent_decisions.length === 0 ? <p className="muted">No decisions yet.</p> : (
                <div className="d-rows">
                  {d.recent_decisions.map((r, i) => (
                    <div className="d-row" key={i}>
                      <Avatar name={r.actor ?? '?'} size={36} />
                      <div className="d-who"><b>{r.actor ?? 'Someone'}</b><small><span>{fmtTime(r.at)}</span></small></div>
                      <span className={`pill ${DECISION_TONE[r.action] ?? 'mute'}`}>{ACTION_LABEL[r.action] ?? r.action}</span>
                    </div>
                  ))}
                </div>
              )}
            </section>
            <section className="d-panel">
              <div className="d-panel-head">
                <div><h3>New members</h3><p>Latest approved{d.scope ? ` in ${d.scope.label}` : ''}</p></div>
                <Link className="dash-link" to="/members">All members</Link>
              </div>
              {!d.new_members?.length ? <p className="muted">No approved members yet.</p> : (
                <div className="d-rows">
                  {d.new_members.map((m) => (
                    <Link className="d-row" key={m.user_id} to={`/people/${m.user_id}`}>
                      <Avatar name={m.name} src={m.photo_url} size={36} />
                      <div className="d-who"><b>{m.name ?? 'Member'}</b><small>{[m.username ? `@${m.username}` : m.member_id, m.place].filter(Boolean).map((t) => <span key={t}>{t}</span>)}</small></div>
                      <span className="d-when">{fmtTime(m.at)}</span>
                    </Link>
                  ))}
                </div>
              )}
            </section>
            <section className="d-panel">
              <div className="d-panel-head">
                <div><h3>Upcoming events</h3><p>Published and not finished yet</p></div>
                <Link className="dash-link" to="/events">All events</Link>
              </div>
              {!d.upcoming_events?.length ? <p className="muted">No upcoming events. <Link to="/events">Create one</Link>.</p> : (
                <div className="d-rows">
                  {d.upcoming_events.map((e) => (
                    <Link className="d-row" key={e.id} to={`/events/${e.id}`}>
                      <span className="d-day">{e.starts_at ? <><b>{EVENT_DAY.format(new Date(e.starts_at)).split(' ')[0]}</b><small>{EVENT_DAY.format(new Date(e.starts_at)).split(' ')[1]}</small></> : '–'}</span>
                      <div className="d-who"><b>{e.title}</b><small>{[e.starts_at ? EVENT_TIME.format(new Date(e.starts_at)) : null, e.venue].filter(Boolean).map((t) => <span key={t as string}>{t}</span>)}</small></div>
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
