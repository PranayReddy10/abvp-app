import { useState, type FormEvent } from 'react'
import { api, qs } from '../api'
import { downloadCsv, HBars } from '../components/charts'
import { Empty, ErrorBox, Skeleton } from '../components/ui'
import { fmtNum, fmtTime } from '../format'
import { useFetch } from '../useFetch'

interface Overview {
  participants: number
  stay: {
    beds: number; allocated: number; checked_in: number; waiting: number; prants: string[]
    places: { id: number; name: string; address: string | null; for_gender: string; prants: string[]; beds: number; used: number
      rooms: { id: number; name: string; capacity: number; people: { allocation_id: number; name: string; member_id: string | null; checked_in: boolean }[] }[] }[]
  }
  meals: { id: number; name: string; starts_at: string; ends_at: string; location: string | null; place_id: number | null; served: number; entitled: number; menu: string[] }[]
  food_places: Place[]
  pickup_points: Place[]
  vehicles: { id: number; name: string; vehicle_number: string | null; capacity: number; pickup_point: string | null; departs_at: string | null
    incharge_name: string | null; incharge_phone: string | null; incharge_member_id: string | null; passengers: number; picked_up: number }[]
  travel: { submitted: number; need_pickup: number; pickup_unassigned: number; picked_up: number }
  locations: { name: string; purpose: string; expires_at: string; last_seen: string | null; map_url: string | null; accuracy_m: number | null }[]
}
interface Place { id: number; title: string; location: string | null }
const NEW = 'new'

/** Pick one of the guide's places, or type a new one (it is then added to the guide). */
function PlacePick({ idFor, places, value, typed, onChange, newLabel, placeholder }: {
  idFor: string; places: Place[]; value: string; typed: string; onChange: (value: string, typed: string) => void; newLabel: string; placeholder: string
}) {
  const typing = value === NEW || places.length === 0
  return (
    <div style={{ display: 'grid', gap: 6 }}>
      {places.length > 0 && (
        <select id={idFor} className="input" value={value} onChange={(e) => onChange(e.target.value, '')}>
          <option value="">Not set</option>
          {places.map((p) => <option key={p.id} value={p.id}>{p.title}{p.location ? ` · ${p.location}` : ''}</option>)}
          <option value={NEW}>+ {newLabel}</option>
        </select>
      )}
      {typing && <input id={places.length ? undefined : idFor} className="input" value={typed} onChange={(e) => onChange(places.length ? NEW : '', e.target.value)} placeholder={placeholder} aria-label={newLabel} />}
    </div>
  )
}

interface Found { user_id: number; name: string; mobile: string | null; member_id: string | null; area: string | null }

interface Arrival {
  id: number; name: string; mobile: string; from: string | null; mode: string; reference: string | null; arriving_at: string | null
  arrival_point: string | null; needs_pickup: boolean; needs_stay: boolean; vehicle: string | null; pickup_status: string; room: string | null; notes: string | null
}

const SECTIONS = ['Stay', 'Food', 'Transport and arrivals', 'Return travel', 'Shared locations'] as const

interface Departure {
  id: number; name: string; mobile: string; from: string | null; return_at: string | null; mode: string; reference: string | null
  point: string | null; needs_drop: boolean; drop_status: string; filled: boolean; notes: string | null
}
const GENDER: Record<string, string> = { any: 'Everyone', female: 'Women only', male: 'Men only' }
const MODE: Record<string, string> = { train: 'Train', bus: 'Bus', flight: 'Flight', own: 'Own vehicle', other: 'Other' }

