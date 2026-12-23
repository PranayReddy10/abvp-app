import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { api, ApiError, deletePost } from '../api'
import { Icon, VerifiedBadge } from '../components/icons'
import { Avatar, Empty, ErrorBox, Skeleton } from '../components/ui'
import { fmtNum, fmtTime } from '../format'
import { useFetch } from '../useFetch'

interface Flagged {
  id: number
  body: string | null
  photo_urls: string[]
  videos?: { kind: 'file' | 'youtube' | 'link'; url: string; youtube_id: string | null; thumb_url: string | null }[]
  share_url?: string
  author: { user_id?: number; name: string | null; member_id: string | null; place: string | null; verified: boolean; mobile?: string }
  is_repost?: boolean
  reposts?: number
  repost_of?: {
    id: number; deleted?: boolean; body?: string | null; at?: string | null; hidden?: boolean; share_url?: string
    photo_urls?: string[]; videos?: { kind: string; url: string; thumb_url?: string | null }[]
    author?: { user_id: number | null; name: string; member_id: string | null; username: string | null }
  } | null
  audience: string
  likes: number
  comments: number
  views?: number
  has_video?: boolean
  reports_count: number
  reasons: { reason: string; count: number }[]
  notes: string[]
  reports?: { reason: string; note: string | null; comment: { id: number; author: string; text: string } | null; at: string | null; new: boolean; by: { user_id: number | null; name: string; member_id: string | null; username: string | null } }[]
  reviewed_at?: string | null
  hidden: boolean
  pending?: boolean
  status?: string
  hidden_reason: string | null
  at: string
  edited_at?: string | null
  boost?: { active: boolean; from: string; until: string | null; views: number } | null
}

const TABS = [
  { key: 'approved', label: 'Approved' },
  { key: 'boosted', label: '🚀 Boosted' },
  { key: 'pending', label: 'Waiting approval' },
  { key: 'reported', label: 'Reported' },
  { key: 'rejected', label: 'Not approved' },
  { key: 'hidden', label: 'Hidden' },
  { key: 'all', label: 'All posts' },
]

const AUDIENCE: Record<string, string> = { members: 'Everyone', area: 'District only', vibhag: 'Vibhag' }

