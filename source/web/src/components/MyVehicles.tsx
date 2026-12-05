import { useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Icon, telHref } from './ui'

interface Passenger {
  id: number; name: string | null; member_id: string | null; mobile: string | null
  mode: string | null; reference: string | null; arriving_at: string | null; arrival_point: string | null; picked_up: boolean
}
interface Vehicle {
  id: number; event: { id: number; title: string }; name: string; number: string | null; capacity: number
  pickup_point: string | null; departs_at: string | null; passengers: Passenger[]
}

const MODE: Record<string, string> = { train: '🚆 Train', bus: '🚌 Bus', flight: '✈️ Flight', own: '🚗 Own vehicle', other: 'Other' }
const when = (iso: string) => new Intl.DateTimeFormat('en-IN', { timeZone: 'Asia/Kolkata', weekday: 'short', day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }).format(new Date(iso))

/** For the karyakarta in charge of a vehicle: who to pick up, how they come, and a tick when picked up. */
export default function MyVehicles() {
  const { data, reload } = useFetch<Vehicle[]>('/me/vehicles')
  const [busy, setBusy] = useState<number | null>(null)
  const [err, setErr] = useState<unknown>(null)
  if (!data || data.length === 0) return null

  async function mark(v: Vehicle, p: Passenger) {
    setBusy(p.id); setErr(null)
    try { await api.post(`/me/vehicles/${v.id}/passengers/${p.id}`, { picked_up: !p.picked_up }); reload() }
    catch (x) { setErr(x) } finally { setBusy(null) }
  }

  return (
    <section style={{ marginBottom: 34 }}>
      <h2 style={{ fontSize: 28, fontWeight: 800, marginBottom: 12 }}>My vehicle{data.length > 1 ? 's' : ''}</h2>
      <ErrorBox error={err} />
      {data.map((v) => {
        const done = v.passengers.filter((p) => p.picked_up).length
        return (
          <div key={v.id} className="card veh" style={{ marginBottom: 14 }}>
            <div className="veh-head">
              <span className="veh-ic"><Icon name="bus" size={24} /></span>
              <div style={{ flex: 1, minWidth: 0 }}>
                <b style={{ fontSize: 19 }}>{v.name}</b>{v.number && <span className="mono veh-no">{v.number}</span>}
                <div className="muted" style={{ fontSize: 14 }}>{[v.pickup_point && `Pickup at ${v.pickup_point}`, v.departs_at && `leaves ${when(v.departs_at)}`, v.event.title].filter(Boolean).join(' · ')}</div>
              </div>
              <span className="veh-count"><b>{done}/{v.passengers.length}</b><small>picked up</small></span>
            </div>
            {v.passengers.length === 0 ? <p className="muted" style={{ margin: '12px 0 0' }}>No passengers yet. The organisers will add people to this vehicle.</p> : (
              <div className="veh-list">
                {v.passengers.map((p) => (
                  <div key={p.id} className={`veh-row ${p.picked_up ? 'done' : ''}`}>
                    <div style={{ flex: 1, minWidth: 0 }}>
                      <b>{p.name}</b>
                      <div className="muted" style={{ fontSize: 13 }}>
                        {[p.mode && (MODE[p.mode] ?? p.mode), p.reference, p.arriving_at && when(p.arriving_at), p.arrival_point].filter(Boolean).join(' · ')}
                      </div>
                    </div>
                    {p.mobile && <a className="call" href={telHref(p.mobile)} aria-label={`Call ${p.name}`}><Icon name="phone" size={17} /></a>}
                    <button className={`btn sm ${p.picked_up ? '' : 'primary'}`} disabled={busy === p.id} onClick={() => mark(v, p)}>
                      {p.picked_up ? '✓ Picked up' : 'Picked up'}
                    </button>
                  </div>
                ))}
              </div>
            )}
          </div>
        )
      })}
    </section>
  )
}
