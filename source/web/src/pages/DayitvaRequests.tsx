import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import { ErrorBox, Icon, Skeleton } from '../components/ui'
import { useSeo } from '../seo'
import { useFetch } from '../useFetch'

interface Req { id: number; kind: 'add' | 'remove' | 'correction'; status: 'pending' | 'approved' | 'rejected'; summary?: string; note?: string; admin_note?: string; for_self?: boolean; person?: { name: string } }
interface Unit { id: number; name: string; children_count?: number }
interface Opt { id: number; name: string; name_hi?: string | null }
interface Options { kendriya_id?: number; posts: Opt[]; teams: Opt[]; person?: { name: string } | null; dayitvas?: { id: number; label: string }[] }

const KIND = { add: 'Add dayitva', remove: 'Remove dayitva', correction: 'Correction' }
const STATUS = { pending: ['Waiting', 'dr-wait'], approved: ['Approved', 'dr-ok'], rejected: ['Not approved', 'dr-no'] } as const

/** Ask for a missing or wrong dayitva; an admin decides, and the status shows here. */
export default function DayitvaRequests() {
  useSeo({ title: 'Dayitva requests', description: 'Ask for a missing or wrong dayitva.', noindex: true })
  const { me } = useAuth()
  const list = useFetch<Req[]>(me ? '/sangathan/requests' : null)
  const [open, setOpen] = useState(false)
  const [sent, setSent] = useState(false)

  if (!me) return <div className="page wrap" style={{ maxWidth: 720 }}><p><Link to="/login?next=/sangathan/requests">Please sign in to ask for a dayitva change.</Link></p></div>

  return (
    <div className="page wrap" style={{ maxWidth: 720 }}>
      <Link to="/me" className="btn sm" style={{ marginBottom: 16 }}><Icon name="back" size={16} /> Me</Link>
      <h1 style={{ fontSize: 30, fontWeight: 800 }}>Dayitva requests</h1>
      <p className="dr-intro">Missed in the Sangathan list, or something is wrong? Ask here. An admin checks every request and you can see its status below.</p>
      {sent && <p className="dr-sent"><Icon name="check" size={16} /> Request sent. An admin will look at it.</p>}
      {open ? <NewRequest onDone={() => { setOpen(false); setSent(true); list.reload() }} onCancel={() => setOpen(false)} /> : (
        <button className="btn primary" style={{ margin: '6px 0 16px' }} onClick={() => { setOpen(true); setSent(false) }}>+ New request</button>
      )}
      <ErrorBox error={list.error} />
      {!list.data ? (!list.error && <Skeleton h={80} n={2} />) : list.data.length === 0 ? <p className="muted">No requests yet.</p> : (
        <div style={{ display: 'grid', gap: 10 }}>
          {list.data.map((r) => (
            <div key={r.id} className="card dr-card">
              <div className="dr-top"><small className="muted">{KIND[r.kind]}</small><span className={`dr-status ${STATUS[r.status][1]}`}>{STATUS[r.status][0]}</span></div>
              <b>{r.summary ?? r.note}</b>
              {r.person && !r.for_self && <span className="muted">For {r.person.name}</span>}
              {r.summary && r.note && <span>“{r.note}”</span>}
              {r.admin_note && <span className={`dr-reply ${STATUS[r.status][1]}`}>Admin: {r.admin_note}</span>}
            </div>
          ))}
        </div>
      )}
    </div>
  )
}

