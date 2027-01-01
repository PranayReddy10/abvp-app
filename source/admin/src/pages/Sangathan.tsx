import { useState } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import { useFetch } from '../useFetch'
import { Avatar, ErrorBox, Skeleton } from '../components/ui'

interface Person { id: number; name: string; username?: string; member_id?: string; photo_url?: string; post?: string; post_hi?: string; role?: 'head' | 'member' }
interface Node {
  term: string
  unit: { id: number; name: string; type: string }
  trail: { id: number; name: string; type: string }[]
  people: Person[]
  teams: { id: number; name: string; name_hi?: string; people: Person[] }[]
  children: { id: number; name: string; type: string; people: number; has_children: boolean }[]
  posts: { id: number; name: string; name_hi?: string }[]
  all_teams: { id: number; name: string; name_hi?: string }[]
}
interface Lists { term: string; posts: { id?: number; level: string; name: string; name_hi?: string | null; rank: number; delete?: boolean }[]; teams: { id?: number; name: string; name_hi?: string | null; rank: number; delete?: boolean }[] }

const LEVEL: Record<string, string> = { national: 'Kendriya', state: 'Prant', vibhag: 'Vibhag', district: 'Jila', unit: 'Unit' }

function Card({ p, sub, onRemove }: { p: Person; sub: string; onRemove: () => void }) {
  return (
    <div className="samiti-card" style={{ display: 'flex', gap: 12, alignItems: 'center', padding: 12, border: '1px solid var(--line)', borderRadius: 14 }}>
      <Avatar name={p.name} src={p.photo_url} size={44} />
      <div style={{ flex: 1, minWidth: 0 }}>
        <b style={{ display: 'block' }}>{p.name}</b>
        <span className="muted" style={{ fontSize: 13 }}>{sub}{p.username ? ` · @${p.username}` : p.member_id ? ` · ${p.member_id}` : ''}</span>
      </div>
      <button className="btn small ghost" onClick={onRemove} aria-label={`Remove ${p.name}`}>Remove</button>
    </div>
  )
}

