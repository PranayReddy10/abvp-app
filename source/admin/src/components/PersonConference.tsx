import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { api, ApiError } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Person { user_id: number; name: string; member_id: string | null; mobile: string }
export interface Conf {
  event: { id: number; title: string }
  registration: { id: number; kind: string; status: string; note: string | null; checked_in_at: string | null; on_list: boolean } | null
  travel: {
    mode: string | null; reference: string | null; arriving_at: string | null; arrival_point: string | null; departing_at: string | null
    needs_pickup: boolean; needs_stay: boolean; vehicle_id: number | null
    vehicle: { name: string; pickup_point: string | null; departs_at: string | null; driver_name: string | null; driver_phone: string | null; vehicle_number?: string | null } | null
    pickup_by: Person | null; pickup_note: string | null; pickup_status: string; picked_up_at: string | null; notes: string | null
  } | null
  stay: { room_id: number; place: string; room: string; address: string | null; map_url: string | null; checked_in: boolean; checked_out: boolean } | null
  options: {
    stays: { id: number; name: string; for_gender: string; fits: boolean; rooms: { id: number; name: string; capacity: number; free: number }[] }[]
    vehicles: { id: number; name: string; pickup_point: string | null; departs_at: string | null; seats_left: number }[]
    drivers: (Person & { team: string | null })[]
  }
  teams: { id: number; name: string | null; role: string | null }[]
  pickup_duties: (Person & { arriving_at: string | null; arrival_point: string | null; picked_up: boolean })[]
}

const when = (iso: string | null | undefined) => (iso ? new Date(iso).toLocaleString('en-IN', { timeZone: 'Asia/Kolkata', weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }) : '–')
const STATUS: Record<string, [string, string]> = {
  registered: ['On the delegate list', 'ok'], pending: ['Waiting approval', 'warn'], waitlisted: ['Waitlisted', 'warn'],
  cancelled: ['Taken off the list', 'bad'], rejected: ['Not approved', 'bad'],
}
const MODES: Record<string, string> = { train: 'Train', bus: 'Bus', flight: 'Flight', car: 'Car / own vehicle', other: 'Other' }

/** Load once for the person page; the tabs share it. */
export function useConference(userId: number | string | undefined) {
  return useFetch<Conf>(userId ? `/admin/accounts/${userId}/conference` : null)
}

/**
 * The person's conference in one place: on the delegate list or not (take off / put back),
 * where they arrive, which bed, which vehicle and which transport volunteer picks them up.
 */