/** Community posts members reported, from authors inside the admin's area. */
export default function Moderation() {
  const [params] = useSearchParams()
  const [status, setStatus] = useState(params.get('status') ?? 'approved')
  const [q, setQ] = useState('')
  const [search, setSearch] = useState('')
  const settings = useFetch<{ approval_required: boolean; pending: number; reported?: number; ready?: boolean }>('/admin/moderation/settings')
  const base = `/admin/moderation?status=${status}${search ? `&q=${encodeURIComponent(search)}` : ''}`
  const list = usePagedPosts(base)
  const [busy, setBusy] = useState<number | null>(null)
  const [reasons, setReasons] = useState<Record<number, string>>({})
  const [flash, setFlash] = useState<string | null>(null)
  const [error, setError] = useState<unknown>(null)

  async function toggleApproval() {
    setError(null)
    try {
      await api.put('/admin/moderation/settings', { approval_required: !settings.data?.approval_required })
      settings.reload()
    } catch (e) { setError(e) }
  }

  async function act(p: Flagged, action: 'hide' | 'restore' | 'dismiss' | 'approve') {
    setBusy(p.id)
    setError(null)
    try {
      await api.post(`/admin/moderation/posts/${p.id}`, { action, reason: action === 'hide' ? reasons[p.id] : undefined })
      settings.reload()
      window.dispatchEvent(new Event('abvp:queue-changed'))
      setFlash(action === 'approve' ? 'Approved. The post is live and the author has been told.' : action === 'hide' ? (p.pending ? 'Not approved. The author has been told why.' : 'Post hidden. The author has been told why.') : action === 'restore' ? 'Post is visible again.' : 'Reports dismissed. The post stays up.')
      list.reload()
    } catch (e) {
      setError(e instanceof ApiError && e.fields?.reason ? new ApiError(422, 'REASON', 'Write a short reason before hiding – the author will see it.') : e)
    } finally {
      setBusy(null)
    }
  }

  async function remove(p: Flagged) {
    setError(null)
    try {
      setBusy(p.id)
      if (!(await deletePost(p.id, reasons[p.id]))) return
      setFlash('Post deleted. The author has been told why.')
      settings.reload()
      list.reload()
    } catch (e) { setError(e) } finally { setBusy(null) }
  }

  return (
    <main className="content">
      <div className="page-head">
        <div>
          <h1>Community</h1>
          <p className="muted" style={{ margin: '4px 0 0' }}>Every post in your area – members, delegates and guests. Posts you don’t approve or hide show the author “Not approved” or “Hidden” with your reason. Several reports hide a post automatically until someone reviews it.</p>
        </div>
        <form onSubmit={(e) => { e.preventDefault(); setSearch(q) }}>
          <input className="input" style={{ width: 260 }} placeholder="Search post text" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Search posts" />
        </form>
      </div>
      <section className="card mod-settings">
        <div style={{ flex: 1 }}>
          <b>Posts need approval</b>
          <div className="muted" style={{ fontSize: 13 }}>
            {settings.data?.approval_required
              ? 'On: new posts from members wait here until an admin approves them. Admins’ own posts go live straight away.'
              : 'Off: posts go live straight away. Reports still hide a post until someone reviews it.'}
          </div>
          {settings.data?.ready === false && (
            <div className="notice" style={{ marginTop: 8 }}>
              The server needs its database update before approval can be switched on. On the server run:
              <code style={{ display: 'block', marginTop: 4 }}>cd ~/domains/abvpconnect.org/public_html/api && php artisan migrate --force && php artisan optimize</code>
            </div>
          )}
        </div>
        <button type="button" role="switch" aria-checked={!!settings.data?.approval_required} aria-label="Posts need approval"
          className={`switch ${settings.data?.approval_required ? 'on' : ''}`} disabled={settings.loading} onClick={toggleApproval}><i /></button>
      </section>
      <Composer onPosted={() => { setStatus('approved'); list.reload() }} />
      <div className="chips" role="tablist">
        {TABS.map((t) => (
          <button key={t.key} role="tab" aria-selected={status === t.key} className={`chip ${status === t.key ? 'on' : ''}`} onClick={() => { setStatus(t.key); setFlash(null) }}>
            {t.label}{t.key === 'pending' && settings.data?.pending ? ` · ${settings.data.pending}` : t.key === 'reported' && settings.data?.reported ? ` · ${settings.data.reported}` : status === t.key && list.data ? ` · ${fmtNum(list.total ?? list.data.length)}` : ''}
          </button>
        ))}
      </div>
      <ErrorBox error={settings.error ?? list.error ?? error} />
      {flash && <div className="notice" role="status">{flash}</div>}
      {!list.data && !list.error && <section className="card"><Skeleton rows={4} /></section>}
      {list.data?.length === 0 && (
        <section className="card"><Empty>{status === 'pending' ? 'No posts waiting for approval. 🎉' : status === 'approved' ? 'No live posts yet.' : status === 'rejected' ? 'No posts were turned down.' : status === 'all' ? 'No posts yet.' : status === 'reported' ? 'Nothing waiting for review. 🎉' : status === 'boosted' ? 'No boosted posts yet. Use “Boost post” on any live post shared with everyone.' : 'No hidden posts.'}</Empty></section>
      )}
      <div className="mod-list">
        {list.data?.map((p) => (
          <article key={p.id} className="card mod-card">
            <header className="mod-head">
              <Avatar name={p.author.name} size={40} />
              <div style={{ flex: 1, minWidth: 0 }}>
                {p.author.user_id ? <Link to={`/people/${p.author.user_id}`} className="name-link"><b>{p.author.name}</b></Link> : <b>{p.author.name}</b>} {p.author.verified && <VerifiedBadge />}
                <div className="muted" style={{ fontSize: 12.5 }}>{[p.author.member_id ?? 'Not a member', p.author.place, p.author.mobile, fmtTime(p.at), p.edited_at ? 'Edited' : null, AUDIENCE[p.audience] ?? p.audience].filter(Boolean).join(' · ')}</div>
              </div>
              {p.pending ? <span className="pill warn">Waiting approval</span> : p.status === 'rejected' ? <span className="pill bad">Not approved</span> : p.hidden ? <span className="pill bad">Hidden</span> : p.reports_count > 0 ? <span className="pill warn">{fmtNum(p.reports_count)} report{p.reports_count === 1 ? '' : 's'}</span> : p.repost_of ? <span className="pill mute">{p.body ? 'Quote' : 'Repost'}</span> : null}
            </header>
            {p.repost_of && (
              <div className="mod-repost-tag">↻ {p.body ? 'Quoted' : 'Reposted'}{p.repost_of.author ? <> a post by {p.repost_of.author.user_id ? <Link to={`/people/${p.repost_of.author.user_id}`} className="name-link"><b>{p.repost_of.author.name}</b></Link> : <b>{p.repost_of.author.name}</b>}</> : ' a post that was deleted'}</div>
            )}
            {p.body && <p className="mod-body">{p.body}</p>}
            {p.repost_of && !p.repost_of.deleted && (
              <blockquote className="mod-quote">
                <div className="muted" style={{ fontSize: 12.5 }}>
                  <b style={{ color: 'var(--text)' }}>{p.repost_of.author?.name}</b>{' '}
                  {[p.repost_of.author?.username ? '@' + p.repost_of.author.username : null, p.repost_of.author?.member_id, p.repost_of.at ? fmtTime(p.repost_of.at) : null, `Post #${p.repost_of.id}`].filter(Boolean).join(' · ')}
                  {p.repost_of.hidden && <span className="pill bad" style={{ marginLeft: 6 }}>Original hidden</span>}
                </div>
                {p.repost_of.body && <p className="mod-body">{p.repost_of.body}</p>}
                {(p.repost_of.photo_urls?.length ?? 0) > 0 && <div className="photos">{p.repost_of.photo_urls!.map((u, i) => <a key={i} href={u} target="_blank" rel="noreferrer"><img src={u} alt={`Original photo ${i + 1}`} /></a>)}</div>}
                {p.repost_of.videos?.map((v, i) => v.kind === 'file'
                  ? <video key={i} className="mod-video" src={v.url} controls preload="metadata" />
                  : <a key={i} className="link-card" href={v.url} target="_blank" rel="noreferrer"><span className="link-ic">🔗</span><span><b>Video link</b><small>{v.url}</small></span></a>)}
                {p.repost_of.share_url && !p.repost_of.hidden && <a className="muted" style={{ fontSize: 12.5 }} href={p.repost_of.share_url} target="_blank" rel="noreferrer">Open original post ↗</a>}
              </blockquote>
            )}
            {p.photo_urls.length > 0 && (
              <div className="photos">{p.photo_urls.map((u, i) => <a key={i} href={u} target="_blank" rel="noreferrer"><img src={u} alt={`Photo ${i + 1}`} /></a>)}</div>
            )}
            {p.videos?.map((v, i) => v.kind === 'file'
              ? <video key={i} className="mod-video" src={v.url} controls preload="metadata" />
              : <a key={i} className="link-card" href={v.url} target="_blank" rel="noreferrer">
                  {v.thumb_url ? <img src={v.thumb_url} alt="" /> : <span className="link-ic">🔗</span>}
                  <span><b>{v.kind === 'youtube' ? 'YouTube video' : 'Video link'}</b><small>{v.url}</small></span>
                </a>)}
            <div className="mod-meta">
              {p.reasons.map((r) => <span key={r.reason} className="pill mute">{r.reason} · {r.count}</span>)}
            </div>
            <PostStats post={p} onChanged={list.reload} copy={p.share_url && !p.hidden ? () => copyLink(p.share_url!, setFlash) : undefined} />
            {p.reports && p.reports.length > 0 ? (
              <details className="mod-reports" open={status === 'reported' || p.reports.some((r) => r.new)}>
                <summary><Icon name="flag" size={14} /> <b>{p.reports.length} report{p.reports.length === 1 ? '' : 's'}</b>{p.reports.some((r) => r.new) && p.reviewed_at ? <span className="pill warn">New since your last review</span> : null}</summary>
                <ul>
                  {p.reports.map((r, i) => (
                    <li key={i} className={r.new ? 'new' : ''}>
                      <div className="mod-rep-head">
                        <span className="pill mute">{r.reason}</span>
                        {r.by.user_id ? <Link to={`/people/${r.by.user_id}`} className="name-link"><b>{r.by.name}</b></Link> : <b>{r.by.name}</b>}
                        <span className="muted">{[r.by.username ? '@' + r.by.username : null, r.by.member_id, r.at ? fmtTime(r.at) : null].filter(Boolean).join(' · ')}</span>
                      </div>
                      {r.comment && <div className="mod-rep-comment"><small>Reported comment #{r.comment.id} by <b>{r.comment.author}</b></small>“{r.comment.text}”</div>}
                      {r.note && <div className="mod-rep-note">“{r.note}”</div>}
                    </li>
                  ))}
                </ul>
              </details>
            ) : p.notes.length > 0 && <ul className="mod-notes">{p.notes.map((n, i) => <li key={i}>“{n}”</li>)}</ul>}
            {p.hidden && !p.pending && p.hidden_reason && <p className="muted" style={{ fontSize: 13 }}><Icon name="clock" size={14} /> {p.status === 'rejected' ? 'Reason given to the author: ' : ''}{p.hidden_reason}</p>}
            {p.boost && (
              <p className={`boost-note ${p.boost.active ? 'on' : ''}`}>
                🚀 {p.boost.active ? <>Boosted until <b>{fmtTime(p.boost.until!)}</b></> : <>Boost ended {p.boost.until ? fmtTime(p.boost.until) : ''}</>} · shown at the top of the feed <b>{fmtNum(p.boost.views)}</b> time{p.boost.views === 1 ? '' : 's'}
              </p>
            )}
            {!p.hidden && p.audience === 'members' && <BoostControl post={p} onChanged={list.reload} flash={setFlash} />}
            <footer className="mod-actions">
              {p.pending && (
                <>
                  <button className="btn good" disabled={busy === p.id} onClick={() => act(p, 'approve')}>Approve</button>
                  <input className="input" placeholder="Reason if not approving (the author sees it)" aria-label={`Reason for not approving post ${p.id}`}
                    value={reasons[p.id] ?? ''} onChange={(e) => setReasons({ ...reasons, [p.id]: e.target.value })} />
                  <button className="btn danger" disabled={busy === p.id || !(reasons[p.id] ?? '').trim()} onClick={() => act(p, 'hide')}>Don’t approve</button>
                </>
              )}
              {!p.hidden && (
                <>
                  <input className="input" placeholder="Reason shown to the author (needed to hide)" aria-label={`Reason for hiding post ${p.id}`}
                    value={reasons[p.id] ?? ''} onChange={(e) => setReasons({ ...reasons, [p.id]: e.target.value })} />
                  <button className="btn danger" disabled={busy === p.id || !(reasons[p.id] ?? '').trim()} onClick={() => act(p, 'hide')}>Hide post</button>
                  {p.reports_count > 0 && <button className="btn" disabled={busy === p.id} onClick={() => act(p, 'dismiss')}>Keep, dismiss reports</button>}
                </>
              )}
              {p.hidden && !p.pending && <button className="btn good" disabled={busy === p.id} onClick={() => act(p, 'restore')}>{p.status === 'rejected' ? 'Approve after all' : 'Restore post'}</button>}
              <button className="btn danger" disabled={busy === p.id} onClick={() => remove(p)} title="Delete for good">🗑 Delete</button>
            </footer>
          </article>
        ))}
      </div>
      {list.data && list.data.length > 0 && (
        <nav className="pager mod-pager" aria-label="Pages">
          <span className="muted">{fmtNum((list.page - 1) * PER_PAGE + 1)}–{fmtNum((list.page - 1) * PER_PAGE + list.data.length)} of {fmtNum(list.total ?? list.data.length)}</span>
          {list.pages > 1 && <>
            <button className="btn small" disabled={list.page <= 1 || list.loading} onClick={() => list.setPage(list.page - 1)} aria-label="Previous page">‹ Prev</button>
            {pageList(list.page, list.pages).map((n, i) => n === '…'
              ? <span key={`gap${i}`} className="muted" aria-hidden>…</span>
              : <button key={n} className={`btn small ${n === list.page ? 'primary' : ''}`} aria-current={n === list.page ? 'page' : undefined} disabled={list.loading} onClick={() => list.setPage(n)}>{n}</button>)}
            <button className="btn small" disabled={list.page >= list.pages || list.loading} onClick={() => list.setPage(list.page + 1)} aria-label="Next page">Next ›</button>
          </>}
        </nav>
      )}
    </main>
  )
}

const PER_PAGE = 50

/** The Community list, 50 posts a page, with page numbers. After an action the same page is fetched again. */
function usePagedPosts(base: string) {
  const [data, setData] = useState<Flagged[] | null>(null)
  const [page, setPageState] = useState(1)
  const [total, setTotal] = useState<number | null>(null)
  const [error, setError] = useState<unknown>(null)
  const [loading, setLoading] = useState(false)

  const fetchPage = useCallback(async (n: number) => {
    setLoading(true)
    try {
      const r = await api.get<Flagged[]>(`${base}&page=${n}`)
      setData(r.data)
      setTotal(typeof r.meta.total === 'number' ? r.meta.total : null)
      setError(null)
    } catch (e) { setError(e) } finally { setLoading(false) }
  }, [base])

  // A new tab or search starts again at page 1.
  useEffect(() => { setData(null); setPageState(1); fetchPage(1) }, [fetchPage])

  const pages = Math.max(1, Math.ceil((total ?? 0) / PER_PAGE))
  const setPage = (n: number) => {
    const to = Math.min(Math.max(1, n), pages)
    setPageState(to); fetchPage(to)
    window.scrollTo({ top: 0, behavior: 'smooth' })
  }
  const reload = useCallback(() => { fetchPage(page) }, [fetchPage, page])

  return { data, total, page, pages, setPage, error, loading, reload }
}

/** 1 … 4 5 [6] 7 8 … 20 */
function pageList(page: number, pages: number): (number | '…')[] {
  const out: (number | '…')[] = []
  for (let n = 1; n <= pages; n++) {
    if (n === 1 || n === pages || Math.abs(n - page) <= 1) out.push(n)
    else if (out[out.length - 1] !== '…') out.push('…')
  }
  return out
}

async function copyLink(url: string, flash: (m: string) => void) {
  try { await navigator.clipboard.writeText(url); flash('Link copied. Paste it in WhatsApp or anywhere to share the post.') } catch { window.prompt('Copy this link', url) }
}

const MAX_PHOTOS = 10
const MAX_TEXT = 2000

/** Admins post to the community from here – text, up to 10 photos and a video or YouTube link, live straight away. */
function Composer({ onPosted }: { onPosted: () => void }) {
  const [body, setBody] = useState('')
  const [files, setFiles] = useState<File[]>([])
  const [video, setVideo] = useState<File | null>(null)
  const [link, setLink] = useState('')
  const [showLink, setShowLink] = useState(false)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [done, setDone] = useState(false)
  const [drag, setDrag] = useState(false)
  const photoInput = useRef<HTMLInputElement>(null)
  const videoInput = useRef<HTMLInputElement>(null)
  const empty = !body.trim() && files.length === 0 && !video && !link.trim()

  function addFiles(list: File[]) {
    setErr(null)
    const imgs = list.filter((f) => f.type.startsWith('image/'))
    const vid = list.find((f) => f.type.startsWith('video/'))
    if (imgs.some((f) => f.size > 5 * 1024 * 1024)) setErr(new Error('Each photo can be up to 5 MB.'))
    const ok = imgs.filter((f) => f.size <= 5 * 1024 * 1024)
    if (ok.length) setFiles((cur) => [...cur, ...ok].slice(0, MAX_PHOTOS))
    if (vid) pickVideo(vid)
  }
  function pickVideo(f: File) {
    if (f.size > 50 * 1024 * 1024) { setErr(new Error('Videos can be up to 50 MB. For longer videos, put them on YouTube and add the link.')); return }
    setVideo(f); setLink(''); setShowLink(false)
  }

  async function post(e: FormEvent) {
    e.preventDefault()
    if (empty) return
    setBusy(true); setErr(null); setDone(false)
    try {
      const fd = new FormData()
      if (body.trim()) fd.append('body', body.trim())
      fd.append('audience', 'members')
      files.forEach((f) => fd.append('photos[]', f))
      if (video) fd.append('video', video)
      else if (link.trim()) fd.append('video_url', link.trim())
      await api.post('/posts', fd)
      setBody(''); setFiles([]); setVideo(null); setLink(''); setShowLink(false); setDone(true); onPosted()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  return (
    <form className={`card composer ${drag ? 'drag' : ''}`} onSubmit={post}
      onDragOver={(e) => { e.preventDefault(); setDrag(true) }} onDragLeave={() => setDrag(false)}
      onDrop={(e) => { e.preventDefault(); setDrag(false); addFiles(Array.from(e.dataTransfer.files)) }}>
      <b>Post to the community</b>
      <textarea className="input" rows={3} maxLength={MAX_TEXT} placeholder="Share an update, an announcement, photos or a video with everyone… (you can also drop files here)" value={body} onChange={(e) => setBody(e.target.value)} aria-label="Post text" />
      {files.length > 0 && (
        <div className="photos">{files.map((f, i) => (
          <span key={i} className="ph">
            <img src={URL.createObjectURL(f)} alt={f.name} />
            <button type="button" aria-label={`Remove ${f.name}`} onClick={() => setFiles(files.filter((_, j) => j !== i))}>×</button>
          </span>
        ))}</div>
      )}
      {video && (
        <div className="picked-video">
          <video src={URL.createObjectURL(video)} controls preload="metadata" />
          <span className="muted" style={{ flex: 1, fontSize: 13 }}>{video.name} · {(video.size / 1024 / 1024).toFixed(1)} MB</span>
          <button type="button" className="btn small" onClick={() => setVideo(null)}>Remove</button>
        </div>
      )}
      {showLink && <input className="input" type="url" placeholder="YouTube or video link – https://youtu.be/…" value={link} onChange={(e) => setLink(e.target.value)} aria-label="Video link" />}
      <ErrorBox error={err} />
      {done && <div className="notice" role="status">Posted. Everyone can see it now.</div>}
      <div className="composer-bar">
        <input ref={photoInput} type="file" accept="image/jpeg,image/png,image/webp" multiple hidden onChange={(e) => { addFiles(Array.from(e.target.files ?? [])); e.target.value = '' }} />
        <input ref={videoInput} type="file" accept="video/mp4,video/quicktime,video/webm,video/3gpp" hidden onChange={(e) => { const f = e.target.files?.[0]; if (f) pickVideo(f); e.target.value = '' }} />
        <button type="button" className="btn" disabled={files.length >= MAX_PHOTOS} onClick={() => photoInput.current?.click()}>📷 Photos{files.length ? ` · ${files.length}/${MAX_PHOTOS}` : ''}</button>
        <button type="button" className="btn" disabled={!!video} onClick={() => videoInput.current?.click()}>🎬 Video</button>
        <button type="button" className={`btn ${showLink ? "primary" : ""}`} disabled={!!video} onClick={() => setShowLink(!showLink)}>🔗 YouTube link</button>
        <span className="muted" style={{ fontSize: 12.5, flex: 1, textAlign: 'right' }}>{body.length}/{MAX_TEXT} · everyone sees it</span>
        <button className="btn primary" disabled={busy || empty}>{busy ? (video ? 'Uploading video…' : 'Posting…') : 'Post'}</button>
      </div>
    </form>
  )
}

interface Person { user_id: number | null; name: string; username: string | null; member_id: string | null }
interface CommentRow { id: number; body: string; at: string | null; author: Person }

/** Likes, replies, views and reposts as buttons; likes and replies open a list right in the card. */
function PostStats({ post, onChanged, copy }: { post: Flagged; onChanged: () => void; copy?: () => void }) {
  const [open, setOpen] = useState<'likes' | 'comments' | null>(null)
  const [rows, setRows] = useState<(CommentRow | (Person & { at: string | null }))[] | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [busy, setBusy] = useState<number | null>(null)

  async function show(which: 'likes' | 'comments') {
    if (open === which) { setOpen(null); return }
    setOpen(which); setRows(null); setErr(null)
    try { setRows((await api.get<typeof rows>(`/admin/moderation/posts/${post.id}/${which}`)).data) } catch (x) { setErr(x) }
  }
  async function removeComment(c: CommentRow) {
    const reason = prompt(`Remove this reply by ${c.author.name}? Write the reason they will see:`, 'Breaks the community rules')
    if (!reason || reason.trim().length < 3) return
    setBusy(c.id); setErr(null)
    try {
      await api.del(`/admin/moderation/comments/${c.id}`, { reason: reason.trim() })
      setRows((r) => (r ?? []).filter((x) => !('id' in x) || x.id !== c.id))
      onChanged()
    } catch (x) { setErr(x) } finally { setBusy(null) }
  }

  const who = (a: Person) => (
    <>
      {a.user_id ? <Link to={`/people/${a.user_id}`} className="name-link"><b>{a.name}</b></Link> : <b>{a.name}</b>}
      <span className="muted"> {[a.username ? '@' + a.username : null, a.member_id].filter(Boolean).join(' · ')}</span>
    </>
  )

  return (
    <div className="mod-stats-wrap">
      <div className="mod-stats">
        <button type="button" className={`stat-btn ${open === 'likes' ? 'on' : ''}`} disabled={post.likes === 0} onClick={() => show('likes')} aria-expanded={open === 'likes'}>
          <span className="ic">♥</span><b>{fmtNum(post.likes)}</b> {post.likes === 1 ? 'like' : 'likes'}
        </button>
        <button type="button" className={`stat-btn ${open === 'comments' ? 'on' : ''}`} disabled={post.comments === 0} onClick={() => show('comments')} aria-expanded={open === 'comments'}>
          <span className="ic">💬</span><b>{fmtNum(post.comments)}</b> {post.comments === 1 ? 'reply' : 'replies'}
        </button>
        <span className="stat-btn static" title={post.has_video ? 'People who watched the video in Reels, once each' : 'Views are counted for videos (Reels) only'}>
          <span className="ic">👁</span>{post.has_video ? <><b>{fmtNum(post.views ?? 0)}</b> views</> : <span className="muted">Views: videos only</span>}
        </span>
        {(post.reposts ?? 0) > 0 && <span className="stat-btn static"><span className="ic">↻</span><b>{fmtNum(post.reposts ?? 0)}</b> {post.reposts === 1 ? 'repost' : 'reposts'}</span>}
        {copy && <button type="button" className="btn small" style={{ marginLeft: 'auto' }} onClick={copy}>🔗 Copy link</button>}
      </div>
      {open && (
        <div className="mod-panel">
          <ErrorBox error={err} />
          {!rows && !err && <Skeleton rows={2} />}
          {rows && rows.length === 0 && <p className="muted" style={{ margin: 0 }}>Nothing here yet.</p>}
          {rows && open === 'comments' && (rows as CommentRow[]).map((c) => (
            <div key={c.id} className="mod-comment">
              <Avatar name={c.author.name} size={30} />
              <div style={{ flex: 1, minWidth: 0 }}>
                <div style={{ fontSize: 13 }}>{who(c.author)}{c.at && <span className="muted"> · {fmtTime(c.at)}</span>}</div>
                <p>{c.body}</p>
              </div>
              <button type="button" className="btn small danger" disabled={busy === c.id} onClick={() => removeComment(c)}>{busy === c.id ? 'Removing…' : 'Remove'}</button>
            </div>
          ))}
          {rows && open === 'likes' && (
            <div className="mod-likes">
              {(rows as (Person & { at: string | null })[]).map((l, i) => (
                <div key={i} className="mod-like"><Avatar name={l.name} size={26} /><span style={{ fontSize: 13 }}>{who(l)}</span></div>
              ))}
            </div>
          )}
        </div>
      )}
    </div>
  )
}


/**
 * Boost a live post: it sits at the top of everyone's "For you" feed, marked "Boosted",
 * for the days chosen. Only national admins can boost (the server checks).
 */
function BoostControl({ post, onChanged, flash }: { post: Flagged; onChanged: () => void; flash: (m: string) => void }) {
  const [days, setDays] = useState(3)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const active = !!post.boost?.active
  async function go(stop: boolean) {
    setBusy(true); setErr(null)
    try {
      if (stop) {
        await api.del(`/admin/moderation/posts/${post.id}/boost`)
        flash('Boost stopped. The post is back in its normal place in the feed.')
      } else {
        await api.post(`/admin/moderation/posts/${post.id}/boost`, { days })
        flash(`Boosted for ${days} day${days === 1 ? '' : 's'}. It now shows at the top of everyone’s For you feed, marked “Boosted”.`)
      }
      onChanged()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  return (
    <div className="boost-row">
      <select className="input" value={days} onChange={(e) => setDays(Number(e.target.value))} aria-label={`Boost post ${post.id} for`} disabled={busy}>
        {[1, 3, 7, 14, 30].map((d) => <option key={d} value={d}>{d} day{d === 1 ? '' : 's'}</option>)}
      </select>
      <button className="btn small" disabled={busy} onClick={() => go(false)}>🚀 {active ? 'Extend boost' : 'Boost post'}</button>
      {active && <button className="btn small" disabled={busy} onClick={() => go(true)}>Stop boost</button>}
      <ErrorBox error={err} />
    </div>
  )
}