/** Sangathan: office bearers (dayitva) at every level. Every approved member sees the tree; no phone numbers. */
export default function Sangathan() {
  const { can } = useAuth()
  const [unitId, setUnitId] = useState<number | null>(null)
  const [tab, setTab] = useState<'tree' | 'requests' | 'lists'>('tree')
  const { data: n, error, loading, reload } = useFetch<Node>(`/admin/sangathan${unitId ? `/${unitId}` : ''}`)
  const [form, setForm] = useState<{ member: string; what: string; role: 'head' | 'member' }>({ member: '', what: '', role: 'member' })
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)

  async function add() {
    if (!n || !form.member.trim() || !form.what) return
    setBusy(true); setErr(null)
    try {
      const [kind, id] = form.what.split(':')
      await api.post('/admin/sangathan/members', { member: form.member.trim(), org_unit_id: n.unit.id, ...(kind === 'post' ? { post_id: +id } : { team_id: +id, team_role: form.role }) })
      setForm({ ...form, member: '' })
      reload()
    } catch (e) { setErr(e) } finally { setBusy(false) }
  }
  async function remove(id: number, name: string) {
    if (!confirm(`Remove ${name} from this dayitva?`)) return
    try { await api.del(`/admin/sangathan/members/${id}`); reload() } catch (e) { setErr(e) }
  }

  return (
    <main className="content">
      <div className="page-head">
        <div><h1>Sangathan</h1><p className="muted">Dayitva at every level{n ? ` · term ${n.term}` : ''}. Every approved member can see this tree; it never shows phone numbers.</p></div>
        <div className="chips" role="tablist">
          <button className={`chip ${tab === 'tree' ? 'on' : ''}`} onClick={() => setTab('tree')}>Team tree</button>
          <button className={`chip ${tab === 'requests' ? 'on' : ''}`} onClick={() => setTab('requests')}>Requests</button>
          {can('vibhags.manage') && <button className={`chip ${tab === 'lists' ? 'on' : ''}`} onClick={() => setTab('lists')}>Posts, teams &amp; term</button>}
        </div>
      </div>
      {tab === 'lists' ? <ListsEditor /> : tab === 'requests' ? <Requests onChanged={reload} /> : (
        <>
          <ErrorBox error={error ?? err} />
          {loading && !n && <Skeleton />}
          {n && (
            <>
              <div className="crumbs" style={{ marginBottom: 12 }}>
                {n.trail.map((t, i) => i < n.trail.length - 1
                  ? <span key={t.id}><button onClick={() => setUnitId(t.id)}>{t.name}</button> › </span>
                  : <b key={t.id}>{t.name} <span className="pill">{LEVEL[t.type] ?? t.type}</span></b>)}
              </div>

              <section className="card">
                <h3>Add a dayitva in {n.unit.name}</h3>
                <div className="toolbar" style={{ flexWrap: 'wrap', gap: 8 }}>
                  <input className="input" placeholder="Member number or @username" value={form.member} onChange={(e) => setForm({ ...form, member: e.target.value })} style={{ maxWidth: 260 }} />
                  <select className="input" style={{ maxWidth: 320 }} value={form.what} onChange={(e) => setForm({ ...form, what: e.target.value })}>
                    <option value="">Choose dayitva…</option>
                    <optgroup label={`${LEVEL[n.unit.type] ?? ''} posts`}>{n.posts.map((p) => <option key={p.id} value={`post:${p.id}`}>{p.name}{p.name_hi ? ` · ${p.name_hi}` : ''}</option>)}</optgroup>
                    <optgroup label="Teams">{n.all_teams.map((t) => <option key={t.id} value={`team:${t.id}`}>{t.name} team</option>)}</optgroup>
                  </select>
                  {form.what.startsWith('team:') && (
                    <select className="input" style={{ maxWidth: 180 }} value={form.role} onChange={(e) => setForm({ ...form, role: e.target.value as 'head' | 'member' })}>
                      <option value="head">Team head</option><option value="member">Team member</option>
                    </select>
                  )}
                  <button className="btn primary" disabled={busy || !form.member.trim() || !form.what} onClick={add}>{busy ? 'Adding…' : 'Add'}</button>
                </div>
              </section>

              <div className="grid2" style={{ gridTemplateColumns: 'minmax(0,1.2fr) minmax(0,1fr)', alignItems: 'start' }}>
                <section className="card">
                  <h3>{LEVEL[n.unit.type] ?? ''} team · {n.unit.name}</h3>
                  {n.people.length === 0 ? <p className="muted">No dayitva added here yet.</p> : (
                    <div style={{ display: 'grid', gap: 8 }}>{n.people.map((p) => <Card key={p.id} p={p} sub={p.post ?? ''} onRemove={() => remove(p.id, p.name)} />)}</div>
                  )}
                  {n.teams.map((t) => (
                    <div key={t.id} style={{ display: 'grid', gap: 8, marginTop: 10 }}>
                      <h4 style={{ margin: 0 }}>{t.name} team</h4>
                      {t.people.map((p) => <Card key={p.id} p={p} sub={p.role === 'head' ? 'Team head' : 'Team member'} onRemove={() => remove(p.id, p.name)} />)}
                    </div>
                  ))}
                </section>
                <section className="card">
                  <h3>Below {n.unit.name}</h3>
                  {n.children.length === 0 ? <p className="muted">Nothing below this level.</p> : (
                    <div className="table-wrap"><table>
                      <thead><tr><th>Area</th><th>Level</th><th>Dayitva</th><th /></tr></thead>
                      <tbody>{n.children.map((c) => (
                        <tr key={c.id}><td><b>{c.name}</b></td><td>{LEVEL[c.type] ?? c.type}</td><td>{c.people || '–'}</td>
                          <td><button className="btn small" onClick={() => setUnitId(c.id)}>Open</button></td></tr>
                      ))}</tbody>
                    </table></div>
                  )}
                </section>
              </div>
            </>
          )}
        </>
      )}
    </main>
  )
}

