import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { fmtTime } from './ui'

export interface NowSession { id: number; title: string; subtitle: string | null; location: string | null; starts_at: string; ends_at: string | null }
export interface ConfNow { phase: 'before' | 'live' | 'over'; day: number | null; days: number; now: NowSession[]; next: NowSession | null }

/** GET /events/{id}/now, checked again every minute: before, live (which day, now and next) or over. */
// eslint-disable-next-line react-refresh/only-export-components
export function useConferenceNow(eventId: number | undefined, startsAt?: string, endsAt?: string) {
  const [data, setData] = useState<ConfNow | null>(null)
  useEffect(() => {
    if (!eventId) return
    let on = true
    const load = () => api.get<ConfNow>(`/events/${eventId}/now`).then((d) => { if (on) setData(d.data) }).catch(() => {})
    load()
    const t = setInterval(load, 60_000)
    return () => { on = false; clearInterval(t) }
  }, [eventId])
  // Until the answer comes: work it out from the dates.
  const t = Date.now()
  const phase = data?.phase ?? (endsAt && t >= new Date(endsAt).getTime() ? 'over' : startsAt && t >= new Date(startsAt).getTime() ? 'live' : 'before')
  return { phase, data }
}

/** In place of the timer once the conference is on: "Day 2 of 3", the session now and the next one. After it ends, a thank-you. */
export function ConferenceNow({ eventId, data, phase }: { eventId: number; data: ConfNow | null; phase: string }) {
  if (phase === 'over') return <div className="conf-now"><b className="conf-now-head">🙏 Thank you for being part of it.</b></div>
  const now = data?.now ?? []
  const next = data?.next
  return (
    <div className="conf-now">
      <b className="conf-now-head"><span className="live-dot" /> {data?.day ? `Day ${data.day} of ${data.days} · ` : ''}Happening now</b>
      {now.map((s) => <Slot key={s.id} eventId={eventId} s={s} label="Now" />)}
      {next && <Slot eventId={eventId} s={next} label={`Next · ${sameDay(next.starts_at) ? fmtTime(next.starts_at) : `${dayName(next.starts_at)}, ${fmtTime(next.starts_at)}`}`} />}
    </div>
  )
}

function Slot({ eventId, s, label }: { eventId: number; s: NowSession; label: string }) {
  return (
    <Link to={`/guide/${eventId}/session`} className="conf-slot">
      <small>{label}</small>
      <b>{s.title}</b>
      <span>{[s.location, label === 'Now' && s.ends_at ? `till ${fmtTime(s.ends_at)}` : null].filter(Boolean).join(' · ')}</span>
    </Link>
  )
}

const ist = (d: Date | string) => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kolkata' }).format(new Date(d))
const sameDay = (iso: string) => ist(iso) === ist(new Date())
const dayName = (iso: string) => new Intl.DateTimeFormat('en-IN', { timeZone: 'Asia/Kolkata', weekday: 'short' }).format(new Date(iso))
