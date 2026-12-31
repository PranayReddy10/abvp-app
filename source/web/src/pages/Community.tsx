import { AnimatePresence, motion } from 'framer-motion'
import { Fragment, useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import { createPortal } from 'react-dom'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { api } from '../api'
import { shrinkImage } from '../shrink'
import { Photos, Videos, type Video } from '../components/PostMedia'
import Reels from '../components/Reels'
import { BLOCKED_EVENT, blockMember } from '../blocking'
import { nameOf, useAuth } from '../auth'
import { Avatar, ErrorBox, Icon, Orbs, Reveal, Skeleton, ago, Tick } from '../components/ui'
import { applySeo, useSeo } from '../seo'
import { track } from '../analytics'
import { useFetch } from '../useFetch'
import { profilePath } from '../paths'
import { adFor, loadAds, type AdConfig } from '../ads'
import { AdCard } from '../components/AdCard'
import { SaveButton } from '../components/SavePost'
import { TaggedLine, TagPicker, TagRequest, type TaggedPerson, type TagSuggestion } from '../components/PostPeople'

interface Author { name: string; member_id: string | null; verified: boolean; place: string | null; photo_url: string | null }
interface Post {
  id: number; author: Author; body: string | null; audience: string; audience_label: string; photo_urls: string[]; thumb_urls?: string[]
  likes: number; comments: number; reposts: number; liked: boolean; reposted: boolean; saved?: boolean; is_mine: boolean; hidden: boolean; pending?: boolean; status?: 'live' | 'pending' | 'rejected' | 'hidden' | 'review'; status_reason?: string | null; at: string; edited_at?: string | null
  repost_of: Post | null
  videos?: Video[]
  share_url?: string
  following_author?: boolean
  people?: TaggedPerson[]
  my_tag?: 'pending' | 'approved' | null
  boosted?: boolean
}

/** Tagged people on a post, and my own tag request – kept on the card as I approve or remove. */
function PostTags({ s }: { s: Post }) {
  const [people, setPeople] = useState<TaggedPerson[]>(s.people ?? [])
  const [mine, setMine] = useState<string | null>(s.my_tag ?? null)
  const { me } = useAuth()
  return (
    <>
      <TaggedLine postId={s.id} people={people} mine={mine} onChanged={(p, m) => { setPeople(p); setMine(m) }} />
      {mine === 'pending' && <TagRequest postId={s.id} author={s.author.name} onDone={(ok) => {
        setMine(ok ? 'approved' : null)
        if (ok && me?.profile) setPeople((cur) => [...cur, { member_id: me.profile!.member_id, username: me.profile!.username ?? null, name: me.profile!.full_name ?? nameOf(me) }])
      }} />}
    </>
  )
}
interface Reply { id: number; body: string; author: Author; is_mine: boolean; at: string }

const REASONS: [string, string][] = [['abuse', 'Abusive or hateful'], ['false_info', 'False information'], ['spam', 'Spam'], ['private_info', "Shares someone's private details"], ['other', 'Something else']]
/** Was written by this member, or quotes or reposts something they wrote. */
const byMember = (p: Post, id: string) => p.author.member_id === id || p.repost_of?.author.member_id === id
const shown = (p: Post) => (!p.body && !p.photo_urls.length && !p.videos?.length && p.repost_of ? p.repost_of : p)

function Body({ text, onTag }: { text: string; onTag: (t: string) => void }) {
  return <p translate="no" style={{ fontSize: 16, lineHeight: 1.6, whiteSpace: 'pre-line', overflowWrap: 'anywhere' }}>{text.split(/(#[\p{L}\p{M}\p{N}_]{2,40})/u).map((part, i) => (
    part.startsWith('#') ? <button key={i} className="tagged" onClick={(e) => { e.stopPropagation(); onTag(part.slice(1)) }}>{part}</button> : part
  ))}</p>
}

/** The author's name or photo: opens their profile page. */
function ProfileLink({ a, children }: { a: Author; children: React.ReactNode }) {
  if (!a.member_id) return <>{children}</>
  return <Link to={profilePath(a)} className="profile-link" onClick={(e) => e.stopPropagation()}>{children}</Link>
}

/** What the author sees on their own post that is not public: waiting, not approved (with the admin's reason), or hidden. */
function PostStatus({ p }: { p: Post }) {
  const st = p.status ?? (p.pending ? 'pending' : 'review')
  const label = { pending: 'Waiting for approval – only you can see it', rejected: 'Not approved by an admin – only you can see it', hidden: 'Hidden by an admin – only you can see it', review: 'Hidden after reports – waiting for review', live: '' }[st]
  return (
    <div className={`post-status ${st}`}>
      <b>{st === 'pending' ? '⏳' : '⛔'} {label}</b>
      {p.status_reason && st !== 'pending' && <span>Reason: {p.status_reason}</span>}
    </div>
  )
}

/** Share a post: the phone's share sheet (WhatsApp, Telegram…) or copy the link on a computer. */
async function sharePost(p: Post, toast: (m: string) => void) {
  const url = p.share_url ?? `${window.location.origin}/community/post/${p.id}`
  // Only the link: WhatsApp and others build the card (author, text, photo) from the page itself.
  track('share', { content_type: 'post' })
  try {
    if (navigator.share) { await navigator.share({ url }); return }
  } catch { return /* cancelled */ }
  try { await navigator.clipboard.writeText(url); toast('Link copied – paste it anywhere.') } catch { toast(url) }
}

function Menu({ p, onDelete, onReport, onBlock, onEdit }: { p: Post; onDelete: () => void; onReport: () => void; onBlock: () => void; onEdit: () => void }) {
  const s = shown(p)
  const [open, setOpen] = useState(false)
  return (
    <div style={{ position: 'relative', marginLeft: 'auto' }}>
      <button className="icon-btn sm" aria-label="More" aria-expanded={open} onClick={(e) => { e.stopPropagation(); setOpen(!open) }}>⋯</button>
      <AnimatePresence>{open && (
        <motion.div className="pop" initial={{ opacity: 0, y: -6, scale: .96 }} animate={{ opacity: 1, y: 0, scale: 1 }} exit={{ opacity: 0, y: -6 }} onMouseLeave={() => setOpen(false)}>
          {p.is_mine && !(p.repost_of && !p.body) && <button onClick={() => { setOpen(false); onEdit() }}><Icon name="edit" size={16} /> Edit text</button>}
          {p.is_mine ? <button onClick={() => { setOpen(false); onDelete() }}><Icon name="trash" size={16} /> Delete post</button>
            : <button onClick={() => { setOpen(false); onReport() }}><Icon name="flag" size={16} /> Report post</button>}
          {!s.is_mine && s.author.member_id && <button className="bad-text" onClick={() => { setOpen(false); onBlock() }}><Icon name="close" size={16} /> Block {s.author.name}</button>}
        </motion.div>
      )}</AnimatePresence>
    </div>
  )
}

/** The author changes the text of their post. Photos and videos stay as they are. */
function EditText({ p, onSaved, onCancel }: { p: Post; onSaved: (p: Post) => void; onCancel: () => void }) {
  const [text, setText] = useState(p.body ?? '')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const needsText = !p.photo_urls.length && !p.videos?.length && !p.repost_of
  const save = async () => {
    setBusy(true); setErr(null)
    try { onSaved((await api.patch<Post>(`/posts/${p.id}`, { body: text })).data) } catch (e) { setErr(e) } finally { setBusy(false) }
  }
  return (
    <div className="edit-text" onClick={(e) => e.stopPropagation()}>
      <textarea className="input" rows={4} autoFocus maxLength={5000} value={text} onChange={(e) => setText(e.target.value)} aria-label="Post text" />
      <p className="muted" style={{ fontSize: 12.5, margin: 0 }}>Only the text can be changed. Photos and videos stay as they are.</p>
      <ErrorBox error={err} />
      <div className="row" style={{ display: 'flex', gap: 8, justifyContent: 'flex-end' }}>
        <button className="btn ghost small" onClick={onCancel} disabled={busy}>Cancel</button>
        <button className="btn primary small" onClick={save} disabled={busy || (needsText && !text.trim()) || text === (p.body ?? '')}>{busy ? 'Saving…' : 'Save'}</button>
      </div>
    </div>
  )
}

function PostCard({ p, i, onLike, onRepost, onUndoRepost, onOpen, onTag, onPhoto, onDelete, onReport, onShare, onBlock, onReel, onEdited }: {
  p: Post; i: number; onLike: () => void; onRepost: () => void; onUndoRepost: () => void; onOpen: () => void; onTag: (t: string) => void; onPhoto: (u: string) => void; onDelete: () => void; onReport: () => void; onShare: () => void
  onBlock: () => void; onReel: (p: Post) => void; onEdited: (p: Post) => void
}) {
  const s = shown(p)
  const [repostMenu, setRepostMenu] = useState(false)
  const [editing, setEditing] = useState(false)
  return (
    <motion.article className="post clickable" layout initial={{ opacity: 0, y: 20 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, scale: .97 }} transition={{ delay: Math.min(i, 6) * .04 }} onClick={onOpen}>
      {p.boosted && <span className="boosted-tag"><Icon name="fire" size={14} /> Boosted</span>}
      {s !== p && <span className="muted" style={{ fontSize: 13, fontWeight: 700, display: 'flex', gap: 6 }}><Icon name="repeat" size={14} /> {p.is_mine ? 'You' : p.author.name} reposted</span>}
      {p.hidden && <PostStatus p={p} />}
      <div className="who">
        <ProfileLink a={s.author}><Avatar name={s.author.name} src={s.author.photo_url} size={44} /></ProfileLink>
        <div style={{ minWidth: 0 }}>
          <ProfileLink a={s.author}><b>{s.author.name}{s.author.verified && <Tick size={16} />}</b></ProfileLink>
          <div className="muted" style={{ fontSize: 13.5 }}>{[s.author.place, ago(s.at), s.audience !== 'members' ? s.audience_label : null, (p === s ? p.edited_at : s.edited_at) ? 'Edited' : null].filter(Boolean).join(' · ')}</div>
        </div>
        <Menu p={p} onDelete={onDelete} onReport={onReport} onBlock={onBlock} onEdit={() => setEditing(true)} />
      </div>
      {editing ? <EditText p={p} onCancel={() => setEditing(false)} onSaved={(n) => { setEditing(false); onEdited(n) }} /> : <>
        {p !== s && p.body && <Body text={p.body} onTag={onTag} />}
        {p === s && s.body && <Body text={s.body} onTag={onTag} />}
      </>}
      {p !== s && s.body && <Body text={s.body} onTag={onTag} />}
      <Photos urls={s.photo_urls} thumbs={s.thumb_urls} onOpen={onPhoto} />
      <Videos videos={s.videos} onReel={s.hidden ? undefined : () => onReel(s)} />
      <PostTags s={s} />
      <div className="acts" onClick={(e) => e.stopPropagation()}>
        <button onClick={onOpen} aria-label="Replies"><Icon name="reply" size={18} /> {s.comments || ''}</button>
        <span className="repost-wrap">
          <button className={s.reposted ? 'on-green' : ''} onClick={() => (s.reposted ? setRepostMenu((m) => !m) : onRepost())} aria-label={s.reposted ? 'Reposted – tap to undo' : 'Repost'} aria-expanded={s.reposted ? repostMenu : undefined}><Icon name="repeat" size={18} /> {s.reposts || ''}</button>
          {repostMenu && s.reposted && (
            <span className="repost-menu" role="menu">
              <button role="menuitem" onClick={() => { setRepostMenu(false); onUndoRepost() }}><Icon name="repeat" size={16} /> Undo repost</button>
            </span>
          )}
        </span>
        <motion.button className={s.liked ? 'on' : ''} onClick={onLike} whileTap={{ scale: 1.35 }} aria-label={s.liked ? 'Unlike' : 'Like'}>
          <svg width="19" height="19" viewBox="0 0 24 24" fill={s.liked ? 'currentColor' : 'none'} stroke="currentColor" strokeWidth="2"><path d="M20.8 4.6a5.5 5.5 0 00-7.8 0L12 5.7l-1-1.1a5.5 5.5 0 00-7.8 7.8l1 1.1L12 21l7.8-7.5 1-1.1a5.5 5.5 0 000-7.8z" /></svg> {s.likes || ''}
        </motion.button>
        {!p.hidden && <button onClick={onShare} aria-label="Share"><Icon name="send" size={18} /> Share</button>}
        {!s.hidden && <SaveButton id={s.id} saved={s.saved} />}
      </div>
    </motion.article>
  )
}

const MAX_PHOTOS = 10
const MAX_VIDEO_MB = 50

function Composer({ onPosted }: { onPosted: (p: Post) => void }) {
  const { me } = useAuth()
  const [text, setText] = useState('')
  const [files, setFiles] = useState<File[]>([])
  const [video, setVideo] = useState<File | null>(null)
  const [link, setLink] = useState('')
  const [showLink, setShowLink] = useState(false)
  const [audience, setAudience] = useState('members')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [note, setNote] = useState('')
  const [tags, setTags] = useState<TagSuggestion[]>([])
  const [showTags, setShowTags] = useState(false)
  const input = useRef<HTMLInputElement>(null)
  const vinput = useRef<HTMLInputElement>(null)
  const previews = files.map((f) => URL.createObjectURL(f))
  const vpreview = video ? URL.createObjectURL(video) : null
  useEffect(() => () => { previews.forEach((u) => URL.revokeObjectURL(u)); if (vpreview) URL.revokeObjectURL(vpreview) })
  // Opened from an ad's "Post now" button (/community#new): jump to the box and focus it.
  useEffect(() => {
    if (window.location.hash !== '#new') return
    const el = document.getElementById('new-post') as HTMLTextAreaElement | null
    if (el) { el.scrollIntoView({ block: 'center' }); el.focus() }
  }, [])
  if (!me) return null
  const vibhags = me.profile?.vibhags ?? []
  const hasVideo = !!video || !!link.trim()
  const ready = !!text.trim() || files.length > 0 || hasVideo

  async function addPhotos(list: File[]) {
    const picked = list.filter((f) => f.type.startsWith('image/'))
    if (!picked.length) return
    setNote('Preparing photos…')
    // Made smaller here first, so even 10 camera photos upload quickly.
    const imgs = await Promise.all(picked.slice(0, MAX_PHOTOS).map(shrinkImage))
    const big = imgs.filter((f) => f.size > 5 * 1024 * 1024)
    const ok = imgs.filter((f) => f.size <= 5 * 1024 * 1024)
    const over = files.length + ok.length > MAX_PHOTOS || picked.length > MAX_PHOTOS
    setFiles((cur) => [...cur, ...ok].slice(0, MAX_PHOTOS))
    setNote(big.length ? `${big.length} photo${big.length === 1 ? ' is' : 's are'} over 5 MB and was left out.` : over ? `Up to ${MAX_PHOTOS} photos in one post.` : '')
  }
  function addVideo(f?: File) {
    if (!f) return
    if (f.size > MAX_VIDEO_MB * 1024 * 1024) { setNote(`Videos can be up to ${MAX_VIDEO_MB} MB. For longer videos, put them on YouTube and add the link.`); return }
    setVideo(f); setLink(''); setShowLink(false); setNote('')
  }

  async function post(e: FormEvent) {
    e.preventDefault()
    setBusy(true); setErr(null)
    try {
      const fd = new FormData()
      if (text.trim()) fd.append('body', text.trim())
      const [aud, vid] = audience.split(':')
      fd.append('audience', aud)
      if (vid) fd.append('vibhag_id', vid)
      files.forEach((f) => fd.append('photos[]', f))
      if (video) fd.append('video', video)
      else if (link.trim()) fd.append('video_url', link.trim())
      if (tags.length) fd.append('people', tags.map((x) => x.username).join(','))
      const r = await api.post<Post>('/posts', fd)
      onPosted(r.data); setText(''); setFiles([]); setVideo(null); setLink(''); setShowLink(false); setNote(''); setTags([]); setShowTags(false)
      track('post_create', { photos: files.length, video: hasVideo ? 1 : 0 })
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  return (
    <form className="post composer" onSubmit={post}
      onDragOver={(e) => e.preventDefault()}
      onDrop={(e) => { e.preventDefault(); const list = Array.from(e.dataTransfer.files); const v = list.find((f) => f.type.startsWith('video/')); if (v) addVideo(v); addPhotos(list) }}>
      <div className="who" style={{ alignItems: 'flex-start' }}>
        {me.profile?.member_id
          ? <Link to={profilePath(me.profile)} title="My profile" aria-label="My profile" style={{ display: 'inline-flex' }}><Avatar name={nameOf(me) || '?'} src={me.profile?.photo_url} size={44} /></Link>
          : <Avatar name={nameOf(me) || '?'} src={me.profile?.photo_url} size={44} />}
        <textarea className="input" style={{ minHeight: 84, border: 0, background: 'var(--bg)', paddingTop: 12 }} id="new-post" placeholder="Share news, photos or a video from your unit… add #hashtags" maxLength={2000} value={text} onChange={(e) => setText(e.target.value)} aria-label="New post" />
      </div>
      {previews.length > 0 && (
        <div className="photos">{previews.map((u, i) => (
          <div key={u} style={{ position: 'relative' }}><img src={u} alt="" /><button type="button" className="x-btn" aria-label="Remove photo" onClick={() => setFiles(files.filter((_, j) => j !== i))}>×</button></div>
        ))}</div>
      )}
      {vpreview && <div style={{ position: 'relative' }}><video className="post-video" src={vpreview} controls preload="metadata" /><button type="button" className="x-btn" aria-label="Remove video" onClick={() => setVideo(null)}>×</button></div>}
      {showLink && <input className="input" type="url" placeholder="Paste a YouTube or video link (https://…)" value={link} onChange={(e) => setLink(e.target.value)} aria-label="Video link" autoFocus />}
      {showTags
        ? <TagPicker value={tags} onChange={setTags} onClose={() => setShowTags(false)} />
        : tags.length > 0 && <button type="button" className="tagged-btn" onClick={() => setShowTags(true)}><Icon name="user" size={15} /> with <b>{tags.map((x) => x.name).join(', ')}</b></button>}
      {note && <div className="hint">{note}</div>}
      <ErrorBox error={err} />
      <div className="composer-bar">
        <button type="button" className="tool" disabled={files.length >= MAX_PHOTOS} onClick={() => input.current?.click()}><Icon name="image" size={18} /> Photos{files.length ? ` ${files.length}/${MAX_PHOTOS}` : ''}</button>
        <input ref={input} type="file" accept="image/jpeg,image/png,image/webp" multiple hidden onChange={(e) => { addPhotos(Array.from(e.target.files ?? [])); e.target.value = '' }} />
        <button type="button" className="tool" disabled={hasVideo} onClick={() => vinput.current?.click()}><Icon name="camera" size={18} /> Video</button>
        <input ref={vinput} type="file" accept="video/mp4,video/quicktime,video/webm,video/3gpp" hidden onChange={(e) => { addVideo(e.target.files?.[0]); e.target.value = '' }} />
        <button type="button" className="tool" disabled={!!video} onClick={() => setShowLink(!showLink)}><Icon name="globe" size={18} /> Link</button>
        <button type="button" className={`tool${tags.length ? ' on' : ''}`} onClick={() => setShowTags(!showTags)} aria-expanded={showTags}><Icon name="user" size={18} /> Tag{tags.length ? ` ${tags.length}` : ''}</button>
        <select className="input" style={{ height: 38, width: 'auto', borderRadius: 999, fontSize: 14 }} value={audience} onChange={(e) => setAudience(e.target.value)} aria-label="Who can see this">
          <option value="members">Everyone</option>
          {me.profile?.org_unit && <option value="area">Only my district</option>}
          {vibhags.map((v) => <option key={v.id} value={`vibhag:${v.id}`}>{v.name}</option>)}
        </select>
        <span className="muted" style={{ fontSize: 13, marginLeft: 'auto' }}>{2000 - text.length}</span>
        <button className="btn primary sm" disabled={busy || !ready}>{busy ? (video ? 'Uploading video…' : 'Posting…') : 'Post'}</button>
      </div>
    </form>
  )
}

function Drawer({ children, onClose }: { children: React.ReactNode; onClose: () => void }) {
  useEffect(() => {
    const k = (e: KeyboardEvent) => e.key === 'Escape' && onClose()
    window.addEventListener('keydown', k)
    return () => window.removeEventListener('keydown', k)
  }, [onClose])
  return createPortal(
    <motion.div className="scrim" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onClick={onClose}>
      <motion.div className="modal" role="dialog" aria-modal="true" initial={{ y: 40, opacity: 0 }} animate={{ y: 0, opacity: 1 }} exit={{ y: 40, opacity: 0 }} transition={{ type: 'spring', stiffness: 260, damping: 26 }} onClick={(e) => e.stopPropagation()}>
        <button className="icon-btn sm" style={{ position: 'absolute', right: 14, top: 14 }} onClick={onClose} aria-label="Close"><Icon name="close" size={18} /></button>
        {children}
      </motion.div>
    </motion.div>, document.body)
}

function Thread({ id, onClose, onChanged, onTag, onPhoto, onToast, onReportComment }: { id: number; onClose: () => void; onChanged: (postId: number, delta: number) => void; onTag: (t: string) => void; onPhoto: (u: string) => void; onToast: (m: string) => void; onReportComment: (post: Post, c: Reply) => void }) {
  const d = useFetch<Post & { replies: Reply[] }>(`/posts/${id}`)
  const [text, setText] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [replies, setReplies] = useState<Reply[] | null>(null)
  useEffect(() => { if (d.data) setReplies(d.data.replies) }, [d.data])
  const [menu, setMenu] = useState<number | null>(null)
  useEffect(() => {
    const f = (e: Event) => { const m = (e as CustomEvent<string>).detail; setReplies((rs) => rs?.filter((c) => c.author.member_id !== m) ?? null) }
    window.addEventListener(BLOCKED_EVENT, f)
    return () => window.removeEventListener(BLOCKED_EVENT, f)
  }, [])
  // The open post names the browser tab and its share preview; closing it puts the Community page back.
  useEffect(() => {
    const p = d.data
    if (!p) return
    const text = (p.body ?? '').replace(/\s+/g, ' ').trim()
    applySeo({ title: text ? `${p.author.name}: ${text.slice(0, 60)}${text.length > 60 ? '…' : ''}` : `${p.author.name} on ABVP Connect`, description: text.slice(0, 200) || 'A post on ABVP Connect.', path: `/community/post/${p.id}`, noindex: p.audience !== 'members' })
    return () => applySeo({ title: 'Community', description: 'Posts, photos and updates from ABVP members across Bharat – share the work of your unit.', path: '/community' })
  }, [d.data])
  async function reply(e: FormEvent) {
    e.preventDefault(); setBusy(true); setErr(null)
    try { const r = await api.post<Reply>(`/posts/${id}/comments`, { body: text }); setReplies([...(replies ?? []), r.data]); setText(''); onChanged(id, 1) } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  async function remove(c: Reply) {
    await api.del(`/comments/${c.id}`); setReplies((replies ?? []).filter((x) => x.id !== c.id)); onChanged(id, -1)
  }
  return (
    <Drawer onClose={onClose}>
      {!d.data ? <><ErrorBox error={d.error} />{!d.error && <Skeleton h={120} n={2} />}</> : (
        <div style={{ display: 'grid', gap: 14 }}>
          <div className="who"><ProfileLink a={d.data.author}><Avatar name={d.data.author.name} src={d.data.author.photo_url} size={48} /></ProfileLink><div><ProfileLink a={d.data.author}><b>{d.data.author.name}{d.data.author.verified && <Tick size={16} />}</b></ProfileLink><div className="muted" style={{ fontSize: 13.5 }}>{[d.data.author.place, ago(d.data.at), d.data.edited_at ? 'Edited' : null].filter(Boolean).join(' · ')}</div></div></div>
          {d.data.body && <Body text={d.data.body} onTag={(t) => { onClose(); onTag(t) }} />}
          <Photos urls={d.data.photo_urls} thumbs={d.data.thumb_urls} onOpen={onPhoto} />
          <Videos videos={d.data.videos} />
          <PostTags s={d.data} />
          <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}><button className="btn sm" onClick={() => sharePost(d.data!, onToast)}><Icon name="send" size={16} /> Share</button><SaveButton id={d.data.id} saved={d.data.saved} onToast={onToast} /></div>
          <h3 style={{ fontSize: 17, fontWeight: 800, marginTop: 6 }}>Replies</h3>
          {replies?.length === 0 && <p className="muted">No replies yet. Be the first.</p>}
          <AnimatePresence>{replies?.map((c) => (
            <motion.div key={c.id} layout initial={{ opacity: 0, x: -10 }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0 }} className="reply">
              <ProfileLink a={c.author}><Avatar name={c.author.name} src={c.author.photo_url} size={34} /></ProfileLink>
              <div style={{ flex: 1, minWidth: 0 }}><ProfileLink a={c.author}><b style={{ fontSize: 14.5 }}>{c.author.name}</b></ProfileLink> <span className="muted" style={{ fontSize: 12.5 }}>{ago(c.at)}</span><p translate="no" style={{ overflowWrap: 'anywhere' }}>{c.body}</p></div>
              {(c.is_mine || d.data!.is_mine) && <button className="icon-btn sm" aria-label="Remove reply" onClick={() => remove(c)}><Icon name="trash" size={15} /></button>}
              {!c.is_mine && (
                <div style={{ position: 'relative' }}>
                  <button className="icon-btn sm" aria-label="More options" aria-expanded={menu === c.id} onClick={() => setMenu(menu === c.id ? null : c.id)}>⋯</button>
                  <AnimatePresence>{menu === c.id && (
                    <motion.div className="pop" initial={{ opacity: 0, y: -6 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0 }} onMouseLeave={() => setMenu(null)}>
                      <button onClick={() => { setMenu(null); onReportComment(d.data!, c) }}><Icon name="flag" size={16} /> Report comment</button>
                      {c.author.member_id && <button className="bad-text" onClick={async () => {
                        setMenu(null)
                        try { if (await blockMember(c.author.member_id!, c.author.name)) onToast(`${c.author.name} is blocked.`) } catch { onToast('Could not block. Try again.') }
                      }}><Icon name="close" size={16} /> Block {c.author.name}</button>}
                    </motion.div>
                  )}</AnimatePresence>
                </div>
              )}
            </motion.div>
          ))}</AnimatePresence>
          <ErrorBox error={err} />
          <form onSubmit={reply} style={{ display: 'flex', gap: 10 }}>
            <input className="input" placeholder="Write a reply…" maxLength={500} value={text} onChange={(e) => setText(e.target.value)} aria-label="Reply" />
            <button className="btn primary" disabled={busy || !text.trim()}>Reply</button>
          </form>
        </div>
      )}
    </Drawer>
  )
}

function ReportBox({ post, comment, onClose, onDone }: { post: Post; comment?: Reply; onClose: () => void; onDone: () => void }) {
  const [reason, setReason] = useState('')
  const [note, setNote] = useState('')
  const [err, setErr] = useState<unknown>(null)
  async function send() {
    // A comment is reported on its post, with the comment quoted for the admin.
    const about = comment ? `Comment #${comment.id} by ${comment.author.name}: ${comment.body.slice(0, 200)}` : ''
    const full = [about, note].filter(Boolean).join(' – ').slice(0, 300)
    try { await api.post(`/posts/${shown(post).id}/report`, { reason, note: full || null }); onDone() } catch (x) { setErr(x) }
  }
  return (
    <Drawer onClose={onClose}>
      <div style={{ display: 'grid', gap: 12 }}>
        <h2 style={{ fontSize: 22, fontWeight: 800 }}>{comment ? 'Report this comment' : 'Report this post'}</h2>
        <p className="muted">We review every report within 24 hours. Your name is not shown to the author.</p>
        {REASONS.map(([k, l]) => <button key={k} className={`choice ${reason === k ? 'on' : ''}`} onClick={() => setReason(k)}>{l}</button>)}
        <textarea className="input" style={{ minHeight: 70, paddingTop: 10 }} placeholder="Anything else? (optional)" maxLength={300} value={note} onChange={(e) => setNote(e.target.value)} />
        <ErrorBox error={err} />
        <button className="btn primary" disabled={!reason} onClick={send}>Send report</button>
      </div>
    </Drawer>
  )
}

/** One community for everyone who signs in: posts with photos, replies, likes, reposts, hashtags and reports. */
export default function Community() {
  useSeo({ title: 'Community', description: 'Posts, photos and updates from ABVP members across Bharat – share the work of your unit.' })
  const { me } = useAuth()
  const [posts, setPosts] = useState<Post[] | null>(null)
  const [ads, setAds] = useState<AdConfig | null>(null)
  useEffect(() => { if (me) loadAds().then(setAds) }, [me])
  const [next, setNext] = useState<number | null>(null)
  const [tab, setTab] = useState<'for_you' | 'following' | 'prant' | 'vibhag'>('for_you')
  // ?tag=… opens the feed filtered to that #hashtag (links from shared posts and search).
  const [tag, setTag] = useState<string | null>(() => { try { return new URLSearchParams(window.location.search).get('tag')?.toLowerCase() || null } catch { return null } })
  const [err, setErr] = useState<unknown>(null)
  const params = useParams()
  const nav = useNavigate()
  // A shared link (/community/post/123) opens that post.
  const [open, setOpen] = useState<number | null>(params.id ? Number(params.id) : null)
  const [photo, setPhoto] = useState<string | null>(null)
  const [reporting, setReporting] = useState<{ post: Post; comment?: Reply } | null>(null)
  const [reel, setReel] = useState<Post | null>(null)
  const [toast, setToast] = useState('')
  const trending = useFetch<{ tag: string; posts: number }[]>(me ? '/feed/trending' : null)

  const load = useCallback(async (before?: number) => {
    const q = new URLSearchParams({ tab, ...(tag ? { tag } : {}), ...(before ? { before: String(before) } : {}) })
    try {
      const r = await api.get<Post[]>(`/feed?${q}`)
      setPosts((ps) => (before ? [...(ps ?? []), ...r.data] : r.data))
      setNext((r.meta.next_before as number | null) ?? null)
    } catch (x) { setErr(x) }
  }, [tab, tag])

  useEffect(() => { if (me) { setPosts(null); load() } }, [me, load])
  // A block removes that person's posts (and reposts of them) from the list at once.
  useEffect(() => {
    const f = (e: Event) => { const m = (e as CustomEvent<string>).detail; setPosts((ps) => ps?.filter((p) => !byMember(p, m)) ?? null) }
    window.addEventListener(BLOCKED_EVENT, f)
    return () => window.removeEventListener(BLOCKED_EVENT, f)
  }, [])
  async function block(p: Post) {
    const a = shown(p).author
    if (!a.member_id) return
    try { if (await blockMember(a.member_id, a.name)) setToast(`${a.name} is blocked.`) } catch (x) { setErr(x) }
  }
  useEffect(() => { if (!toast) return; const t = setTimeout(() => setToast(''), 2600); return () => clearTimeout(t) }, [toast])

  const patch = (id: number, f: (p: Post) => Post) => setPosts((ps) => ps?.map((x) => (x.id === id ? f(x) : x.repost_of?.id === id ? { ...x, repost_of: f(x.repost_of) } : x)) ?? null)

  async function like(p: Post) {
    const t = shown(p)
    const r = await api.post<{ liked: boolean; likes_count: number }>(`/posts/${t.id}/like`)
    patch(t.id, (x) => ({ ...x, liked: r.data.liked, likes: r.data.likes_count }))
  }
  async function repost(p: Post) {
    const t = shown(p)
    if (t.reposted) return
    try {
      const r = await api.post<Post>('/posts', { repost_of_id: t.id, audience: 'members' })
      setPosts((ps) => [r.data, ...(ps ?? [])]); patch(t.id, (x) => ({ ...x, reposted: true, reposts: x.reposts + 1 })); setToast('Reposted.')
    } catch (x) { setErr(x) }
  }
  async function undoRepost(p: Post) {
    const t = shown(p)
    try {
      const r = await api.del<{ removed_ids: number[]; reposts: number }>(`/posts/${t.id}/repost`)
      setPosts((ps) => ps?.filter((x) => !r.data.removed_ids.includes(x.id)) ?? null)
      patch(t.id, (x) => ({ ...x, reposted: false, reposts: r.data.reposts }))
      setToast('Repost removed.')
    } catch (x) { setErr(x) }
  }
  async function remove(p: Post) {
    if (!confirm('Delete this post?')) return
    await api.del(`/posts/${p.id}`); setPosts((ps) => ps?.filter((x) => x.id !== p.id) ?? null); setToast('Post deleted.')
  }

  // A shared post opened by someone who is not signed in: the post itself, without replies.
  if (!me && params.id) return <PublicPost id={Number(params.id)} />

  return (
    <div className="page wrap" style={{ maxWidth: 1080 }}>
      <div className="banner" style={{ background: 'linear-gradient(135deg, #F06AAE, #B72F72 45%, #14161F)' }}>
        <Orbs />
        <div style={{ position: 'relative', zIndex: 2 }}><span style={{ opacity: .85, fontWeight: 700 }}>Community</span><h1>What’s happening</h1><p style={{ opacity: .9 }}>Work from units across the country – one community for everyone in ABVP Connect.</p></div>
      </div>
      {!me ? (
        <Reveal><div className="card" style={{ display: 'grid', gap: 12 }}><h2 style={{ fontSize: 24, fontWeight: 800 }}>Sign in to join the community</h2><p className="muted">Share photos and updates, reply, like and repost.</p><div style={{ display: 'flex', gap: 10 }}><Link to={`/login?next=${encodeURIComponent(window.location.pathname)}`} className="btn dark">Sign in</Link><Link to={`/signup?next=${encodeURIComponent(window.location.pathname)}`} className="btn primary">Sign up</Link></div></div></Reveal>
      ) : (
        <div className="feed-layout">
          <div style={{ display: 'grid', gap: 14, alignContent: 'start', minWidth: 0 }}>
            {nameOf(me) ? <Composer onPosted={(p) => setPosts([p, ...(posts ?? [])])} /> : <div className="hint">Add your name in <Link to="/me/edit">your profile</Link> to start posting.</div>}
            <ErrorBox error={err} />
            <div className="chips">
              {([['for_you', 'For you'], ['following', 'Following'], ['prant', 'My prant'], ['vibhag', 'My vibhag']] as const).map(([k, l]) => <button key={k} className={`chip-btn ${tab === k && !tag ? 'on' : ''}`} onClick={() => { setTag(null); setTab(k) }}>{l}</button>)}
              {tag && <button className="chip-btn on" onClick={() => setTag(null)}>#{tag} ×</button>}
            </div>
            {!posts ? <Skeleton h={160} /> : posts.length === 0 ? <div className="card"><p className="muted">{tag ? `No posts with #${tag} yet.` : tab === 'following' ? 'Follow people to see their posts here.' : tab === 'prant' ? 'No posts from your prant yet.' : tab === 'vibhag' ? 'No posts from your vibhag yet.' : 'No posts yet. Share the first one!'}</p></div> : (
              <AnimatePresence initial={false}>{posts.map((p, i) => {
                const slot = ads?.enabled && (i + 1) % ads.feed_every === 0 ? (i + 1) / ads.feed_every - 1 : -1
                const ad = slot >= 0 ? adFor(ads, 'feed', slot) : null
                return (
                  <Fragment key={p.id}>
                    <PostCard p={p} i={i} onLike={() => like(p)} onRepost={() => repost(p)} onUndoRepost={() => undoRepost(p)} onOpen={() => setOpen(shown(p).id)} onTag={(t) => setTag(t.toLowerCase())}
                      onPhoto={setPhoto} onDelete={() => remove(p)} onReport={() => setReporting({ post: p })} onShare={() => sharePost(shown(p), setToast)}
                      onBlock={() => block(p)} onReel={setReel} onEdited={(n) => { patch(p.id, (x) => ({ ...x, body: n.body, edited_at: n.edited_at })); setToast('Post updated.') }} />
                    {ad && <AdCard ad={ad} slot={slot} />}
                  </Fragment>
                )
              })}</AnimatePresence>
            )}
            {next && <button className="btn" onClick={() => load(next)}>Show more</button>}
          </div>
          <aside className="trends" style={{ display: 'grid', gap: 14, alignContent: 'start' }}>
            {me.profile?.member_id && (
              <Link to={profilePath(me.profile)} className="card my-profile-card">
                <Avatar name={nameOf(me) || '?'} src={me.profile.photo_url} size={52} />
                <span><b>{nameOf(me)}</b><small className="muted">Your profile · posts & followers</small></span>
                <Icon name="arrow" size={18} />
              </Link>
            )}
            <div className="card" style={{ display: 'grid', gap: 10, alignContent: 'start' }}>
            <h3 style={{ fontSize: 18, fontWeight: 800 }}>Trending</h3>
            {trending.data?.length ? trending.data.map((t) => (
              <button key={t.tag} className="trend" onClick={() => setTag(t.tag)}><b>#{t.tag}</b><span className="muted">{t.posts} post{t.posts === 1 ? '' : 's'}</span></button>
            )) : <p className="muted" style={{ fontSize: 14 }}>Hashtags people use this week show here.</p>}
            </div>
          </aside>
        </div>
      )}
      <AnimatePresence>
        {reel && <Reels key="reels" start={reel} onClose={() => setReel(null)} onComments={setOpen} onToast={setToast}
          onReport={(r) => setReporting({ post: { ...reel, ...r, repost_of: null } as Post })} />}
      </AnimatePresence>
      <AnimatePresence>
        {open && <Thread key="t" id={open} onClose={() => { setOpen(null); if (params.id) nav('/community', { replace: true }) }} onTag={setTag} onPhoto={setPhoto} onToast={setToast} onChanged={(id, d) => patch(id, (x) => ({ ...x, comments: Math.max(0, x.comments + d) }))}
          onReportComment={(post, c) => setReporting({ post, comment: c })} />}
        {reporting && <ReportBox key="r" post={reporting.post} comment={reporting.comment} onClose={() => setReporting(null)} onDone={() => { setReporting(null); setToast('Thanks. We review reports within 24 hours.') }} />}
        {photo && createPortal(<motion.div key="p" className="scrim" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onClick={() => setPhoto(null)}><motion.img src={photo} alt="" className="lightbox" initial={{ scale: .92 }} animate={{ scale: 1 }} /></motion.div>, document.body)}
        {toast && <motion.div key="toast" className="toast" initial={{ opacity: 0, y: 20 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: 20 }}>{toast}</motion.div>}
      </AnimatePresence>
    </div>
  )
}

interface PublicPostData {
  id: number; body: string | null; photo_urls: string[]; thumb_urls?: string[]; videos?: Video[]
  author: { name: string; member_id: string | null; verified: boolean; photo_url: string | null; place: string | null }
  likes: number; comments: number; reposts: number; at: string
  repost_of: { id: number; body: string | null; photo_urls: string[]; thumb_urls?: string[]; videos?: Video[]; author: { name: string } } | null
}

/** A post anyone can open by its link: author, text, photos, video and counts. Replies, likes and follow need sign-in. */
function PublicPost({ id }: { id: number }) {
  const d = useFetch<PublicPostData>(`/public/posts/${id}`)
  const [photo, setPhoto] = useState<string | null>(null)
  const next = encodeURIComponent(`/community/post/${id}`)
  const p = d.data
  const s = p?.repost_of && !p.body ? p.repost_of : p
  const text = (s?.body ?? '').replace(/\s+/g, ' ').trim()
  useSeo({
    title: p ? (text ? `${p.author.name}: ${text.slice(0, 60)}${text.length > 60 ? '…' : ''}` : `${p.author.name} on ABVP Connect`) : 'Post',
    description: text.slice(0, 200) || 'A post on ABVP Connect.',
    path: `/community/post/${id}`,
    noindex: !!d.error,
  })
  return (
    <div className="page wrap" style={{ maxWidth: 680 }}>
      {d.error ? (
        <div className="card" style={{ padding: 30, display: 'grid', gap: 12, textAlign: 'center', justifyItems: 'center' }}>
          <h1 style={{ fontSize: 24, margin: 0 }}>This post is for members</h1>
          <p className="muted" style={{ margin: 0 }}>Sign in to ABVP Connect to see it.</p>
          <div style={{ display: 'flex', gap: 10 }}><Link className="btn dark" to={`/login?next=${next}`}>Sign in</Link><Link className="btn primary" to={`/signup?next=${next}`}>Sign up</Link></div>
        </div>
      ) : !p || !s ? <Skeleton h={320} n={1} /> : (
        <motion.article className="post public-post" initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }}>
          <div className="who">
            {p.author.member_id
              ? <Link to={profilePath(p.author)} className="profile-link"><Avatar name={p.author.name} src={p.author.photo_url} size={46} /></Link>
              : <Avatar name={p.author.name} size={46} />}
            <div style={{ minWidth: 0 }}>
              {p.author.member_id
                ? <Link to={profilePath(p.author)} className="profile-link"><b>{p.author.name}{p.author.verified && <Tick size={16} />}</b></Link>
                : <b>{p.author.name}{p.author.verified && <Tick size={16} />}</b>}
              <div className="muted" style={{ fontSize: 13.5 }}>{[p.author.place, ago(p.at)].filter(Boolean).join(' · ')}</div>
            </div>
          </div>
          {p.repost_of && !p.body && <span className="muted" style={{ fontSize: 13 }}>Reposted from {p.repost_of.author.name}</span>}
          {p.body && <p translate="no" style={{ margin: 0, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{p.body}</p>}
          {p.repost_of && p.body && <div className="card" style={{ padding: 12, boxShadow: 'none', border: '1px solid var(--line)' }}><b style={{ fontSize: 14 }}>{p.repost_of.author.name}</b>{p.repost_of.body && <p style={{ margin: '4px 0 0', whiteSpace: 'pre-wrap' }}>{p.repost_of.body}</p>}</div>}
          {!(p.repost_of && p.body) && s !== p && s.body && <p translate="no" style={{ margin: 0, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{s.body}</p>}
          <Photos urls={s.photo_urls} thumbs={s.thumb_urls} onOpen={setPhoto} />
          <Videos videos={s.videos} />
          <div className="muted" style={{ display: 'flex', gap: 18, fontWeight: 700, fontSize: 14 }}><span>♥ {p.likes}</span><span>💬 {p.comments}</span><span>🔁 {p.reposts}</span></div>
          <div className="cta">
            <span>Sign in to like, reply and follow{p.author.member_id ? ` ${p.author.name.split(' ')[0]}` : ''}.</span>
            <div style={{ display: 'flex', gap: 8 }}><Link className="btn dark sm" to={`/login?next=${next}`}>Sign in</Link><Link className="btn primary sm" to={`/signup?next=${next}`}>Join</Link></div>
          </div>
        </motion.article>
      )}
      <p style={{ textAlign: 'center', marginTop: 16 }}><Link to="/" className="muted">About ABVP Connect →</Link></p>
      {photo && createPortal(<div className="scrim" onClick={() => setPhoto(null)} role="dialog" aria-label="Photo"><img src={photo} alt="" style={{ maxWidth: '94vw', maxHeight: '90vh', borderRadius: 16 }} /></div>, document.body)}
    </div>
  )
}