/** National admins: the posts for each level, the teams, and the current term. */
function ListsEditor() {
  const { data, error, reload } = useFetch<Lists>('/admin/sangathan/settings')
  const [draft, setDraft] = useState<Lists | null>(null)
  const [msg, setMsg] = useState<string | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const d = draft ?? data
  if (!d) return <><ErrorBox error={error} /><Skeleton /></>
  const set = (x: Lists) => { setDraft(x); setMsg(null) }

  async function save() {
    if (!d) return
    setErr(null)
    try { await api.put('/admin/sangathan/settings', d); setDraft(null); setMsg('Saved.'); reload() } catch (e) { setErr(e) }
  }

  return (
    <div style={{ display: 'grid', gap: 16 }}>
      <ErrorBox error={err} />
      <section className="card">
        <h3>Current term</h3>
        <p className="muted">Dayitvas are kept per term. Changing the term starts an empty team; the old term stays saved.</p>
        <input className="input" value={d.term} onChange={(e) => set({ ...d, term: e.target.value })} placeholder="2026-27" style={{ maxWidth: 160 }} />
      </section>
      <section className="card">
        <h3>Posts for each level</h3>
        {Object.keys(LEVEL).map((lv) => (
          <div key={lv} style={{ display: 'grid', gap: 6, marginBottom: 12 }}>
            <h4 style={{ margin: 0 }}>{LEVEL[lv]}</h4>
            {d.posts.map((p, i) => p.level !== lv || p.delete ? null : (
              <div key={i} className="toolbar" style={{ gap: 6 }}>
                <input className="input" type="number" value={p.rank} style={{ width: 70 }} title="Order" onChange={(e) => set({ ...d, posts: d.posts.map((x, j) => j === i ? { ...x, rank: +e.target.value } : x) })} />
                <input className="input" value={p.name} onChange={(e) => set({ ...d, posts: d.posts.map((x, j) => j === i ? { ...x, name: e.target.value } : x) })} />
                <input className="input" value={p.name_hi ?? ''} placeholder="हिंदी नाम" onChange={(e) => set({ ...d, posts: d.posts.map((x, j) => j === i ? { ...x, name_hi: e.target.value } : x) })} />
                <button className="btn small ghost" onClick={() => set({ ...d, posts: d.posts.map((x, j) => j === i ? { ...x, delete: true } : x) })}>Delete</button>
              </div>
            ))}
            <button className="btn small" style={{ justifySelf: 'start' }} onClick={() => set({ ...d, posts: [...d.posts, { level: lv, name: '', name_hi: '', rank: 100 }] })}>+ Add post</button>
          </div>
        ))}
      </section>
      <section className="card">
        <h3>Teams</h3>
        {d.teams.map((t, i) => t.delete ? null : (
          <div key={i} className="toolbar" style={{ gap: 6 }}>
            <input className="input" type="number" value={t.rank} style={{ width: 70 }} title="Order" onChange={(e) => set({ ...d, teams: d.teams.map((x, j) => j === i ? { ...x, rank: +e.target.value } : x) })} />
            <input className="input" value={t.name} onChange={(e) => set({ ...d, teams: d.teams.map((x, j) => j === i ? { ...x, name: e.target.value } : x) })} />
            <input className="input" value={t.name_hi ?? ''} placeholder="हिंदी नाम" onChange={(e) => set({ ...d, teams: d.teams.map((x, j) => j === i ? { ...x, name_hi: e.target.value } : x) })} />
            <button className="btn small ghost" onClick={() => set({ ...d, teams: d.teams.map((x, j) => j === i ? { ...x, delete: true } : x) })}>Delete</button>
          </div>
        ))}
        <button className="btn small" style={{ justifySelf: 'start' }} onClick={() => set({ ...d, teams: [...d.teams, { name: '', name_hi: '', rank: 100 }] })}>+ Add team</button>
      </section>
      <div className="toolbar"><button className="btn primary" disabled={!draft} onClick={save}>Save</button>{msg && <span className="muted">{msg}</span>}</div>
    </div>
  )
}

interface Req {
  id: number; kind: 'add' | 'remove' | 'correction'; status: 'pending' | 'approved' | 'rejected'
  summary?: string; area?: string; note?: string; admin_note?: string; created_at?: string; reviewed_at?: string; for_self?: boolean
  person?: { name: string; member_id: string; username?: string }
  requested_by?: { name: string; member_id: string; username?: string }
  person_card?: PersonCard | null
  asker_card?: PersonCard | null
  asker_history?: { total: number; approved: number; rejected: number; pending: number; recent: { id: number; kind: string; summary: string | null; status: string; created_at: string | null }[] }
  current_holders?: PersonCard[]
  waited_days?: number | null
  reviewed_by?: string | null
}
interface PersonCard { user_id: number; name: string; member_id: string | null; username: string | null; photo_url: string | null; area: string | null; institution: string | null; status: string | null; member_since: string | null; dayitva: { title: string; area?: string }[] }
interface ReqStats { pending: number; approved: number; rejected: number; by_kind: { add: number; remove: number; correction: number }; oldest_waiting_days: number | null; avg_decision_days: number | null; askers: number }
const KIND: Record<string, string> = { add: 'Add dayitva', remove: 'Remove dayitva', correction: 'Correction' }

