import { useState } from 'react'
import { qs } from '../api'
import { useFetch } from '../useFetch'
import { fmtNum } from '../format'
import { ErrorBox, Skeleton } from './ui'
import { Donut, downloadCsv, HBars, Lines, StackedColumns } from './charts'

interface TopPost { id: number; count: number; author: string; username: string | null; text: string; thumb: string | null; kind: 'photo' | 'video' | 'text'; hidden: boolean; likes: number; views: number; comments: number; reposts: number; reports: number; at: string | null; url: string }
interface Day { date: string; posts: number; photos: number; videos: number; text: number; likes: number; comments: number; views: number }
interface Content {
  scope: { label: string }
  days: number
  by_week: boolean
  totals: { posts: number; reposts: number; photos: number; videos: number; youtube: number; text_only: number; likes: number; views: number; comments: number; reports: number; reported_posts: number; hidden: number; posters: number; live: number }
  all_time: { posts: number; photos: number; videos: number; live: number }
  today: { posts: number; photos: number; videos: number }
  busiest: Day | null
  series: Day[]
  top: Record<'liked' | 'viewed' | 'commented' | 'reposted' | 'reported', TopPost[]>
  creators: { name: string; username: string | null; posts: number; photos: number; videos: number; likes: number }[]
  hashtags: { tag: string; posts: number }[]
}

