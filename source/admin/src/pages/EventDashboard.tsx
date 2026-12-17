import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { api, download } from '../api'
import { Columns, HBars, Split } from '../components/charts'
import { ErrorBox, Skeleton } from '../components/ui'
import { fmtNum } from '../format'
import { useFetch } from '../useFetch'

interface Dash {
  summary: {
    confirmed: number; waitlisted: number; pending: number; cancelled: number; arrived: number; states: number
    need_stay: number; stay_given: number; beds: number; beds_free: number
    need_pickup: number; pickups_waiting: number; pickups_unassigned: number; seats: number; seats_left: number
  }
  by_state: { state: string; confirmed: number; arrived: number; male: number; female: number; need_stay: number; stay_given: number; need_pickup: number }[]
  arrivals: { at: string; expected: number; arrived: number }[]
  arrival_points: { point: string; count: number }[]
  modes: { mode: string; count: number }[]
  stays: { id: number; name: string; for_gender: string; rooms: number; beds: number; used: number; checked_in: number; free: number }[]
  vehicles: { id: number; name: string; pickup_point: string | null; departs_at: string | null; driver_name: string | null; driver_phone: string | null; vehicle_number?: string | null; capacity: number; assigned: number; picked_up: number; left: number }[]
  pickups: { user_id: number | null; name: string; member_id: string | null; state: string | null; mobile: string | null; arriving_at: string | null; arrival_point: string | null; mode: string | null; reference: string | null; vehicle: string | null; pickup_by: string | null; pickup_by_mobile: string | null; note: string | null; assigned: boolean }[]
  updated_at: string
}

type Part = 'all' | 'states' | 'arrivals' | 'stays' | 'vehicles' | 'pickups' | 'delegates'

const TZ = 'Asia/Kolkata'
const dayFmt = new Intl.DateTimeFormat('en-IN', { weekday: 'short', day: 'numeric', month: 'short', timeZone: TZ })
const hourFmt = new Intl.DateTimeFormat('en-IN', { hour: 'numeric', timeZone: TZ })
const timeFmt = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit', timeZone: TZ })
const clock = new Intl.DateTimeFormat('en-IN', { hour: 'numeric', minute: '2-digit' })
const GENDER: Record<string, string> = { any: 'Anyone', male: 'Men', female: 'Women' }
const MODE: Record<string, string> = { train: 'Train', bus: 'Bus', flight: 'Flight', car: 'Car', own: 'Own vehicle', other: 'Other' }

