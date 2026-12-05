import { useEffect, useState, type FormEvent } from 'react'
import { api, ApiError, qs } from '../api'
import { downloadCsv, Split } from '../components/charts'
import { VerifiedBadge } from '../components/icons'
import { Empty, ErrorBox } from '../components/ui'
import { fmtTime } from '../format'
import { useFetch } from '../useFetch'

interface Duty {
  id: number; title: string; location: string | null; starts_at: string; ends_at: string; status: string; status_note: string | null
  team: { id: number; name: string } | null; assignee: { name: string | null; member_id: string | null; verified?: boolean }; assignee_phone?: string | null; report_to: { name: string } | null
}
interface Help {
  id: number; category: string; category_label: string; message: string; location: string | null; status: string; raised_by: string
  raiser_mobile: string | null; raiser_email?: string | null; guest?: boolean; at: string; waiting_minutes: number | null; replies: { by: string; from_team: boolean; body: string; at: string }[]
}
interface Clash { name: string; duty: string; event: string; starts_at: string; ends_at: string }

export const DUTY_STATUS: Record<string, { label: string; tone: string; color: string }> = {
  assigned: { label: 'Not accepted yet', tone: 'warn', color: 'var(--series-mute)' },
  accepted: { label: 'Accepted', tone: 'info', color: 'var(--series-3)' },
  in_progress: { label: 'On duty', tone: 'info', color: 'var(--series-1)' },
  done: { label: 'Done', tone: 'ok', color: 'var(--ok)' },
  blocked: { label: 'Problem', tone: 'bad', color: 'var(--bad)' },
  declined: { label: "Can't do", tone: 'bad', color: 'var(--warn)' },
  cancelled: { label: 'Cancelled', tone: 'mute', color: 'var(--line)' },
}