const TOPS = [
  ['liked', '❤️ Most liked', 'likes'],
  ['viewed', '👁 Most viewed', 'views'],
  ['commented', '💬 Most comments', 'comments'],
  ['reposted', '🔁 Most reposted', 'reposts'],
  ['reported', '🚩 Most reported', 'reports'],
] as const
const DAY = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short' })
const FULL = new Intl.DateTimeFormat('en-IN', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' })
const PHOTO = '#eb6834', VIDEO = '#7b4fe0', TEXT = '#2a78d6', YT = '#e0245e'

function Tile({ tone, icon, label, value, sub }: { tone: string; icon: string; label: string; value: number; sub?: string }) {
  return <div className={`kpi tone t-${tone}`}><div className="ic" aria-hidden>{icon}</div><span>{label}</span><b>{fmtNum(value)}</b>{sub && <small>{sub}</small>}</div>
}

/** Community content: what gets posted, how much, and which posts do best (and worst). */
export default function ContentInsights({ unitId }: { unitId: number | null }) {
  const [days, setDays] = useState(30)
  const [top, setTop] = useState<(typeof TOPS)[number][0]>('liked')
  const { data: c, error, loading } = useFetch<Content>(`/admin/insights/content${qs({ days, unit_id: unitId })}`)
  const t = c?.totals
  const perDay = c && c.days ? (t!.posts / c.days).toFixed(1) : null
  const dates = (c?.series ?? []).map((p) => ({ short: DAY.format(new Date(p.date)), full: (c?.by_week ? 'Week of ' : '') + FULL.format(new Date(p.date)) }))
  const topRows = c?.top[top] ?? []
  const measure = TOPS.find((x) => x[0] === top)!

  return (
    <>
      <div className="page-head" style={{ marginTop: 4 }}>
        <span className="muted">{c?.scope.label}</span>
        <div className="chips" role="group" aria-label="Period">
          {[[1, 'Today'], [7, '7 days'], [30, '30 days'], [90, '90 days'], [365, '1 year'], [0, 'All time']].map(([d, l]) => (
            <button key={d} className={`chip ${days === d ? 'on' : ''}`} onClick={() => setDays(d as number)}>{l}</button>
          ))}
        </div>
      </div>
      <ErrorBox error={error} />
      {loading && !c && <Skeleton />}
      {c && t && (
        <>
          <div className="hero-band">
            <div>
              <h3>📅 Today so far</h3>
              <p>{c.busiest ? <>Busiest {c.by_week ? 'week' : 'day'} in this period: <b>{FULL.format(new Date(c.busiest.date))}</b> with {fmtNum(c.busiest.posts)} posts</> : 'No posts in this period yet'}</p>
            </div>
            <div className="nums">
              <div><b>{fmtNum(c.today.posts)}</b><span>posts</span></div>
              <div><b>{fmtNum(c.today.photos)}</b><span>photos</span></div>
              <div><b>{fmtNum(c.today.videos)}</b><span>videos</span></div>
              <div><b>{fmtNum(c.all_time.live)}</b><span>live in Community now</span></div>
              <div><b>{fmtNum(c.all_time.posts)}</b><span>posts ever (no reposts)</span></div>
              <div><b>{fmtNum(c.all_time.photos)} · {fmtNum(c.all_time.videos)}</b><span>photos · videos ever</span></div>
            </div>
          </div>

          <div className="kpis seven">
            <Tile tone="saffron" icon="📝" label="New posts" value={t.posts} sub={`${perDay ? `${perDay} a day · ` : ''}not counting ${fmtNum(t.reposts)} reposts`} />
            <Tile tone="pink" icon="🖼️" label="Photos" value={t.photos} sub={t.posts ? `${(t.photos / t.posts).toFixed(1)} per post` : undefined} />
            <Tile tone="purple" icon="🎬" label="Videos" value={t.videos} sub={t.youtube ? `+ ${fmtNum(t.youtube)} YouTube links` : undefined} />
            <Tile tone="red" icon="❤️" label="Likes" value={t.likes} sub={t.posts ? `${(t.likes / t.posts).toFixed(1)} per post` : undefined} />
            <Tile tone="blue" icon="👁" label="Views" value={t.views} />
            <Tile tone="green" icon="💬" label="Comments" value={t.comments} sub={`${fmtNum(t.reposts)} reposts`} />
            <Tile tone="amber" icon="🚩" label="Reports" value={t.reports} sub={`${fmtNum(t.reported_posts)} posts · ${fmtNum(t.hidden)} hidden`} />
          </div>

          <section className="card">
            <div className="page-head"><h3>Uploads {c.by_week ? 'each week' : 'each day'}</h3>
              <button className="btn small" onClick={() => downloadCsv('abvp-content-by-day.csv', c.series.map((p) => ({ date: p.date, posts: p.posts, photos: p.photos, videos: p.videos, text_only_posts: p.text, likes: p.likes, comments: p.comments, views: p.views })))}>Download CSV</button>
            </div>
            <StackedColumns label="Photos, videos and text posts per day" dates={dates} series={[
              { name: 'Photos', color: PHOTO, values: c.series.map((p) => p.photos) },
              { name: 'Videos', color: VIDEO, values: c.series.map((p) => p.videos) },
              { name: 'Text-only posts', color: TEXT, values: c.series.map((p) => p.text) },
            ]} />
          </section>

          <div className="grid2">
            <section className="card">
              <h3>What members post</h3>
              <Donut center="items" parts={[
                { label: 'Photos', value: t.photos, color: PHOTO },
                { label: 'Uploaded videos', value: t.videos, color: VIDEO },
                { label: 'YouTube links', value: t.youtube, color: YT },
                { label: 'Text-only posts', value: t.text_only, color: TEXT },
              ]} />
            </section>
            <section className="card">
              <h3>Engagement {c.by_week ? 'each week' : 'each day'}</h3>
              <Lines label="Likes, comments and views per day" dates={dates} series={[
                { name: 'Likes', color: '#e0245e', values: c.series.map((p) => p.likes) },
                { name: 'Views', color: 'var(--series-1)', values: c.series.map((p) => p.views) },
                { name: 'Comments', color: 'var(--series-3)', values: c.series.map((p) => p.comments) },
              ]} />
            </section>
          </div>

          <section className="card">
            <div className="page-head">
              <h3>Top posts</h3>
              <div className="top-tabs" role="tablist">
                {TOPS.map(([k, l]) => <button key={k} role="tab" aria-selected={top === k} className={`chip ${top === k ? 'on' : ''}`} onClick={() => setTop(k)}>{l}</button>)}
              </div>
            </div>
            {topRows.length === 0 ? <p className="muted">No posts with {measure[2]} in this period.</p> : (
              <div className="top-list">
                {topRows.map((p, i) => (
                  <a className="top-post" key={p.id} href={p.url} target="_blank" rel="noreferrer">
                    <span className="rank">{i + 1}</span>
                    {p.thumb ? <img className="th" src={p.thumb} alt="" loading="lazy" onError={(e) => { e.currentTarget.style.visibility = "hidden" }} /> : <span className="th">{p.kind === 'video' ? '🎬' : '📝'}</span>}
                    <div style={{ minWidth: 0 }}>
                      <b>{p.author}</b> {p.username && <span className="muted">@{p.username}</span>} {p.hidden && <span className="pill warn">Hidden</span>}
                      <div style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{p.text || <span className="muted">({p.kind})</span>}</div>
                      <div className="meta"><span>❤️ {fmtNum(p.likes)}</span><span>👁 {fmtNum(p.views)}</span><span>💬 {fmtNum(p.comments)}</span><span>🔁 {fmtNum(p.reposts)}</span>{p.reports > 0 && <span>🚩 {p.reports}</span>}{p.at && <span>{DAY.format(new Date(p.at))}</span>}</div>
                    </div>
                    <div className="big"><b>{fmtNum(p.count)}</b><span>{measure[2]}</span></div>
                  </a>
                ))}
              </div>
            )}
          </section>

          <div className="grid2">
            <section className="card">
              <h3>🏆 Top creators</h3>
              <HBars color="linear-gradient(90deg,#eb6834,#f59e2d)" rows={c.creators.map((x) => ({ label: x.name, value: x.posts, hint: `${x.posts} posts · ${x.photos} photos · ${x.videos} videos · ${x.likes} likes` }))} />
            </section>
            <section className="card">
              <h3># Trending hashtags</h3>
              {c.hashtags.length === 0 ? <p className="muted">No hashtags used in this period.</p> : (
                <>
                  <div className="tagcloud">{c.hashtags.map((h, i) => <span key={h.tag} style={{ fontSize: 13 + Math.max(0, 6 - i) }}>{h.tag} · {h.posts}</span>)}</div>
                  <HBars color="var(--series-1)" rows={c.hashtags.slice(0, 8).map((h) => ({ label: h.tag, value: h.posts, hint: `${h.posts} posts` }))} />
                </>
              )}
            </section>
          </div>
        </>
      )}
    </>
  )
}