export default function PersonConference({ userId, conf, onChanged }: { userId: number | string; conf: ReturnType<typeof useConference>; onChanged?: () => void }) {
  const { data: c, error } = conf
  const [err, setErr] = useState<unknown>(null)
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [room, setRoom] = useState('')
  const [pick, setPick] = useState({ needs: false, vehicle: '', by: '', note: '' })
  useEffect(() => {
    if (!c) return
    setRoom(c.stay ? String(c.stay.room_id) : '')
    setPick({ needs: !!c.travel?.needs_pickup, vehicle: c.travel?.vehicle_id ? String(c.travel.vehicle_id) : '', by: c.travel?.pickup_by?.member_id ?? c.travel?.pickup_by?.mobile ?? '', note: c.travel?.pickup_note ?? '' })
  }, [c])

  if (error) return <section className="card"><ErrorBox error={error instanceof ApiError && error.code === 'NO_CONFERENCE' ? new ApiError(404, 'X', 'No published conference yet.') : error} /></section>
  if (!c) return <section className="card"><Skeleton rows={5} /></section>

  async function run(f: () => Promise<unknown>, done: string) {
    setBusy(true); setErr(null); setMsg('')
    try { await f(); setMsg(done); conf.reload(); onChanged?.() } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  const r = c.registration
  const t = c.travel
  const [label, tone] = r ? STATUS[r.status] ?? [r.status, 'mute'] : ['Not a delegate', 'mute']

  return (
    <div className="pc-grid">
      <section className="card pc-card">
        <header className="pc-head">
          <div><h3>Delegate</h3><span className="muted">{c.event.title}</span></div>
          <span className={`pill ${tone}`}>{label}</span>
        </header>
        {!r && <p className="muted">They have not filled the delegate form. Use <b>Fill delegate form</b> in their details to add them.</p>}
        {r && (
          <>
            {r.note && !r.on_list && <p className="muted" style={{ margin: 0 }}>Reason: {r.note}</p>}
            {r.checked_in_at && <div className="dl"><span>Arrived at the venue</span><b>{when(r.checked_in_at)}</b></div>}
            <div className="toolbar">
              {r.on_list
                ? <button className="btn small danger" disabled={busy} onClick={() => {
                    const why = window.prompt('Why are you taking them off the delegate list? They will see this.')?.trim()
                    if (why) run(() => api.post(`/admin/accounts/${userId}/conference/registration`, { action: 'remove', reason: why }), 'Taken off the list. Their bed and pickup were freed, and they were told.')
                  }}>✕ Take off delegate list</button>
                : <button className="btn small primary" disabled={busy} onClick={() => run(() => api.post(`/admin/accounts/${userId}/conference/registration`, { action: 'restore' }), 'Back on the delegate list. They were told.')}>✓ Put back on the list</button>}
            </div>
          </>
        )}
      </section>

      <section className="card pc-card">
        <header className="pc-head"><h3>Arrival</h3>{t?.mode && <span className="pill info">{MODES[t.mode] ?? t.mode}</span>}</header>
        {!t && <p className="muted">No travel details yet. They are added with the delegate form.</p>}
        {t && (
          <div className="pc-facts">
            <div className="dl"><span>Arriving</span><b>{when(t.arriving_at)}</b></div>
            <div className="dl"><span>At</span><b>{t.arrival_point ?? '–'}</b></div>
            <div className="dl"><span>Train / bus / flight</span><b>{t.reference ?? '–'}</b></div>
            <div className="dl"><span>Leaving</span><b>{when(t.departing_at)}</b></div>
            {t.notes && <div className="dl" style={{ gridColumn: '1 / -1' }}><span>Their note</span><b>{t.notes}</b></div>}
          </div>
        )}
      </section>

      <section className="card pc-card">
        <header className="pc-head">
          <h3>Stay</h3>
          {c.stay ? <span className="pill ok">{c.stay.checked_in ? 'Checked in' : 'Bed given'}</span> : t?.needs_stay ? <span className="pill warn">Needs a bed</span> : <span className="pill mute">No stay</span>}
        </header>
        {c.stay && (
          <div className="pc-now">
            <b>🛏 {c.stay.place} · {c.stay.room}</b>
            <span className="muted">{c.stay.address ?? ''}{c.stay.map_url && <> · <a href={c.stay.map_url} target="_blank" rel="noreferrer">Map</a></>}</span>
          </div>
        )}
        {c.options.stays.length === 0
          ? <p className="muted">No stay places yet. Add them in <Link to={`/events/${c.event.id}?tab=Logistics`}>Event → Logistics</Link>.</p>
          : (
            <div className="pc-form">
              <select className="input" value={room} onChange={(e) => setRoom(e.target.value)} aria-label="Stay place and room">
                <option value="">No bed</option>
                {c.options.stays.map((s) => (
                  <optgroup key={s.id} label={`${s.name}${s.for_gender !== 'any' ? (s.for_gender === 'female' ? ' (women)' : ' (men)') : ''}${s.fits ? '' : ' – not for them'}`}>
                    {s.rooms.map((rm) => <option key={rm.id} value={rm.id} disabled={!s.fits || (rm.free === 0 && String(rm.id) !== room)}>{rm.name} · {rm.free} of {rm.capacity} free</option>)}
                  </optgroup>
                ))}
              </select>
              <button className="btn small primary" disabled={busy || room === (c.stay ? String(c.stay.room_id) : '')}
                onClick={() => run(() => api.put(`/admin/accounts/${userId}/conference/stay`, { room_id: room ? Number(room) : null }), room ? 'Bed given. They were told.' : 'Bed taken back.')}>Save stay</button>
            </div>
          )}
      </section>

      <section className="card pc-card">
        <header className="pc-head">
          <h3>Pickup</h3>
          {t?.pickup_status === 'picked_up' ? <span className="pill ok">Picked up {t.picked_up_at ? when(t.picked_up_at) : ''}</span>
            : t?.pickup_by || t?.vehicle ? <span className="pill info">Arranged</span>
            : t?.needs_pickup ? <span className="pill warn">Needs pickup</span> : <span className="pill mute">Not needed</span>}
        </header>
        {(t?.pickup_by || t?.vehicle) && (
          <div className="pc-now">
            {t.vehicle && <b>🚐 {t.vehicle.name}{t.vehicle.pickup_point ? ` · ${t.vehicle.pickup_point}` : ''}{t.vehicle.departs_at ? ` · leaves ${when(t.vehicle.departs_at)}` : ''}</b>}
            {t.vehicle?.driver_name && <span className="muted">{t.vehicle.vehicle_number ? `${t.vehicle.vehicle_number} · ` : ''}In charge: {t.vehicle.driver_name}{t.vehicle.driver_phone && <> · <a href={`tel:${t.vehicle.driver_phone}`}>{t.vehicle.driver_phone}</a></>}</span>}
            {t.pickup_by && <b>🙋 <Link to={`/people/${t.pickup_by.user_id}`}>{t.pickup_by.name}</Link> <span className="muted">· <a href={`tel:${t.pickup_by.mobile}`}>{t.pickup_by.mobile}</a></span></b>}
            {t.pickup_note && <span className="muted">{t.pickup_note}</span>}
          </div>
        )}
        {!t ? <p className="muted">Fill their delegate form first (arrival time and place).</p> : (
          <div className="pc-form" style={{ display: 'grid', gap: 8 }}>
            <label className="check"><input type="checkbox" checked={pick.needs} onChange={(e) => setPick({ ...pick, needs: e.target.checked })} /> Needs to be picked up</label>
            {pick.needs && (
              <>
                <div className="field"><label htmlFor="pc-veh">Vehicle (optional)</label>
                  <select id="pc-veh" className="input" value={pick.vehicle} onChange={(e) => setPick({ ...pick, vehicle: e.target.value })}>
                    <option value="">No vehicle</option>
                    {c.options.vehicles.map((v) => <option key={v.id} value={v.id} disabled={v.seats_left === 0 && String(v.id) !== pick.vehicle}>{v.name}{v.pickup_point ? ` · ${v.pickup_point}` : ''}{v.departs_at ? ` · ${when(v.departs_at)}` : ''} · {v.seats_left} seats left</option>)}
                  </select>
                </div>
                <div className="field"><label htmlFor="pc-by">Transport volunteer coming (Member ID or mobile)</label>
                  <input id="pc-by" className="input" list="pc-drivers" value={pick.by} placeholder="ABVP-…  or  98xxxxxxxx" onChange={(e) => setPick({ ...pick, by: e.target.value })} />
                  <datalist id="pc-drivers">{c.options.drivers.map((d) => <option key={d.user_id} value={d.member_id ?? d.mobile}>{d.name}{d.team ? ` – ${d.team}` : ''}</option>)}</datalist>
                  {c.options.drivers.length > 0 && <div className="chips" style={{ marginTop: 6 }}>{c.options.drivers.slice(0, 8).map((d) => <button type="button" key={d.user_id} className={`chip ${pick.by === (d.member_id ?? d.mobile) ? 'on' : ''}`} onClick={() => setPick({ ...pick, by: d.member_id ?? d.mobile })}>{d.name}</button>)}</div>}
                </div>
                <div className="field"><label htmlFor="pc-note">How they come (shown to the delegate)</label>
                  <input id="pc-note" className="input" maxLength={200} value={pick.note} placeholder="e.g. On bike, waiting at platform 1 exit" onChange={(e) => setPick({ ...pick, note: e.target.value })} />
                </div>
              </>
            )}
            <div><button className="btn small primary" disabled={busy} onClick={() => run(() => api.put(`/admin/accounts/${userId}/conference/pickup`, {
              needs_pickup: pick.needs, vehicle_id: pick.needs && pick.vehicle ? Number(pick.vehicle) : null, pickup_by: pick.needs ? pick.by.trim() || null : null, pickup_note: pick.needs ? pick.note.trim() || null : null,
            }), pick.needs ? 'Pickup saved. The delegate and the volunteer were told.' : 'Pickup removed.')}>Save pickup</button></div>
          </div>
        )}
      </section>

      {(c.teams.length > 0 || c.pickup_duties.length > 0) && (
        <section className="card pc-card" style={{ gridColumn: '1 / -1' }}>
          <header className="pc-head"><h3>Volunteer work</h3></header>
          {c.teams.length > 0 && <div className="chips">{c.teams.map((tm) => <Link key={tm.id} to="/conference-team" className="chip">{tm.name}{tm.role ? ` · ${tm.role.replace(/_/g, ' ')}` : ''}</Link>)}</div>}
          {c.pickup_duties.length > 0 && (
            <>
              <b style={{ marginTop: 6 }}>Picks up {c.pickup_duties.length} {c.pickup_duties.length === 1 ? 'delegate' : 'delegates'}</b>
              <div className="pc-duties">
                {c.pickup_duties.map((d) => (
                  <Link key={d.user_id} to={`/people/${d.user_id}`} className="person-row">
                    <span style={{ flex: 1, minWidth: 0 }}><b>{d.name}</b><span className="muted" style={{ display: 'block', fontSize: 12.5 }}>{when(d.arriving_at)} · {d.arrival_point ?? '–'} · {d.mobile}</span></span>
                    {d.picked_up ? <span className="pill ok">Picked up</span> : <span className="pill warn">To pick up</span>}
                  </Link>
                ))}
              </div>
            </>
          )}
        </section>
      )}

      {(err || msg) && <div style={{ gridColumn: '1 / -1' }}><ErrorBox error={err} />{msg && <div className="notice" role="status">{msg}</div>}</div>}
    </div>
  )
}