function local(iso: string) {
  const d = new Date(iso); const p = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`
}

export function DutySummary({ counts }: { counts: Record<string, number> }) {
  const order = ['done', 'in_progress', 'accepted', 'assigned', 'declined', 'blocked']
  return <Split parts={order.map((k) => ({ label: DUTY_STATUS[k].label, value: Number(counts[k] ?? 0), color: DUTY_STATUS[k].color }))} />
}

interface Person { id: number; user_id: number | null; name: string; member_id: string | null; mobile: string | null; role: string; role_label: string; signed_in: boolean }
interface TeamNode {
  id: number; name: string; kind: string; color: string | null; description: string | null
  heads: Person[]; members: Person[]; lead: { name: string | null; member_id: string | null } | null
  duties: number; done: number; problems: number; departments: TeamNode[]
}

/** Tasks follow the conference team: ghat → department, with its Pramukh, and the tasks given to each. */
export function DutiesTab({ id, title, startsAt }: { id: number; title: string; startsAt: string }) {
  const { data: tree, reload: reloadTeams } = useFetch<TeamNode[]>(`/admin/events/${id}/teams`)
  const [status, setStatus] = useState('')
  const { data: duties, meta, reload } = useFetch<Duty[]>(`/admin/events/${id}/duties${qs({ status })}`)
  const [d, setD] = useState({ title: '', team_id: '', location: '', instructions: '', starts_at: local(startsAt), hours: '4', member_ids: '' })
  const [picked, setPicked] = useState<number[]>([])
  const [clashes, setClashes] = useState<Clash[] | null>(null)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  const [reassign, setReassign] = useState<{ id: number; member: string } | null>(null)

  const all = (tree ?? []).flatMap((g) => [g, ...g.departments])
  const chosen = all.find((t) => String(t.id) === d.team_id) ?? null
  const ghatOf = (teamId: number) => (tree ?? []).find((g) => g.id === teamId || g.departments.some((x) => x.id === teamId))
  const byTeam = new Map<number | null, Duty[]>()
  duties?.forEach((x) => { const k = x.team?.id ?? null; byTeam.set(k, [...(byTeam.get(k) ?? []), x]) })
  const known = new Set(all.map((t) => t.id))
  const loose = (duties ?? []).filter((x) => !x.team || !known.has(x.team.id))

  function giveTask(teamId: number) {
    setD({ ...d, team_id: String(teamId) }); setPicked([]); setMsg(''); setErr(null)
    document.getElementById('task-form')?.scrollIntoView({ behavior: 'smooth', block: 'start' })
  }

  async function assign(e: FormEvent | null, force = false) {
    e?.preventDefault(); setErr(null); setMsg('')
    const start = new Date(d.starts_at)
    const ids = d.member_ids.split(/[\s,]+/).map((s) => s.trim().toUpperCase()).filter(Boolean)
    const body = {
      title: d.title, location: d.location || null, instructions: d.instructions || null,
      team_id: d.team_id ? Number(d.team_id) : null,
      starts_at: start.toISOString(), ends_at: new Date(start.getTime() + Number(d.hours) * 3600000).toISOString(),
      ...(ids.length ? { member_ids: ids } : {}), ...(picked.length ? { team_member_ids: picked } : {}), force,
    }
    try {
      const r = await api.post<{ created: number }>(`/admin/events/${id}/duties`, body)
      setMsg(`Task given to ${r.data.created} ${r.data.created === 1 ? 'person' : 'people'}. They have been asked to accept.`)
      setClashes(null); setPicked([]); setD({ ...d, member_ids: '', title: '', instructions: '' }); reload(); reloadTeams()
    } catch (x) {
      if (x instanceof ApiError && x.code === 'DUTY_CLASH') setClashes((x.body?.clashes ?? []) as Clash[])
      else setErr(x)
    }
  }

  async function doReassign() {
    if (!reassign) return
    try { await api.patch(`/admin/events/${id}/duties/${reassign.id}`, { member_id: reassign.member.trim().toUpperCase() }); setReassign(null); reload() } catch (x) { setErr(x) }
  }

  const counts = (meta.counts ?? {}) as Record<string, number>
  const rows = (list: Duty[]) => list.length === 0 ? null : (
    <div className="table-wrap">
      <table className="task-table">
        <tbody>
          {list.map((x) => (
            <tr key={x.id}>
              <td><b>{x.title}</b>{x.location && <div className="muted" style={{ fontSize: 12 }}>📍 {x.location}</div>}</td>
              <td><span className="name-badge">{x.assignee.name}{x.assignee.verified && <VerifiedBadge />}</span>{x.assignee_phone && <div className="muted" style={{ fontSize: 12 }}><a href={`tel:${x.assignee_phone}`}>{x.assignee_phone}</a></div>}</td>
              <td style={{ whiteSpace: 'nowrap' }}>{fmtTime(x.starts_at)}</td>
              <td><span className={`pill ${DUTY_STATUS[x.status]?.tone}`}>{DUTY_STATUS[x.status]?.label}</span>{x.status_note && <div className="muted" style={{ fontSize: 12, maxWidth: 220 }}>“{x.status_note}”</div>}</td>
              <td style={{ whiteSpace: 'nowrap', textAlign: 'right' }}>
                {reassign?.id === x.id ? (
                  <span className="toolbar"><input className="input mono" style={{ width: 130 }} placeholder="Member ID" value={reassign.member} onChange={(e) => setReassign({ id: x.id, member: e.target.value })} /><button className="btn small primary" onClick={doReassign}>Move</button></span>
                ) : x.status !== 'cancelled' && x.status !== 'done' && (
                  <><button className="btn small" onClick={() => setReassign({ id: x.id, member: '' })}>Reassign</button>{' '}
                    <button className="btn small danger" onClick={async () => { await api.del(`/admin/events/${id}/duties/${x.id}`); reload(); reloadTeams() }}>Cancel</button></>
                )}
              </td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
  const heads = (people: Person[]) => people.length === 0 ? <span className="muted">No Pramukh yet</span> : people.map((h) => (
    <span key={h.id} className="task-head">{h.role_label}: <b>{h.name}</b>{h.mobile && <> · <a href={`tel:${h.mobile}`}>{h.mobile}</a></>}</span>
  ))
  const progress = (t: TeamNode) => t.duties ? <span className="muted" style={{ fontSize: 12.5 }}>{t.done}/{t.duties} done{t.problems ? <> · <span className="pill bad">{t.problems} {t.problems === 1 ? 'problem' : 'problems'}</span></> : null}</span> : null

  return (
    <>
      <div className="grid2 tasks-layout">
        <div style={{ display: 'grid', gap: 14, alignContent: 'start' }}>
          <section className="card">
            <div className="page-head"><h3>Tasks</h3>
              <button className="btn small" disabled={!duties?.length} onClick={() => duties && downloadCsv(`${title.toLowerCase().replace(/\s+/g, '-')}-tasks.csv`, duties.map((x) => {
                const g = x.team ? ghatOf(x.team.id) : undefined
                return { task: x.title, ghat: g?.name ?? '', department: x.team && g && g.id !== x.team.id ? x.team.name : '', person: x.assignee.name, member_id: x.assignee.member_id, phone: x.assignee_phone, location: x.location, starts: x.starts_at, ends: x.ends_at, status: DUTY_STATUS[x.status]?.label, note: x.status_note }
              }))}>Download CSV</button>
            </div>
            <p className="muted" style={{ margin: '0 0 8px', fontSize: 13 }}>Extra shifts given to people in the conference team (for example: Gate 3 desk, 8–12 am). They accept in the app and mark it done. The team itself is set up under <b>Conference team</b>.</p>
            <DutySummary counts={counts} />
            <div className="chips">
              {[['', 'All'], ['assigned', 'Not accepted'], ['problems', 'Problems'], ['in_progress', 'On duty'], ['done', 'Done']].map(([k, l]) => (
                <button key={k} className={`chip ${status === k ? 'on' : ''}`} onClick={() => setStatus(k)}>{l}</button>
              ))}
            </div>
          </section>

          {tree?.length === 0 && <section className="card"><Empty>No conference team yet. Set up ghats and departments under <b>Conference team</b>, then give them tasks here.</Empty></section>}
          {tree?.map((g) => (
            <section key={g.id} className="card task-ghat" style={{ ['--ghat' as string]: g.color ?? 'var(--saffron)' }}>
              <div className="page-head">
                <div>
                  <h3 style={{ margin: 0 }}>{g.kind === 'ghat' ? '🏛️ ' : ''}{g.name}</h3>
                  <div className="task-heads">{g.kind === 'ghat' ? heads(g.heads) : g.lead?.name ? <span className="task-head">Lead: <b>{g.lead.name}</b></span> : null}</div>
                </div>
                {progress(g)}
              </div>
              {g.departments.length === 0 && (
                <div className="task-dept">
                  {rows(byTeam.get(g.id) ?? [])}
                  <button className="btn small" onClick={() => giveTask(g.id)}>+ Give a task</button>
                </div>
              )}
              {(byTeam.get(g.id)?.length ?? 0) > 0 && g.departments.length > 0 && <div className="task-dept"><div className="task-dept-head"><b>Ghat heads</b></div>{rows(byTeam.get(g.id)!)}</div>}
              {g.departments.map((dep) => (
                <div key={dep.id} className="task-dept">
                  <div className="task-dept-head">
                    <div><b>{dep.name}</b> <span className="muted" style={{ fontSize: 12.5 }}>· {dep.members.length} {dep.members.length === 1 ? 'person' : 'people'}</span>
                      <div className="task-heads">{heads(dep.heads)}</div></div>
                    <div className="toolbar">{progress(dep)}<button className="btn small" onClick={() => giveTask(dep.id)}>+ Give a task</button></div>
                  </div>
                  {rows(byTeam.get(dep.id) ?? [])}
                </div>
              ))}
            </section>
          ))}
          {loose.length > 0 && (
            <section className="card"><h3>Not in a team</h3>{rows(loose)}</section>
          )}
        </div>

        <form id="task-form" className="card task-form" onSubmit={(e) => assign(e)}>
          <h3>Give a task</h3>
          <p className="muted">Choose the department, tick the people and say what, when and where. Each person is asked to accept, and reports to the Pramukh.</p>
          {msg && <div className="notice">{msg}</div>}
          <ErrorBox error={err} />
          {clashes && (
            <div className="error" style={{ display: 'grid', gap: 6 }}>
              <span>Some people already have a task at that time:</span>
              {clashes.map((c, i) => <span key={i} style={{ fontWeight: 500 }}>{c.name}: {c.duty} ({c.event}, {fmtTime(c.starts_at)})</span>)}
              <div className="toolbar"><button type="button" className="btn small" onClick={() => assign(null, true)}>Give anyway</button><button type="button" className="btn small" onClick={() => setClashes(null)}>Change people</button></div>
            </div>
          )}
          <div className="field">
            <label htmlFor="dteam">Department</label>
            <select id="dteam" className="input" value={d.team_id} onChange={(e) => { setD({ ...d, team_id: e.target.value }); setPicked([]) }}>
              <option value="">Choose…</option>
              {tree?.map((g) => g.departments.length ? (
                <optgroup key={g.id} label={g.name}>
                  <option value={g.id}>{g.name}: ghat heads</option>
                  {g.departments.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
                </optgroup>
              ) : <option key={g.id} value={g.id}>{g.name}</option>)}
            </select>
          </div>
          {chosen && (
            <div className="field">
              <label>People {picked.length > 0 && <span className="muted">· {picked.length} chosen</span>}</label>
              {chosen.members.length === 0 ? <p className="muted" style={{ margin: 0 }}>No one in {chosen.name} yet. Add people under Conference team.</p> : (
                <div className="task-people">
                  {chosen.members.length > 1 && <button type="button" className="btn small ghost" onClick={() => setPicked(picked.length ? [] : chosen.members.filter((m) => m.signed_in).map((m) => m.id))}>{picked.length ? 'Clear' : 'Choose everyone'}</button>}
                  {chosen.members.map((m) => (
                    <label key={m.id} className={`task-person ${m.signed_in ? '' : 'off'}`} title={m.signed_in ? '' : 'Not signed in to the app yet, so a task cannot reach them'}>
                      <input type="checkbox" disabled={!m.signed_in} checked={picked.includes(m.id)} onChange={(e) => setPicked(e.target.checked ? [...picked, m.id] : picked.filter((x) => x !== m.id))} />
                      <span><b>{m.name}</b><small className="muted">{m.role_label}{m.signed_in ? '' : ' · not in the app yet'}</small></span>
                    </label>
                  ))}
                </div>
              )}
            </div>
          )}
          <div className="field"><label htmlFor="dt">Task</label><input id="dt" className="input" required value={d.title} onChange={(e) => setD({ ...d, title: e.target.value })} placeholder="Gate 3 registration desk" /></div>
          <div className="row2">
            <div className="field"><label htmlFor="dstart">Starts</label><input id="dstart" type="datetime-local" className="input" required value={d.starts_at} onChange={(e) => setD({ ...d, starts_at: e.target.value })} /></div>
            <div className="field"><label htmlFor="dh">Hours</label><select id="dh" className="input" value={d.hours} onChange={(e) => setD({ ...d, hours: e.target.value })}>{['1', '2', '3', '4', '6', '8', '12'].map((h) => <option key={h} value={h}>{h} hours</option>)}</select></div>
          </div>
          <div className="field"><label htmlFor="dl">Where to report</label><input id="dl" className="input" value={d.location} onChange={(e) => setD({ ...d, location: e.target.value })} placeholder="Gate 3" /></div>
          <div className="field"><label htmlFor="di">Instructions</label><textarea id="di" className="input" value={d.instructions} onChange={(e) => setD({ ...d, instructions: e.target.value })} /></div>
          <details>
            <summary className="muted" style={{ cursor: 'pointer', fontSize: 13 }}>Someone not in this department? Add by Member ID</summary>
            <div className="field" style={{ marginTop: 8 }}><textarea id="dm" className="input mono" placeholder="ABVP-TS-000123, ABVP-TS-000456" value={d.member_ids} onChange={(e) => setD({ ...d, member_ids: e.target.value })} aria-label="Member IDs" /></div>
          </details>
          <div><button className="btn primary" disabled={!picked.length && !d.member_ids.trim()}>Give task{picked.length > 1 ? ` to ${picked.length}` : ''}</button></div>
        </form>
      </div>
    </>
  )
}

export function HelpTab({ id }: { id: number }) {
  const [status, setStatus] = useState('')
  const { data, reload, error } = useFetch<Help[]>(`/admin/events/${id}/help${qs({ status })}`)
  const [reply, setReply] = useState<Record<number, string>>({})
  const [err, setErr] = useState<unknown>(null)

  // Chats arrive while the desk watches: refresh every 10 seconds.
  useEffect(() => {
    const t = window.setInterval(reload, 10000)
    return () => window.clearInterval(t)
  }, [reload])

  async function send(h: Help) {
    try { await api.post(`/help/${h.id}/reply`, { body: reply[h.id] }); setReply({ ...reply, [h.id]: '' }); reload() } catch (x) { setErr(x) }
  }
  async function setHelpStatus(h: Help, s: string) {
    try { await api.patch(`/admin/events/${id}/help/${h.id}`, { status: s }); reload() } catch (x) { setErr(x) }
  }

  return (
    <section className="card">
      <div className="page-head"><div><h3>Help desk</h3><p className="sub muted" style={{ margin: 0, fontSize: 13 }}>Tickets and chats from delegates. Updates every 10 seconds.</p></div>
        <div className="chips">{[['', 'All'], ['open', 'New'], ['in_progress', 'Being handled'], ['resolved', 'Resolved']].map(([k, l]) => <button key={k} className={`chip ${status === k ? 'on' : ''}`} onClick={() => setStatus(k)}>{l}</button>)}</div>
      </div>
      <ErrorBox error={error ?? err} />
      {data?.length === 0 && <Empty>No help requests.</Empty>}
      <div className="feed">
        {data?.map((h) => (
          <div className="post" key={h.id} style={h.category === 'medical' && h.status !== 'resolved' ? { borderColor: 'var(--bad)', boxShadow: 'inset 3px 0 0 var(--bad)' } : undefined}>
            <div className="page-head">
              <div><span className={`pill ${h.category === 'medical' ? 'bad' : 'mute'}`}>{h.category_label}</span> <b style={{ marginLeft: 6 }}>{h.raised_by}</b>{h.guest && <span className="pill warn" style={{ marginLeft: 6 }} title="Raised without signing in – call them back">No account</span>} {h.raiser_mobile && <a className="mono" href={`tel:${h.raiser_mobile}`}>{h.raiser_mobile}</a>}{h.raiser_email && <a className="muted" href={`mailto:${h.raiser_email}`} style={{ marginLeft: 8, fontSize: 13 }}>{h.raiser_email}</a>}</div>
              <span className="muted" style={{ fontSize: 12 }}>{fmtTime(h.at)}{h.waiting_minutes !== null ? ` · waiting ${h.waiting_minutes} min` : ''}</span>
            </div>
            <div className="chat">
              <div className="bubble them"><span>{h.message}</span>{h.location ? <small>at {h.location}</small> : null}</div>
              {h.replies.map((r, i) => (
                <div key={i} className={`bubble ${r.from_team ? 'us' : 'them'}`}>
                  {r.from_team && <small className="by">{r.by}</small>}
                  <span>{r.body}</span>
                  <small>{fmtTime(r.at)}</small>
                </div>
              ))}
            </div>
            {h.status !== 'resolved' && (
              <div className="toolbar">
                <input className="input" style={{ flex: 1, minWidth: 200 }} placeholder={h.category === 'chat' ? 'Type a message' : 'Reply to them'} value={reply[h.id] ?? ''} onChange={(e) => setReply({ ...reply, [h.id]: e.target.value })} aria-label="Reply" />
                <button className="btn small" disabled={!reply[h.id]} onClick={() => send(h)}>Send</button>
                <button className="btn small good" onClick={() => setHelpStatus(h, 'resolved')}>Resolved</button>
              </div>
            )}
          </div>
        ))}
      </div>
    </section>
  )
}

export function AnnouncementsTab({ id }: { id: number }) {
  const { data, reload } = useFetch<{ id: number; title: string; body: string; audience: string; recipients: number; sent_by: string | null; at: string }[]>(`/admin/events/${id}/announcements`)
  const [f, setF] = useState({ title: '', body: '', audience: 'everyone' })
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)

  async function send(e: FormEvent) {
    e.preventDefault(); setErr(null)
    try { const r = await api.post<{ recipients: number }>(`/admin/events/${id}/announcements`, f); setMsg(`Sent to ${r.data.recipients} people.`); setF({ ...f, title: '', body: '' }); reload() } catch (x) { setErr(x) }
  }

  return (
    <div className="grid2">
      <form className="card" onSubmit={send}>
        <h3>Send an announcement</h3>
        <p className="muted">Shows as a notification and on the event page in the app. Use it for changes on the day: timings, venue, food, transport.</p>
        {msg && <div className="notice">{msg}</div>}
        <ErrorBox error={err} />
        <div className="chips">
          <button type="button" className={`chip ${f.audience === 'everyone' ? 'on' : ''}`} onClick={() => setF({ ...f, audience: 'everyone' })}>Everyone at the event</button>
          <button type="button" className={`chip ${f.audience === 'team_only' ? 'on' : ''}`} onClick={() => setF({ ...f, audience: 'team_only' })}>Volunteers and team only</button>
        </div>
        <div className="field"><label htmlFor="at">Headline</label><input id="at" className="input" required value={f.title} onChange={(e) => setF({ ...f, title: e.target.value })} placeholder="Lunch moved to 1:30 PM" /></div>
        <div className="field"><label htmlFor="ab">Message</label><textarea id="ab" className="input" required value={f.body} onChange={(e) => setF({ ...f, body: e.target.value })} /></div>
        <div><button className="btn primary">Send</button></div>
      </form>
      <section className="card">
        <h3>Sent</h3>
        {data?.length === 0 && <Empty>Nothing sent yet.</Empty>}
        <div className="feed">{data?.map((a) => (
          <div className="post" key={a.id}><span className="who">{fmtTime(a.at)} · {a.sent_by} · {a.audience === 'everyone' ? 'Everyone' : 'Team only'} · {a.recipients} people</span><b>{a.title}</b><span>{a.body}</span></div>
        ))}</div>
      </section>
    </div>
  )
}