function NewRequest({ onDone, onCancel }: { onDone: () => void; onCancel: () => void }) {
  const { me } = useAuth()
  const [kind, setKind] = useState<'add' | 'remove' | 'correction'>('add')
  const [self, setSelf] = useState(true)
  const [member, setMember] = useState('')
  const [kendriya, setKendriya] = useState(false)
  const [levels, setLevels] = useState<Unit[][]>([])
  const [picked, setPicked] = useState<(number | null)[]>([])
  const [opts, setOpts] = useState<Options | null>(null)
  const [what, setWhat] = useState('')
  const [role, setRole] = useState<'head' | 'member'>('member')
  const [dayitvas, setDayitvas] = useState<{ id: number; label: string }[] | null>(null)
  const [dayitva, setDayitva] = useState<number | null>(null)
  const [note, setNote] = useState('')
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)

  const unitId = kendriya ? opts?.kendriya_id ?? null : [...picked].reverse().find((x) => x != null) ?? null

  useEffect(() => { api.get<Unit[]>('/org/units').then((u) => { setLevels([u.data]); setPicked([null]) }).catch(setErr) }, [])
  useEffect(() => { api.get<Options>(`/sangathan/request-options${unitId ? `?unit_id=${unitId}` : ''}`).then((r) => setOpts(r.data)).catch(setErr) }, [unitId])

  async function pick(i: number, id: number | null) {
    const nl = levels.slice(0, i + 1); const np = picked.slice(0, i + 1); np[i] = id
    setWhat('')
    if (id) {
      const u = levels[i].find((x) => x.id === id)
      if ((u?.children_count ?? 1) > 0) {
        const kids = await api.get<Unit[]>(`/org/units?parent_id=${id}`).then((r) => r.data).catch(() => [] as Unit[])
        if (kids.length) { nl.push(kids); np.push(null) }
      }
    }
    setLevels(nl); setPicked(np)
  }

  async function findDayitvas() {
    const who = self ? me?.profile?.member_id : member.trim()
    if (!who) return
    try { const d = (await api.get<Options>(`/sangathan/request-options?member=${encodeURIComponent(who)}`)).data; setDayitvas(d.dayitvas ?? []); if (!d.person) setErr(new Error('No member with that member number or username.')) } catch (e) { setErr(e) }
  }

  const ready = kind === 'add' ? !!unitId && !!what && (self || !!member.trim()) : kind === 'remove' ? !!dayitva : !!note.trim()

  async function send() {
    setBusy(true); setErr(null)
    const [t, id] = what.split(':')
    try {
      await api.post('/sangathan/requests', {
        kind, ...(self ? {} : { member: member.trim() }),
        ...(kind === 'add' ? { org_unit_id: unitId, ...(t === 'post' ? { post_id: +id } : { team_id: +id, team_role: role }) } : {}),
        ...(kind === 'remove' ? { sangathan_member_id: dayitva } : {}),
        ...(note.trim() ? { note: note.trim() } : {}),
      })
      onDone()
    } catch (e) { setErr(e) } finally { setBusy(false) }
  }

  return (
    <div className="card" style={{ display: 'grid', gap: 14, marginBottom: 18 }}>
      <div className="field"><label>What do you want?</label>
        <div className="seg-row">{(['add', 'remove', 'correction'] as const).map((k) => <button key={k} type="button" className={`seg-btn ${kind === k ? 'on' : ''}`} onClick={() => setKind(k)}>{k === 'add' ? 'Add' : k === 'remove' ? 'Remove' : 'Correction'}</button>)}</div>
      </div>
      <div className="field"><label>For whom?</label>
        <div className="seg-row"><button type="button" className={`seg-btn ${self ? 'on' : ''}`} onClick={() => { setSelf(true); setDayitvas(null) }}>Me</button><button type="button" className={`seg-btn ${!self ? 'on' : ''}`} onClick={() => { setSelf(false); setDayitvas(null) }}>Someone else</button></div>
        {!self && <><input className="input" placeholder="Member number or @username" value={member} onChange={(e) => setMember(e.target.value)} /><small>They need to be on ABVP Connect.</small></>}
      </div>
      {kind === 'add' && (
        <>
          <label className="dr-check"><input type="checkbox" checked={kendriya} onChange={(e) => { setKendriya(e.target.checked); setWhat('') }} /> Kendriya (national) dayitva</label>
          {!kendriya && levels.map((lv, i) => (
            <div key={i} className="field"><label>{i === 0 ? 'Prant' : 'Below (optional)'}</label>
              <select className="input" value={picked[i] ?? ''} onChange={(e) => pick(i, e.target.value ? +e.target.value : null)}>
                <option value="">{i === 0 ? 'Choose prant' : '— stop here —'}</option>
                {lv.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}
              </select>
            </div>
          ))}
          {unitId && opts && (
            <div className="field"><label>Dayitva</label>
              <select className="input" value={what} onChange={(e) => setWhat(e.target.value)}>
                <option value="">Choose dayitva</option>
                {opts.posts.map((p) => <option key={p.id} value={`post:${p.id}`}>{p.name}</option>)}
                {opts.teams.map((t) => <option key={t.id} value={`team:${t.id}`}>{t.name} team</option>)}
              </select>
              {what.startsWith('team:') && <div className="seg-row"><button type="button" className={`seg-btn ${role === 'head' ? 'on' : ''}`} onClick={() => setRole('head')}>Team head</button><button type="button" className={`seg-btn ${role === 'member' ? 'on' : ''}`} onClick={() => setRole('member')}>Team member</button></div>}
            </div>
          )}
        </>
      )}
      {kind === 'remove' && (
        <div className="field"><label>Which dayitva?</label>
          <button type="button" className="btn sm" style={{ justifySelf: 'start' }} onClick={findDayitvas}>Show current dayitvas</button>
          {dayitvas && dayitvas.length === 0 && <small>No dayitva this term.</small>}
          {dayitvas?.map((d) => <label key={d.id} className="dr-check"><input type="radio" name="dv" checked={dayitva === d.id} onChange={() => setDayitva(d.id)} /> {d.label}</label>)}
        </div>
      )}
      <div className="field"><label>{kind === 'correction' ? 'What is wrong?' : 'Note for the admin (optional)'}</label>
        <textarea className="input" style={{ height: 96, paddingTop: 12 }} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} placeholder={kind === 'correction' ? 'e.g. My post should be Prant Sah Mantri, not Prant Mantri' : 'e.g. Missed in the list'} />
      </div>
      <ErrorBox error={err} />
      <div style={{ display: 'flex', gap: 10 }}>
        <button className="btn primary" disabled={!ready || busy} onClick={send}>{busy ? 'Sending…' : 'Send request'}</button>
        <button className="btn" onClick={onCancel}>Cancel</button>
      </div>
    </div>
  )
}
