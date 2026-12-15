import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import { Avatar, Icon, Tick } from './ui'

export interface TaggedPerson { member_id: string | null; username: string | null; name: string | null }
interface Suggestion { member_id: string; username: string; name: string; verified: boolean; place: string | null; photo_url: string | null }

const personPath = (x: TaggedPerson) => (x.username ? `/@${x.username}` : `/people/${x.member_id}`)

/** "with Ravi Kumar and 2 others" under a post; click to see everyone tagged. */
export function TaggedLine({ postId, people, mine, onChanged }: { postId: number; people: TaggedPerson[]; mine?: string | null; onChanged: (people: TaggedPerson[], myTag: string | null) => void }) {
  const [open, setOpen] = useState(false)
  const { me } = useAuth()
  if (!people.length) return null
  const first = people[0].name ?? ''
  async function removeMe() {
    try {
      await api.del(`/posts/${postId}/tag`)
      onChanged(people.filter((x) => x.member_id !== me?.profile?.member_id), null)
      setOpen(false)
    } catch { /* keep it */ }
  }
  return (
    <div className="tagged-line" onClick={(e) => e.stopPropagation()}>
      <button type="button" className="tagged-btn" onClick={() => setOpen(!open)} aria-expanded={open}>
        <Icon name="user" size={15} /> with <b>{first}</b>{people.length > 1 ? <> and <b>{people.length - 1} {people.length === 2 ? 'other' : 'others'}</b></> : null}
      </button>
      {open && (
        <div className="tagged-list" role="list">
          {people.map((x) => <Link role="listitem" key={x.member_id ?? x.username} to={personPath(x)}>{x.name}{x.username ? <span className="muted"> @{x.username}</span> : null}</Link>)}
          {mine === 'approved' && <button type="button" className="tagged-remove" onClick={removeMe}>Remove me from this post</button>}
        </div>
      )}
    </div>
  )
}

/** On a post I was tagged in: show it on my profile, or remove the tag. */
export function TagRequest({ postId, author, onDone }: { postId: number; author: string; onDone: (approved: boolean) => void }) {
  const [busy, setBusy] = useState(false)
  async function act(approve: boolean) {
    setBusy(true)
    try {
      if (approve) await api.post(`/posts/${postId}/tag`)
      else await api.del(`/posts/${postId}/tag`)
      onDone(approve)
    } catch { setBusy(false) }
  }
  return (
    <div className="tag-request" onClick={(e) => e.stopPropagation()}>
      <span><b>{author}</b> tagged you. Show this post on your profile?</span>
      <span className="tag-request-btns">
        <button type="button" className="btn sm" disabled={busy} onClick={() => act(false)}>Remove tag</button>
        <button type="button" className="btn primary sm" disabled={busy} onClick={() => act(true)}>Approve</button>
      </span>
    </div>
  )
}

/** Search members and pick who to tag (up to 20). */
export function TagPicker({ value, onChange, onClose }: { value: Suggestion[]; onChange: (v: Suggestion[]) => void; onClose: () => void }) {
  const [q, setQ] = useState('')
  const [rows, setRows] = useState<Suggestion[]>([])
  const seq = useRef(0)
  useEffect(() => {
    const term = q.trim().replace(/^@/, '')
    if (!term) { setRows([]); return }
    const n = ++seq.current
    const t = setTimeout(() => {
      api.get<Suggestion[]>(`/people/suggest?q=${encodeURIComponent(term)}`).then((r) => { if (n === seq.current) setRows(r.data) }).catch(() => { /* ignore */ })
    }, 250)
    return () => clearTimeout(t)
  }, [q])
  const has = (x: Suggestion) => value.some((y) => y.username === x.username)
  return (
    <div className="tag-picker">
      <div className="tag-picker-top">
        <input className="input" autoFocus placeholder="Tag people: search by name or username" value={q} onChange={(e) => setQ(e.target.value)} aria-label="Search people to tag" />
        <button type="button" className="btn sm" onClick={onClose}>Done</button>
      </div>
      {value.length > 0 && (
        <div className="tag-chips">
          {value.map((x) => <span key={x.username} className="tag-chip">@{x.username}<button type="button" aria-label={`Remove ${x.name}`} onClick={() => onChange(value.filter((y) => y.username !== x.username))}>×</button></span>)}
        </div>
      )}
      {rows.length > 0 && (
        <div className="tag-results" role="listbox">
          {rows.map((x) => (
            <button type="button" role="option" aria-selected={has(x)} key={x.username} className={has(x) ? 'on' : ''}
              onClick={() => onChange(has(x) ? value.filter((y) => y.username !== x.username) : value.length < 20 ? [...value, x] : value)}>
              <Avatar name={x.name} src={x.photo_url} size={34} />
              <span className="tag-name"><b>{x.name}{x.verified && <Tick size={14} />}</b><span className="muted">@{x.username}{x.place ? ` · ${x.place}` : ''}</span></span>
              <Icon name={has(x) ? 'check' : 'user'} size={18} />
            </button>
          ))}
        </div>
      )}
    </div>
  )
}
export type { Suggestion as TagSuggestion }