function local(iso: string) {
  const d = new Date(iso); const p = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`
}

export default function LogisticsTab({ id, title, startsAt }: { id: number; title: string; startsAt: string }) {
  const [section, setSection] = useState<(typeof SECTIONS)[number]>('Stay')
  const { data: o, reload, error } = useFetch<Overview>(`/admin/events/${id}/logistics`)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)
  const act = async (fn: () => Promise<string | void>) => {
    setErr(null); setMsg('')
    try { const m = await fn(); if (m) setMsg(m); reload() } catch (x) { setErr(x) }
  }

  if (error) return <ErrorBox error={error} />
  if (!o) return <Skeleton />

  return (
    <>
      <div className="kpis">
        <div className={`kpi ${o.stay.waiting ? 'alert' : ''}`}><span>Beds</span><b>{fmtNum(o.stay.allocated)}<span style={{ fontSize: 16, color: 'var(--muted)' }}> / {fmtNum(o.stay.beds)}</span></b><small>{o.stay.waiting ? `${o.stay.waiting} asked for a stay and have no room` : 'Everyone who asked has a room'}</small></div>
        <div className={`kpi ${o.travel.pickup_unassigned ? 'alert' : ''}`}><span>Pickups</span><b>{fmtNum(o.travel.picked_up)}<span style={{ fontSize: 16, color: 'var(--muted)' }}> / {fmtNum(o.travel.need_pickup)}</span></b><small>{o.travel.pickup_unassigned ? `${o.travel.pickup_unassigned} without a vehicle` : 'All pickups have a vehicle'}</small></div>
        <div className="kpi"><span>Travel details given</span><b>{fmtNum(o.travel.submitted)}</b><small>of {fmtNum(o.participants)} people</small></div>
        <div className="kpi"><span>Sharing location now</span><b>{fmtNum(o.locations.length)}</b><small>Only with their consent, for a set time</small></div>
      </div>
      <div className="chips">{SECTIONS.map((s) => <button key={s} className={`chip ${section === s ? 'on' : ''}`} onClick={() => setSection(s)}>{s}</button>)}</div>
      {msg && <div className="notice">{msg}</div>}
      <ErrorBox error={err} />
      {section === 'Stay' && <StaySection id={id} o={o} act={act} />}
      {section === 'Food' && <FoodSection id={id} o={o} act={act} startsAt={startsAt} />}
      {section === 'Transport and arrivals' && <TransportSection id={id} title={title} o={o} act={act} />}
      {section === 'Return travel' && <ReturnSection id={id} title={title} act={act} />}
      {section === 'Shared locations' && (
        <section className="card">
          <h3>People sharing their location with coordinators</h3>
          <p className="muted">Members turn this on themselves, choose who sees it and for how long, and can stop it any time. Points are deleted a day after sharing ends.</p>
          {o.locations.length === 0 && <Empty>No one is sharing right now.</Empty>}
          <div className="table-wrap"><table>
            <thead><tr><th>Person</th><th>Why</th><th>Last seen</th><th>Sharing until</th><th /></tr></thead>
            <tbody>{o.locations.map((l, i) => (
              <tr key={i}><td><b>{l.name}</b></td><td>{l.purpose}</td><td>{l.last_seen ? `${fmtTime(l.last_seen)}${l.accuracy_m ? ` · ±${l.accuracy_m} m` : ''}` : 'No position yet'}</td><td>{fmtTime(l.expires_at)}</td>
                <td>{l.map_url && <a className="btn small" href={l.map_url} target="_blank" rel="noreferrer">Open in Google Maps</a>}</td></tr>
            ))}</tbody>
          </table></div>
        </section>
      )}
    </>
  )
}

type Act = (fn: () => Promise<string | void>) => Promise<void>

/** Choose one or more prants: type to search the list, Enter or click to add, × to remove. */
function PrantPicker({ value, options, onChange, idFor }: { value: string[]; options: string[]; onChange: (v: string[]) => void; idFor: string }) {
  const [q, setQ] = useState('')
  const has = (p: string) => value.some((v) => v.toLowerCase() === p.toLowerCase())
  const add = (p: string) => { p = p.trim(); if (p && !has(p)) onChange([...value, p]); setQ('') }
  const matches = q ? options.filter((p) => !has(p) && p.toLowerCase().includes(q.toLowerCase())).slice(0, 8) : []
  return (
    <div className="prant-picker">
      {value.length > 0 && <div className="prant-chips">{value.map((p) => (
        <span key={p} className="prant-chip">{p}<button type="button" aria-label={`Remove ${p}`} onClick={() => onChange(value.filter((v) => v !== p))}>×</button></span>
      ))}</div>}
      <input id={idFor} className="input" value={q} placeholder={value.length ? 'Add another prant' : 'Type a prant, e.g. Telangana'}
        onChange={(e) => setQ(e.target.value)} onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); add(matches[0] ?? q) } }} />
      {matches.length > 0 && <div className="prant-options">{matches.map((p) => <button type="button" key={p} onClick={() => add(p)}>{p}</button>)}</div>}
    </div>
  )
}

function StaySection({ id, o, act }: { id: number; o: Overview; act: Act }) {
  const [f, setF] = useState({ name: '', address: '', for_gender: 'any', room_prefix: 'Room', room_count: '10', beds_per_room: '4' })
  const [prants, setPrants] = useState<string[]>([])
  const [editing, setEditing] = useState<{ id: number; name: string; address: string; for_gender: string; prants: string[] } | null>(null)
  const [assign, setAssign] = useState<Record<number, string>>({})

  const add = (e: FormEvent) => { e.preventDefault(); act(async () => {
    const r = await api.post<{ beds: number }>(`/admin/events/${id}/stays`, { ...f, prants, room_count: Number(f.room_count), beds_per_room: Number(f.beds_per_room) })
    setF({ ...f, name: '', address: '' }); setPrants([]); return `Added ${r.data.beds} beds.`
  }) }
  const saveEdit = (e?: FormEvent) => { e?.preventDefault(); if (!editing) return; act(async () => {
    await api.patch(`/admin/events/${id}/stays/${editing.id}`, { name: editing.name.trim(), address: editing.address.trim() || null, for_gender: editing.for_gender, prants: editing.prants })
    setEditing(null); return 'Place saved. The guide shows the new details too.'
  }) }
  const startEdit = (p: Overview['stay']['places'][number]) => setEditing({ id: p.id, name: p.name, address: p.address ?? '', for_gender: p.for_gender, prants: p.prants })

  return (
    <div className="grid2">
      <section className="card">
        <div className="page-head"><h3>Places and rooms</h3>
          <button className="btn primary small" onClick={() => act(async () => {
            const r = await api.post<{ allocated: number; left_without: string[] }>(`/admin/events/${id}/stays/auto-allocate`)
            return `Gave rooms to ${r.data.allocated} people.${r.data.left_without.length ? ` No bed left for: ${r.data.left_without.join(', ')}.` : ''}`
          })}>Allocate rooms automatically</button></div>
        <p className="muted">Automatic allocation fills rooms for everyone who asked for a stay, puts each prant in the hostels chosen for it, keeps people from the same unit together, and follows each place's women/men rule. Everyone is notified of their room.</p>
        {o.stay.places.length === 0 && <Empty>No places yet. Add a hostel or hall on the right.</Empty>}
        {o.stay.places.map((p) => (
          <div key={p.id} style={{ display: 'grid', gap: 8 }}>
            <div className="page-head"><b>{p.name} <span className="muted" style={{ fontWeight: 500 }}>· {GENDER[p.for_gender]} · {p.used}/{p.beds} beds</span></b>
              <div className="toolbar">
                {editing?.id !== p.id && <button className="btn small" onClick={() => startEdit(p)}>Edit</button>}
                <button className="btn small danger" onClick={() => act(async () => { await api.del(`/admin/events/${id}/stays/${p.id}`) })}>Remove place</button>
              </div></div>
            {p.address && editing?.id !== p.id && <span className="muted" style={{ fontSize: 13 }}>{p.address}</span>}
            {editing?.id === p.id ? (
              <form className="post" style={{ display: 'grid', gap: 10 }} onSubmit={saveEdit}>
                <div className="field"><label htmlFor={`en-${p.id}`}>Name</label><input id={`en-${p.id}`} className="input" required maxLength={120} value={editing.name} onChange={(e) => setEditing({ ...editing, name: e.target.value })} /></div>
                <div className="field"><label htmlFor={`ea-${p.id}`}>Address</label><input id={`ea-${p.id}`} className="input" maxLength={255} value={editing.address} onChange={(e) => setEditing({ ...editing, address: e.target.value })} /></div>
                <div className="field"><label htmlFor={`eg-${p.id}`}>Who stays here</label><select id={`eg-${p.id}`} className="input" value={editing.for_gender} onChange={(e) => setEditing({ ...editing, for_gender: e.target.value })}><option value="any">Everyone</option><option value="female">Women only</option><option value="male">Men only</option></select></div>
                <div className="field"><label htmlFor={`pp-${p.id}`}>Prants staying here</label>
                  <PrantPicker idFor={`pp-${p.id}`} value={editing.prants} options={o.stay.prants} onChange={(v) => setEditing({ ...editing, prants: v })} /></div>
                <div className="toolbar"><button className="btn primary small">Save</button><button type="button" className="btn small ghost" onClick={() => setEditing(null)}>Cancel</button></div>
              </form>
            ) : (
              <div className="prant-chips">
                <span className="muted" style={{ fontSize: 13 }}>Prants:</span>
                {p.prants.length ? p.prants.map((x) => <span key={x} className="prant-chip">{x}</span>) : <span className="pill warn">No prant chosen</span>}
                <button className="btn small" onClick={() => startEdit(p)}>{p.prants.length ? 'Change' : 'Choose prants'}</button>
              </div>
            )}
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(190px, 1fr))', gap: 8 }}>
              {p.rooms.map((r) => (
                <div key={r.id} className="post" style={{ gap: 6, borderColor: r.people.length >= r.capacity ? 'var(--line)' : 'var(--saffron)' }}>
                  <div className="page-head"><b>{r.name}</b><span className="muted" style={{ fontSize: 12 }}>{r.people.length}/{r.capacity}</span></div>
                  {r.people.map((m) => (
                    <div key={m.allocation_id} style={{ display: 'flex', gap: 6, alignItems: 'center', fontSize: 13 }}>
                      <span style={{ flex: 1, minWidth: 0, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }} title={m.member_id ?? ''}>{m.name}</span>
                      {m.checked_in ? <span className="pill ok">In</span> : <button className="btn small" onClick={() => act(async () => { await api.post(`/admin/events/${id}/allocations/${m.allocation_id}`, { action: 'check_in' }) })}>Check in</button>}
                      <button className="btn small" title="Remove from room" aria-label={`Remove ${m.name}`} onClick={() => act(async () => { await api.post(`/admin/events/${id}/allocations/${m.allocation_id}`, { action: 'remove' }) })}>×</button>
                    </div>
                  ))}
                  {r.people.length < r.capacity && (
                    <form style={{ display: 'flex', gap: 4 }} onSubmit={(e) => { e.preventDefault(); act(async () => { await api.post(`/admin/events/${id}/rooms/${r.id}/allocate`, { member_id: assign[r.id] }); setAssign({ ...assign, [r.id]: '' }) }) }}>
                      <input className="input mono" style={{ padding: '4px 8px', fontSize: 12 }} placeholder="Member ID" value={assign[r.id] ?? ''} onChange={(e) => setAssign({ ...assign, [r.id]: e.target.value })} aria-label={`Add to ${r.name}`} />
                      <button className="btn small">Add</button>
                    </form>
                  )}
                </div>
              ))}
            </div>
          </div>
        ))}
      </section>
      <form className="card" onSubmit={add}>
        <h3>Add a place to stay</h3>
        <p className="muted" style={{ margin: 0, fontSize: 13 }}>It also appears in the guide under <b>Accommodation</b>, listed under each prant you choose. Add its Pramukh, photos and map there.</p>
        <div className="field"><label htmlFor="sn">Name</label><input id="sn" className="input" required value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="Girls Hostel 3, Kakatiya University" /></div>
        <div className="field"><label htmlFor="sa">Address</label><input id="sa" className="input" value={f.address} onChange={(e) => setF({ ...f, address: e.target.value })} /></div>
        <div className="field"><label htmlFor="spr">Prants staying here <span className="muted" style={{ fontWeight: 500 }}>(one or more)</span></label>
          <PrantPicker idFor="spr" value={prants} options={o.stay.prants} onChange={setPrants} /></div>
        <div className="field"><label htmlFor="sg">Who stays here</label><select id="sg" className="input" value={f.for_gender} onChange={(e) => setF({ ...f, for_gender: e.target.value })}><option value="any">Everyone</option><option value="female">Women only</option><option value="male">Men only</option></select></div>
        <div className="row2">
          <div className="field"><label htmlFor="sp">Room name</label><input id="sp" className="input" required value={f.room_prefix} onChange={(e) => setF({ ...f, room_prefix: e.target.value })} /></div>
          <div className="field"><label htmlFor="sc">How many rooms</label><input id="sc" type="number" min={1} className="input" required value={f.room_count} onChange={(e) => setF({ ...f, room_count: e.target.value })} /></div>
        </div>
        <div className="field"><label htmlFor="sb">Beds per room</label><input id="sb" type="number" min={1} className="input" required value={f.beds_per_room} onChange={(e) => setF({ ...f, beds_per_room: e.target.value })} /></div>
        <div><button className="btn primary">Add place</button></div>
      </form>
    </div>
  )
}

function FoodSection({ id, o, act, startsAt }: { id: number; o: Overview; act: Act; startsAt: string }) {
  const [f, setF] = useState({ name: '', place: '', location: '', starts_at: local(startsAt), hours: '2', menu: '' })
  const [editing, setEditing] = useState<{ id: number; menu: string } | null>(null)
  const add = (e: FormEvent) => { e.preventDefault(); act(async () => {
    const s = new Date(f.starts_at)
    const placeId = f.place && f.place !== NEW ? Number(f.place) : null
    await api.post(`/admin/events/${id}/meal-sessions`, { name: f.name, place_id: placeId, location: placeId ? null : f.location || null, starts_at: s.toISOString(), ends_at: new Date(s.getTime() + Number(f.hours) * 3600000).toISOString(), menu: f.menu })
    setF({ ...f, name: '', menu: '' }); return 'Meal added. It shows on the place\'s Food page in the guide; counter volunteers pick it in Gate check-in.'
  }) }
  return (
    <div className="grid2">
      <section className="card">
        <h3>Meals served</h3>
        <p className="muted">Volunteers at the counter scan the same event pass. Each person gets one plate per meal; a second scan shows when and where they were served.</p>
        {o.meals.length === 0 ? <Empty>No meals yet.</Empty> : (
          <HBars rows={o.meals.map((m) => ({ label: m.name, value: m.served, hint: `${fmtTime(m.starts_at)} · ${m.location ?? ''} · ${m.served} of ${m.entitled}` }))} format={(n) => fmtNum(n)} unit={` / ${fmtNum(o.participants)}`} />
        )}
        <div className="meal-list">{o.meals.map((m) => (
          <div key={m.id} className="meal-row">
            <div className="meal-head">
              <span className="muted">{fmtTime(m.starts_at)}</span>
              <b>{m.name}</b>{m.location && <span className="muted"> · {m.location}</span>}
              <span className="meal-acts">
                <button type="button" className="btn small" onClick={() => setEditing(editing?.id === m.id ? null : { id: m.id, menu: m.menu.join('\n') })}>{m.menu.length ? 'Edit menu' : 'Add menu'}</button>
                {m.served === 0 && <button type="button" className="btn small danger" onClick={() => act(async () => { await api.del(`/admin/events/${id}/meal-sessions/${m.id}`) })}>Remove</button>}
              </span>
            </div>
            {editing?.id === m.id ? (
              <div className="meal-edit">
                <textarea className="input" rows={5} value={editing.menu} onChange={(e) => setEditing({ ...editing, menu: e.target.value })} placeholder={'Idli\nSambar\nCoconut chutney\nTea'} aria-label={`Menu for ${m.name}`} />
                <div className="row-btns">
                  <button type="button" className="btn small primary" onClick={() => act(async () => { await api.patch(`/admin/events/${id}/meal-sessions/${m.id}`, { menu: editing.menu }); setEditing(null); return 'Menu saved. It shows in the guide\'s Food section.' })}>Save menu</button>
                  <button type="button" className="btn small" onClick={() => setEditing(null)}>Cancel</button>
                </div>
              </div>
            ) : m.menu.length > 0 && <div className="meal-menu">{m.menu.join(' · ')}</div>}
          </div>
        ))}</div>
      </section>
      <form className="card" onSubmit={add}>
        <h3>Add a meal</h3>
        <div className="field"><label htmlFor="mn">Name</label><input id="mn" className="input" required value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} placeholder="Day 1 Lunch" /></div>
        <div className="field"><label htmlFor="ml2">Where</label>
          <PlacePick idFor="ml2" places={o.food_places} value={f.place} typed={f.location} onChange={(place, location) => setF({ ...f, place, location })} newLabel="New food place" placeholder="Dining hall B" />
          <small className="muted">From the guide's <b>Food</b> section. A new place is added there, and each Food page shows its meal times.</small></div>
        <div className="row2">
          <div className="field"><label htmlFor="ms2">Starts</label><input id="ms2" type="datetime-local" className="input" required value={f.starts_at} onChange={(e) => setF({ ...f, starts_at: e.target.value })} /></div>
          <div className="field"><label htmlFor="mh">Hours</label><select id="mh" className="input" value={f.hours} onChange={(e) => setF({ ...f, hours: e.target.value })}>{['1', '2', '3'].map((h) => <option key={h} value={h}>{h}</option>)}</select></div>
        </div>
        <div className="field"><label htmlFor="mm">Menu <span className="muted">(optional)</span></label>
          <textarea id="mm" className="input" rows={5} value={f.menu} onChange={(e) => setF({ ...f, menu: e.target.value })} placeholder={'Idli\nSambar\nCoconut chutney\nTea'} />
          <small className="muted">One dish per line. Delegates see it day by day in the guide's <b>Food</b> section. You can change it later.</small></div>
        <div><button className="btn primary">Add meal</button></div>
      </form>
    </div>
  )
}

/** Who goes back when, from where, and who needs a drop. Filled by delegates once admin opens the return travel form. */
function ReturnSection({ id, title, act }: { id: number; title: string; act: Act }) {
  const [filter, setFilter] = useState('need_drop')
  const { data: rows, reload } = useFetch<Departure[]>(`/admin/events/${id}/departures${qs({ filter })}`)
  const run = (fn: () => Promise<string | void>) => act(async () => { const m = await fn(); reload(); return m })
  return (
    <section className="card">
      <div className="page-head"><h3>Return travel</h3>
        <button className="btn small" disabled={!rows?.length} onClick={() => rows && downloadCsv(`${title.toLowerCase().replace(/\s+/g, '-')}-return-travel.csv`, rows.map(({ id: _i, ...r }) => r))}>Download CSV</button></div>
      <p className="muted">Switch the return travel form on in Guide → Settings. People fill when they leave, how, from where and whether they need a drop.</p>
      <div className="chips">
        {[['need_drop', 'Need drop'], ['dropped', 'Dropped'], ['', 'Everyone who filled'], ['not_filled', 'Not filled yet']].map(([k, l]) => (
          <button key={k} className={`chip ${filter === k ? 'on' : ''}`} onClick={() => setFilter(k)}>{l}</button>
        ))}
      </div>
      <div className="table-wrap"><table>
        <thead><tr><th>Person</th><th>Leaving</th><th>How</th><th>Drop</th></tr></thead>
        <tbody>{rows?.map((r) => (
          <tr key={r.id}>
            <td><b>{r.name}</b><div className="muted" style={{ fontSize: 12 }}>{r.from} · <span className="mono">{r.mobile}</span></div></td>
            <td style={{ whiteSpace: 'nowrap' }}>{r.return_at ? fmtTime(r.return_at) : '–'}<div className="muted" style={{ fontSize: 12 }}>{r.point ?? ''}</div></td>
            <td>{MODE[r.mode] ?? r.mode}{r.reference ? <div className="muted" style={{ fontSize: 12 }}>{r.reference}</div> : null}{r.notes ? <div className="muted" style={{ fontSize: 12 }}>{r.notes}</div> : null}</td>
            <td>{!r.filled ? <span className="pill warn">Not filled</span> : !r.needs_drop ? <span className="muted">{r.mode === 'own' ? 'Own vehicle' : 'Not needed'}</span>
              : r.drop_status === 'dropped' ? <span className="pill ok">Dropped</span>
              : <button className="btn small" onClick={() => run(async () => { await api.post(`/admin/events/${id}/departures/${r.id}/dropped`); return `${r.name} marked as dropped.` })}>Mark dropped</button>}</td>
          </tr>
        ))}</tbody>
      </table>{rows?.length === 0 && <Empty>No one here.</Empty>}</div>
    </section>
  )
}

function TransportSection({ id, title, o, act }: { id: number; title: string; o: Overview; act: Act }) {
  const [filter, setFilter] = useState('need_pickup')
  const { data: rows, reload } = useFetch<Arrival[]>(`/admin/events/${id}/arrivals${qs({ filter })}`)
  const [picked, setPicked] = useState<number[]>([])
  const [vehicle, setVehicle] = useState('')
  const [v, setV] = useState({ name: '', vehicle_number: '', capacity: '40', pickup: '', pickup_point: '', departs_at: '', incharge_name: '', incharge_phone: '' })
  const [who, setWho] = useState('')
  const [found, setFound] = useState<Found | null>(null)
  const [findMsg, setFindMsg] = useState('')
  async function findPerson() {
    if (who.trim().length < 4) return
    setFindMsg(''); setFound(null)
    try {
      const r = await api.get<Found>(`/admin/people/lookup?q=${encodeURIComponent(who.trim())}`)
      setFound(r.data); setV((x) => ({ ...x, incharge_name: r.data.name, incharge_phone: r.data.mobile ?? '' }))
    } catch (x) { setFindMsg(x instanceof Error ? x.message : 'Not found') }
  }

  const run = (fn: () => Promise<string | void>) => act(async () => { const m = await fn(); reload(); return m })
  const deleteVehicle = (x: { id: number; name: string; passengers: number }) => {
    const msg = x.passengers > 0
      ? `Delete ${x.name}? Its ${x.passengers} ${x.passengers === 1 ? 'passenger goes' : 'passengers go'} back to "No vehicle yet".`
      : `Delete ${x.name}?`
    if (window.confirm(msg)) run(async () => { await api.del(`/admin/events/${id}/vehicles/${x.id}`); return `${x.name} deleted.` })
  }

  return (
    <div className="grid2" style={{ gridTemplateColumns: 'minmax(0,1.7fr) minmax(0,1fr)' }}>
      <section className="card">
        <div className="page-head"><h3>Arrivals</h3>
          <button className="btn small" disabled={!rows?.length} onClick={() => rows && downloadCsv(`${title.toLowerCase().replace(/\s+/g, '-')}-arrivals.csv`, rows.map(({ id: _i, ...r }) => r))}>Download CSV</button></div>
        <div className="chips">
          {[['need_pickup', 'Need pickup'], ['unassigned', 'No vehicle yet'], ['picked_up', 'Picked up'], ['need_stay', 'Need stay'], ['', 'Everyone']].map(([k, l]) => (
            <button key={k} className={`chip ${filter === k ? 'on' : ''}`} onClick={() => { setFilter(k); setPicked([]) }}>{l}</button>
          ))}
        </div>
        {picked.length > 0 && (
          <div className="toolbar">
            <span><b>{picked.length}</b> selected</span>
            <select className="input" style={{ width: 200 }} value={vehicle} onChange={(e) => setVehicle(e.target.value)} aria-label="Vehicle"><option value="">Choose vehicle…</option>{o.vehicles.map((x) => <option key={x.id} value={x.id}>{x.name} ({x.capacity - x.passengers} seats left)</option>)}</select>
            <button className="btn primary small" disabled={!vehicle} onClick={() => run(async () => {
              const r = await api.post<{ assigned: number }>(`/admin/events/${id}/arrivals/assign`, { vehicle_id: Number(vehicle), travel_ids: picked })
              setPicked([]); return `${r.data.assigned} people assigned. They have been told where to wait.`
            })}>Assign to vehicle</button>
          </div>
        )}
        <div className="table-wrap"><table>
          <thead><tr><th /><th>Person</th><th>Arriving</th><th>How</th><th>Pickup</th><th>Room</th></tr></thead>
          <tbody>{rows?.map((r) => (
            <tr key={r.id}>
              <td>{r.pickup_status !== 'picked_up' && !r.vehicle && <input type="checkbox" aria-label={`Select ${r.name}`} checked={picked.includes(r.id)} onChange={(e) => setPicked(e.target.checked ? [...picked, r.id] : picked.filter((x) => x !== r.id))} />}</td>
              <td><b>{r.name}</b><div className="muted" style={{ fontSize: 12 }}>{r.from} · <span className="mono">{r.mobile}</span></div></td>
              <td style={{ whiteSpace: 'nowrap' }}>{r.arriving_at ? fmtTime(r.arriving_at) : '–'}<div className="muted" style={{ fontSize: 12 }}>{r.arrival_point}</div></td>
              <td>{MODE[r.mode]}{r.reference ? <div className="muted" style={{ fontSize: 12 }}>{r.reference}</div> : null}</td>
              <td>{!r.needs_pickup ? <span className="muted">{r.mode === 'own' ? 'Own vehicle' : 'Not needed'}</span> : r.pickup_status === 'picked_up' ? <span className="pill ok">Picked up</span>
                : r.vehicle ? <span style={{ whiteSpace: 'nowrap' }}>{r.vehicle} <button className="btn small" onClick={() => run(async () => { await api.post(`/admin/events/${id}/arrivals/${r.id}/picked-up`) })}>Picked up</button></span>
                : <span className="pill warn">No vehicle</span>}</td>
              <td>{r.room ?? (r.needs_stay ? <span className="pill warn">Needs room</span> : '–')}</td>
            </tr>
          ))}</tbody>
        </table>{rows?.length === 0 && <Empty>No one here.</Empty>}</div>
      </section>
      <div style={{ display: 'grid', gap: 12, alignContent: 'start' }}>
        <section className="card">
          <h3>Vehicles</h3>
          {o.vehicles.length === 0 && <Empty>No vehicles yet.</Empty>}
          <div className="history">{o.vehicles.map((x) => (
            <div key={x.id} style={{ gridTemplateColumns: 'minmax(0, 1fr) auto' }}>
              <div style={{ display: 'grid', gap: 2, padding: 0, border: 0, gridTemplateColumns: '1fr' }}>
                <b>{x.name}</b>
                <span>{x.passengers}/{x.capacity} · {x.picked_up} picked up{x.pickup_point ? ` · ${x.pickup_point}` : ''}{x.departs_at ? ` · ${fmtTime(x.departs_at)}` : ''}</span>
                {(x.vehicle_number || x.incharge_name) && <span className="muted" style={{ fontSize: 12 }}>{x.vehicle_number && <span className="mono">{x.vehicle_number}</span>}{x.vehicle_number && x.incharge_name ? ' · ' : ''}{x.incharge_name && <>In charge: {x.incharge_name}{x.incharge_phone && <> · <a href={`tel:${x.incharge_phone}`}>{x.incharge_phone}</a></>}</>}</span>}
              </div>
              <button type="button" className="btn small danger" aria-label={`Delete ${x.name}`} onClick={() => deleteVehicle(x)}>Delete</button>
            </div>
          ))}</div>
        </section>
        <form className="card" onSubmit={(e) => { e.preventDefault(); act(async () => {
          const pickupId = v.pickup && v.pickup !== NEW ? Number(v.pickup) : null
          await api.post(`/admin/events/${id}/vehicles`, {
            name: v.name, vehicle_number: v.vehicle_number || null, capacity: Number(v.capacity),
            pickup_id: pickupId, pickup_point: pickupId ? null : v.pickup_point || null,
            departs_at: v.departs_at ? new Date(v.departs_at).toISOString() : null,
            incharge_member_id: found?.member_id ?? (who.trim() || null), incharge_name: v.incharge_name || null, incharge_phone: v.incharge_phone || null,
          })
          setV({ ...v, name: '', vehicle_number: '', incharge_name: '', incharge_phone: '' }); setWho(''); setFound(null); return 'Vehicle added.'
        }) }}>
          <h3>Add a vehicle</h3>
          <div className="row2">
            <div className="field"><label htmlFor="vn">Name</label><input id="vn" className="input" required value={v.name} onChange={(e) => setV({ ...v, name: e.target.value })} placeholder="Bus 1" /></div>
            <div className="field"><label htmlFor="vc">Seats</label><input id="vc" type="number" min={1} className="input" required value={v.capacity} onChange={(e) => setV({ ...v, capacity: e.target.value })} /></div>
          </div>
          <div className="field"><label htmlFor="vno">Vehicle number <span className="muted" style={{ fontWeight: 500 }}>(optional)</span></label><input id="vno" className="input mono" value={v.vehicle_number} onChange={(e) => setV({ ...v, vehicle_number: e.target.value.toUpperCase() })} placeholder="TS 09 AB 1234" maxLength={20} /></div>
          <div className="field"><label htmlFor="vp">Pickup point</label>
            <PlacePick idFor="vp" places={o.pickup_points} value={v.pickup} typed={v.pickup_point} onChange={(pickup, pickup_point) => setV({ ...v, pickup, pickup_point })} newLabel="New pickup point" placeholder="Warangal station, exit 2" />
            <small className="muted">From the guide's <b>Transport</b> section. A new point is added there.</small></div>
          <div className="field"><label htmlFor="vd">Leaves at</label><input id="vd" type="datetime-local" className="input" value={v.departs_at} onChange={(e) => setV({ ...v, departs_at: e.target.value })} /></div>
          <fieldset className="field" style={{ border: 0, padding: 0, margin: 0, display: 'grid', gap: 6 }}>
            <label htmlFor="vw">Karyakarta in charge</label>
            <div style={{ display: 'flex', gap: 6 }}>
              <input id="vw" className="input mono" value={who} onChange={(e) => { setWho(e.target.value); setFound(null); setFindMsg('') }}
                onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); findPerson() } }} placeholder="Member ID or mobile" />
              <button type="button" className="btn small" disabled={who.trim().length < 4} onClick={findPerson}>Find</button>
            </div>
            {found && <small style={{ color: 'var(--ok, #1c9c6b)' }}>✓ {found.name}{found.area ? ` · ${found.area}` : ''}</small>}
            {findMsg && <small className="muted">{findMsg}</small>}
            <div className="row2">
              <input className="input" aria-label="In-charge name" value={v.incharge_name} onChange={(e) => setV({ ...v, incharge_name: e.target.value })} placeholder="Or type the name" />
              <input className="input" aria-label="In-charge phone" inputMode="tel" value={v.incharge_phone} onChange={(e) => setV({ ...v, incharge_phone: e.target.value })} placeholder="and phone" />
            </div>
          </fieldset>
          <div><button className="btn primary">Add vehicle</button></div>
        </form>
      </div>
    </div>
  )
}