const STATUS_TONE: Record<string, string> = { pending: 'warn', approved: 'ok', rejected: 'bad' }
const STATUS_WORD: Record<string, string> = { pending: 'Waiting', approved: 'Approved', rejected: 'Rejected' }
const day = (iso: string | null | undefined) => iso ? new Date(iso).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' }) : ''

/** One person as the reviewer sees them: photo, area, member since and any dayitva they hold now. Links to their full profile. */
function PersonBox({ label, p }: { label: string; p: PersonCard }) {
  return (
    <Link to={`/people/${p.user_id}`} className="req-person">
      <span className="req-label">{label}</span>
      <div className="req-person-row">
        <Avatar name={p.name} src={p.photo_url} size={44} />
        <div style={{ minWidth: 0 }}>
          <b>{p.name}</b>
          <span className="muted">{p.username ? `@${p.username}` : p.member_id}</span>
        </div>
      </div>
      <dl className="req-facts">
        {p.area && <><dt>Area</dt><dd>{p.area}</dd></>}
        {p.institution && <><dt>College</dt><dd>{p.institution}</dd></>}
        <dt>Member</dt><dd>{p.status === 'approved' ? (p.member_since ? `since ${day(p.member_since)}` : 'approved') : (p.status ?? 'not applied')}</dd>
        <dt>Dayitva now</dt><dd>{p.dayitva.length ? p.dayitva.map((d) => `${d.title}${d.area ? `, ${d.area}` : ''}`).join('; ') : 'none'}</dd>
      </dl>
      <span className="req-open">Open profile</span>
    </Link>
  )
}