/** The conference at a glance for the office, with every part downloadable as Excel. */
export default function EventDashboard({ id, title }: { id: number; title: string }) {
  const { data: d, error, reload } = useFetch<Dash>(`/admin/events/${id}/dashboard`)
  const [busy, setBusy] = useState<Part | ''>('')
  const [err, setErr] = useState<unknown>(null)
  const [day, setDay] = useState('')
  const [showAll, setShowAll] = useState(false)

  // Refresh every minute while the tab is open and visible.
  useEffect(() => {
    const t = setInterval(() => { if (document.visibilityState === 'visible') reload() }, 60000)
    return () => clearInterval(t)
  }, [reload])

  const days = useMemo(() => {
    const m = new Map<string, Dash['arrivals']>()
    for (const a of d?.arrivals ?? []) {
      const k = dayFmt.format(new Date(a.at))
      m.set(k, [...(m.get(k) ?? []), a])
    }
    return [...m.entries()]
  }, [d])
  const shownDay = days.find(([k]) => k === day) ?? days.reduce<[string, Dash['arrivals']] | undefined>((best, x) => (!best || sum(x[1]) > sum(best[1]) ? x : best), undefined)

  async function excel(part: Part) {
    setBusy(part); setErr(null)
    const slug = title.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'conference'
    try { await download(`/admin/events/${id}/dashboard/export?part=${part}`, `${slug}-${part === 'all' ? 'dashboard' : part}-${new Date().toISOString().slice(0, 10)}.xlsx`) }
    catch (x) { setErr(x) } finally { setBusy('') }
  }
  const xl = (part: Part, label = 'Excel') => (
    <button className="btn small" onClick={() => excel(part)} disabled={busy !== ''} aria-label={`Download ${part} as Excel`}>
      {busy === part ? 'Preparing…' : `⬇ ${label}`}
    </button>
  )

  if (error) return <ErrorBox error={error} />
  if (!d) return <Skeleton rows={6} />
  const s = d.summary
  const pickups = showAll ? d.pickups : d.pickups.slice(0, 50)

  return (
    <div className="dash">
      <div className="page-head">
        <div>
          <h3 style={{ margin: 0 }}>Conference dashboard</h3>
          <span className="muted" style={{ fontSize: 12 }}>Updated {clock.format(new Date(d.updated_at))} · refreshes every minute</span>
        </div>
        <div className="toolbar">
          {xl('delegates', 'All delegates')}
          <button className="btn primary small" onClick={() => excel('all')} disabled={busy !== ''}>{busy === 'all' ? 'Preparing…' : '⬇ Full report (Excel)'}</button>
        </div>
      </div>
      <ErrorBox error={err} />

      <div className="kpis six">
        <div className="kpi"><span>Confirmed delegates</span><b>{fmtNum(s.confirmed)}</b><small>{fmtNum(s.waitlisted)} waitlist · {fmtNum(s.pending)} to approve</small></div>
        <div className="kpi"><span>Arrived</span><b>{fmtNum(s.arrived)}</b><small>{s.confirmed ? `${Math.round((s.arrived / s.confirmed) * 100)}% of confirmed` : '–'}</small></div>
        <div className="kpi"><span>States</span><b>{fmtNum(s.states)}</b><small>Prants with delegates</small></div>
        <div className={`kpi ${s.beds && s.beds_free === 0 ? 'alert' : ''}`}><span>Free beds</span><b>{fmtNum(s.beds_free)}</b><small>of {fmtNum(s.beds)} · {fmtNum(Math.max(0, s.need_stay - s.stay_given))} still need a bed</small></div>
        <div className="kpi"><span>Vehicle seats left</span><b>{fmtNum(s.seats_left)}</b><small>of {fmtNum(s.seats)} seats</small></div>
        <div className={`kpi ${s.pickups_unassigned ? 'alert' : ''}`}><span>Pickups waiting</span><b>{fmtNum(s.pickups_waiting)}</b><small>{fmtNum(s.pickups_unassigned)} not arranged yet</small></div>
      </div>

      <div className="grid2">
        <section className="card">
          <div className="page-head"><h3>Delegates by state</h3>{xl('states')}</div>
          {d.by_state.length === 0 ? <p className="muted">No confirmed delegates yet.</p> : (
            <>
              <HBars rows={d.by_state.slice(0, 12).map((r) => ({ label: r.state, value: r.confirmed, hint: `${r.arrived} arrived · ${r.male} men · ${r.female} women` }))} />
              <div className="table-wrap" style={{ marginTop: 12, maxHeight: 340, overflowY: 'auto' }}>
                <table>
                  <thead><tr><th>State</th><th className="num">Confirmed</th><th className="num">Arrived</th><th className="num">Men</th><th className="num">Women</th><th className="num">Need stay</th><th className="num">Bed given</th><th className="num">Pickup</th></tr></thead>
                  <tbody>
                    {d.by_state.map((r) => (
                      <tr key={r.state}>
                        <td>{r.state}</td><td className="num"><b>{fmtNum(r.confirmed)}</b></td><td className="num">{fmtNum(r.arrived)}</td>
                        <td className="num">{fmtNum(r.male)}</td><td className="num">{fmtNum(r.female)}</td>
                        <td className="num">{fmtNum(r.need_stay)}</td>
                        <td className={`num ${r.stay_given < r.need_stay ? 'warn-text' : ''}`}>{fmtNum(r.stay_given)}</td>
                        <td className="num">{fmtNum(r.need_pickup)}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </>
          )}
        </section>

        <section className="card">
          <div className="page-head"><h3>Arrivals by hour</h3>{xl('arrivals')}</div>
          {!shownDay ? <p className="muted">No arrival times yet. They come from the delegate form.</p> : (
            <>
              {days.length > 1 && (
                <div className="chips" role="tablist" aria-label="Day">
                  {days.map(([k, rows]) => <button key={k} role="tab" aria-selected={shownDay[0] === k} className={`chip ${shownDay[0] === k ? 'on' : ''}`} onClick={() => setDay(k)}>{k} · {fmtNum(sum(rows))}</button>)}
                </div>
              )}
              <p className="muted" style={{ margin: '4px 0 8px', fontSize: 12.5 }}>
                {shownDay[0]}: {fmtNum(sum(shownDay[1]))} expected · {fmtNum(shownDay[1].reduce((a, r) => a + r.arrived, 0))} came in at the gate. Busiest hour: {busiest(shownDay[1])}.
              </p>
              <Columns unit="arriving" data={fillHours(shownDay[1]).map((r) => ({ label: hourFmt.format(new Date(r.at)), full: `${hourFmt.format(new Date(r.at))} (${fmtNum(r.arrived)} at the gate)`, value: r.expected }))} />
              <div className="grid2" style={{ marginTop: 14 }}>
                <div>
                  <h4 className="sub">Where they arrive</h4>
                  <HBars color="var(--series-2)" rows={d.arrival_points.slice(0, 8).map((p) => ({ label: p.point, value: p.count }))} />
                </div>
                <div>
                  <h4 className="sub">How they travel</h4>
                  <Split parts={d.modes.map((m, i) => ({ label: MODE[m.mode] ?? m.mode, value: m.count, color: `var(--series-${(i % 3) + 1})` }))} />
                </div>
              </div>
            </>
          )}
        </section>
      </div>

      <div className="grid2">
        <section className="card">
          <div className="page-head"><h3>Beds</h3>{xl('stays')}</div>
          {d.stays.length === 0 ? <p className="muted">No stay places yet. Add them under <b>Logistics</b>.</p> : (
            <div className="dash-list">
              {d.stays.map((st) => {
                const pct = st.beds ? Math.round((st.used / st.beds) * 100) : 0
                return (
                  <div key={st.id} className="dash-row">
                    <div><b>{st.name}</b><small className="muted"> · {GENDER[st.for_gender] ?? st.for_gender} · {st.rooms} rooms</small></div>
                    <div className="meter" aria-label={`${pct}% taken`}><i style={{ width: `${pct}%` }} className={pct >= 100 ? 'full' : pct >= 85 ? 'near' : ''} /></div>
                    <small><b>{fmtNum(st.free)}</b> free of {fmtNum(st.beds)} · {fmtNum(st.checked_in)} checked in</small>
                  </div>
                )
              })}
            </div>
          )}
        </section>

        <section className="card">
          <div className="page-head"><h3>Vehicles</h3>{xl('vehicles')}</div>
          {d.vehicles.length === 0 ? <p className="muted">No vehicles yet. Add them under <b>Logistics</b>.</p> : (
            <div className="dash-list">
              {d.vehicles.map((v) => {
                const pct = v.capacity ? Math.round((v.assigned / v.capacity) * 100) : 0
                return (
                  <div key={v.id} className="dash-row">
                    <div><b>{v.name}</b><small className="muted">{v.pickup_point ? ` · ${v.pickup_point}` : ''}{v.departs_at ? ` · leaves ${timeFmt.format(new Date(v.departs_at))}` : ''}{v.vehicle_number ? ` · ${v.vehicle_number}` : ''}{v.driver_name ? ` · in charge ${v.driver_name}` : ''}</small></div>
                    <div className="meter" aria-label={`${pct}% of seats assigned`}><i style={{ width: `${Math.min(100, pct)}%` }} className={pct >= 100 ? 'full' : pct >= 85 ? 'near' : ''} /></div>
                    <small><b>{fmtNum(v.left)}</b> seats left of {fmtNum(v.capacity)} · {fmtNum(v.picked_up)} picked up <button type="button" className="btn small danger" style={{ marginLeft: 8 }} aria-label={`Delete ${v.name}`} onClick={async () => {
                      if (!window.confirm(v.assigned > 0 ? `Delete ${v.name}? Its ${v.assigned} ${v.assigned === 1 ? 'passenger goes' : 'passengers go'} back to "No vehicle yet".` : `Delete ${v.name}?`)) return
                      try { await api.del(`/admin/events/${id}/vehicles/${v.id}`); reload() } catch (e) { window.alert(e instanceof Error ? e.message : 'Could not delete the vehicle.') }
                    }}>Delete</button></small>
                  </div>
                )
              })}
            </div>
          )}
        </section>
      </div>

      <section className="card">
        <div className="page-head">
          <div><h3 style={{ margin: 0 }}>Pickups still waiting</h3><span className="muted" style={{ fontSize: 12.5 }}>Asked for a pickup and not picked up yet, soonest first. Open a name to arrange the vehicle and volunteer.</span></div>
          {xl('pickups')}
        </div>
        {d.pickups.length === 0 ? <p className="muted">No one is waiting for a pickup.</p> : (
          <div className="table-wrap">
            <table>
              <thead><tr><th>Name</th><th>State</th><th>Arriving</th><th>Where</th><th>Travel</th><th>Pickup</th></tr></thead>
              <tbody>
                {pickups.map((p, i) => (
                  <tr key={p.user_id ?? `x${i}`}>
                    <td>{p.user_id ? <Link to={`/people/${p.user_id}#conference`}>{p.name}</Link> : p.name}{p.mobile && <div className="muted" style={{ fontSize: 12 }}><a href={`tel:${p.mobile}`}>{p.mobile}</a></div>}</td>
                    <td>{p.state ?? '–'}</td>
                    <td style={{ whiteSpace: 'nowrap' }}>{p.arriving_at ? timeFmt.format(new Date(p.arriving_at)) : '–'}</td>
                    <td>{p.arrival_point ?? '–'}</td>
                    <td>{p.mode ? (MODE[p.mode] ?? p.mode) : '–'}{p.reference ? ` ${p.reference}` : ''}</td>
                    <td>{p.assigned
                      ? <span className="pill ok">{[p.vehicle, p.pickup_by].filter(Boolean).join(' · ')}</span>
                      : <span className="pill warn">Not arranged</span>}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            {d.pickups.length > 50 && !showAll && <div style={{ marginTop: 10 }}><button className="btn small" onClick={() => setShowAll(true)}>Show all {fmtNum(d.pickups.length)}</button></div>}
          </div>
        )}
      </section>
    </div>
  )
}

function sum(rows: { expected: number }[]) { return rows.reduce((a, r) => a + r.expected, 0) }

function busiest(rows: Dash['arrivals']) {
  const top = rows.reduce<Dash['arrivals'][number] | null>((b, r) => (!b || r.expected > b.expected ? r : b), null)
  return top && top.expected ? `${hourFmt.format(new Date(top.at))} (${fmtNum(top.expected)})` : '–'
}

/** Fill the empty hours between the first and last arrival, so the chart shows gaps honestly. */
function fillHours(rows: Dash['arrivals']) {
  if (rows.length < 2) return rows
  const byTime = new Map(rows.map((r) => [new Date(r.at).getTime(), r]))
  const start = Math.min(...byTime.keys()), end = Math.max(...byTime.keys())
  const out: Dash['arrivals'] = []
  for (let t = start; t <= end; t += 3600000) out.push(byTime.get(t) ?? { at: new Date(t).toISOString(), expected: 0, arrived: 0 })
  return out
}
