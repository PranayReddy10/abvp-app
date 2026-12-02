import { useState } from 'react'
import { api } from '../api'
import { fmtNum, fmtTime } from '../format'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Seo {
  counts: { pages: number; events: number; profiles: number; posts: number }
  sitemap_url: string; sitemaps: string[]; indexnow_key_url: string
  last_submitted_at: string | null; last_submitted_count: number | null
  search_console_url: string; bing_url: string
}

/**
 * Search engines: what the sitemap lists (it updates itself with every new member, post and event)
 * and one click to tell search engines about everything right now.
 */
export default function SeoSettings() {
  const { data, error, reload } = useFetch<Seo>('/admin/seo')
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)

  async function submit() {
    setBusy(true); setErr(null); setMsg('')
    try {
      const r = await api.post<{ submitted: number }>('/admin/seo/submit')
      setMsg(`Sent ${fmtNum(r.data.submitted)} links to Bing, Yandex and other IndexNow search engines. Google reads the sitemap below on its own.`)
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <section className="card settings-card" style={{ gridColumn: '1 / -1' }}>
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Search engines (SEO)</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>The sitemap updates itself: new members, public posts and events appear in it straight away. New posts and profiles are also announced to search engines automatically.</p>
        </div>
      </div>
      <ErrorBox error={error ?? err} />
      {!data && !error && <Skeleton rows={3} />}
      {data && (
        <>
          <div className="seo-counts">
            <div><b>{fmtNum(data.counts.pages)}</b><span>Site pages</span></div>
            <div><b>{fmtNum(data.counts.events)}</b><span>Events</span></div>
            <div><b>{fmtNum(data.counts.profiles)}</b><span>Public profiles</span></div>
            <div><b>{fmtNum(data.counts.posts)}</b><span>Public posts</span></div>
          </div>
          <div style={{ display: 'flex', gap: 10, alignItems: 'center', flexWrap: 'wrap' }}>
            <button className="btn primary" disabled={busy} onClick={submit}>{busy ? 'Sending…' : 'Update & notify search engines'}</button>
            <span className="muted" style={{ fontSize: 13 }}>
              {data.last_submitted_at ? `Last sent ${fmtTime(data.last_submitted_at)} · ${fmtNum(data.last_submitted_count)} links` : 'Not sent yet'}
            </span>
          </div>
          {msg && <div className="notice" role="status">{msg}</div>}
          <ol className="seo-steps">
            <li><b>Google:</b> in <a href={data.search_console_url} target="_blank" rel="noreferrer">Search Console → Sitemaps</a> add <code>sitemap.xml</code> once. Google then re-reads it by itself.</li>
            <li><b>Bing:</b> add the same sitemap in <a href={data.bing_url} target="_blank" rel="noreferrer">Bing Webmaster Tools</a> (Bing also feeds Yahoo and DuckDuckGo).</li>
            <li>Sitemap: <a href={data.sitemap_url} target="_blank" rel="noreferrer">{data.sitemap_url}</a> → {data.sitemaps.map((u) => <a key={u} href={u} target="_blank" rel="noreferrer" style={{ marginRight: 8 }}>{u.split('/').pop()}</a>)}</li>
          </ol>
        </>
      )}
    </section>
  )
}