/** Requests from members: approve adds or removes the dayitva straight away; a correction is marked done after you fix it. */
function Requests({ onChanged }: { onChanged: () => void }) {
  const [status, setStatus] = useState<'pending' | 'approved' | 'rejected'>('pending')
  const { data, meta, error, loading, reload } = useFetch<Req[]>(`/admin/sangathan/requests?status=${status}`)
  const stats = (meta as { stats?: ReqStats }).stats
  const [notes, setNotes] = useState<Record<number, string>>({})
  const [busy, setBusy] = useState<number | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [open, setOpen] = useState<Record<number, boolean>>({})

  async function review(r: Req, decision: 'approve' | 'reject') {
    setBusy(r.id); setErr(null)
    try {
      await api.post(`/admin/sangathan/requests/${r.id}/review`, { decision, admin_note: notes[r.id] || null })
      reload(); onChanged()
    } catch (e) { setErr(e) } finally { setBusy(null) }
  }

  return (
    <div style={{ display: 'grid', gap: 12 }}>
      {stats && (
        <div className="req-stats">
          <div><b>{stats.pending}</b><span>waiting</span></div>
          <div><b>{stats.approved}</b><span>approved</span></div>
          <div><b>{stats.rejected}</b><span>rejected</span></div>
          <div><b>{stats.by_kind.add}/{stats.by_kind.remove}/{stats.by_kind.correction}</b><span>add / remove / correction</span></div>
          <div><b>{stats.oldest_waiting_days ?? '–'}</b><span>days, oldest waiting</span></div>
          <div><b>{stats.avg_decision_days ?? '–'}</b><span>days to decide, on average</span></div>
          <div><b>{stats.askers}</b><span>people have asked</span></div>
        </div>
      )}
      <div className="chips">
        {(['pending', 'approved', 'rejected'] as const).map((s) => (
          <button key={s} className={`chip ${status === s ? 'on' : ''}`} onClick={() => setStatus(s)}>{STATUS_WORD[s]}{stats ? ` (${stats[s]})` : ''}</button>
        ))}
      </div>
      <ErrorBox error={error ?? err} />
      {loading && !data && <Skeleton />}
      {data && data.length === 0 && <section className="card"><p className="muted">{status === 'pending' ? 'No requests waiting.' : 'Nothing here yet.'}</p></section>}
      {data?.map((r) => {
        const h = r.asker_history
        const asker = r.for_self ? r.person_card : r.asker_card
        return (
          <section key={r.id} className="card req-card">
            <div className="card-head">
              <div>
                <span className="pill">{KIND[r.kind]}</span>{' '}
                <b>{r.summary ?? (r.kind === 'correction' ? 'Correction' : '')}</b>
                <div className="muted" style={{ fontSize: 13.5, marginTop: 4 }}>
                  {r.area && <span>{r.area}. </span>}
                  Asked {day(r.created_at)}
                  {status === 'pending' && r.waited_days != null ? `, waiting ${r.waited_days === 0 ? 'since today' : `${r.waited_days} day${r.waited_days === 1 ? '' : 's'}`}` : ''}
                  {status !== 'pending' && r.reviewed_at ? `. ${STATUS_WORD[status]} ${day(r.reviewed_at)}${r.reviewed_by ? ` by ${r.reviewed_by}` : ''}${r.waited_days != null ? `, after ${r.waited_days} day${r.waited_days === 1 ? '' : 's'}` : ''}` : ''}
                </div>
              </div>
              {r.for_self && <span className="pill info">Asked for themselves</span>}
            </div>

            <div className="req-people">
              {r.person_card ? <PersonBox label={r.kind === 'correction' ? 'About' : 'Dayitva for'} p={r.person_card} /> : r.person && <div className="req-person"><span className="req-label">Dayitva for</span><b>{r.person.name}</b></div>}
              {!r.for_self && r.asker_card && <PersonBox label="Asked by" p={r.asker_card} />}
            </div>

            {!!r.current_holders?.length && (
              <div className="req-warn">
                This post already has {r.current_holders.length === 1 ? 'someone' : `${r.current_holders.length} people`} this term:{' '}
                {r.current_holders.map((c, i) => <span key={c.user_id}>{i ? ', ' : ''}<Link to={`/people/${c.user_id}`}>{c.name}</Link></span>)}.
                Approving adds {r.person_card?.name ?? 'this person'} beside them.
              </div>
            )}

            {r.note && <blockquote className="req-note">{r.note}</blockquote>}

            {h && asker && (
              <div className="req-history">
                <button className="btn small ghost" onClick={() => setOpen({ ...open, [r.id]: !open[r.id] })} aria-expanded={!!open[r.id]}>
                  {h.total === 0 ? `First request from ${asker.name}` : `${asker.name} has ${h.total} other request${h.total === 1 ? '' : 's'}: ${h.approved} approved, ${h.rejected} rejected, ${h.pending} waiting`}
                </button>
                {open[r.id] && h.recent.length > 0 && (
                  <table className="table req-table">
                    <thead><tr><th>Asked</th><th>What</th><th>Result</th></tr></thead>
                    <tbody>
                      {h.recent.map((x) => (
                        <tr key={x.id}><td>{day(x.created_at)}</td><td>{KIND[x.kind]}{x.summary ? `: ${x.summary}` : ''}</td><td><span className={`pill ${STATUS_TONE[x.status] ?? 'mute'}`}>{STATUS_WORD[x.status] ?? x.status}</span></td></tr>
                      ))}
                    </tbody>
                  </table>
                )}
              </div>
            )}

            {r.kind === 'correction' && status === 'pending' && <p className="muted" style={{ margin: 0, fontSize: 13 }}>Fix it in the Team tree (or in the member’s profile), then press Done.</p>}
            {status === 'pending' ? (
              <div className="toolbar">
                <input className="input" style={{ maxWidth: 380 }} placeholder="Reply to the member (optional)" value={notes[r.id] ?? ''} onChange={(e) => setNotes({ ...notes, [r.id]: e.target.value })} />
                <button className="btn primary" disabled={busy === r.id} onClick={() => review(r, 'approve')}>{r.kind === 'add' ? 'Approve & add' : r.kind === 'remove' ? 'Approve & remove' : 'Done'}</button>
                <button className="btn" disabled={busy === r.id} onClick={() => review(r, 'reject')}>Reject</button>
              </div>
            ) : r.admin_note ? <p className="muted" style={{ margin: 0 }}>Reply: {r.admin_note}</p> : null}
          </section>
        )
      })}
    </div>
  )
}
