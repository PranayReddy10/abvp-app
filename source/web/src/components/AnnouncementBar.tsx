import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { getAnnouncement, onAnnouncement, type Announcement } from '../analytics'

const KEY = 'abvp.ann.closed'
const closedId = () => { try { return localStorage.getItem(KEY) } catch { return null } }

/** The admin's pinned message, e.g. "Bus 4 leaves at 6 pm from Gate 2". Closing it hides it until the message changes. */
export default function AnnouncementBar() {
  const [a, setA] = useState<Announcement | null>(getAnnouncement())
  const [closed, setClosed] = useState(closedId())
  const bar = useRef<HTMLDivElement>(null)
  useEffect(() => onAnnouncement(setA), [])
  const show = !!a && closed !== a.id
  // The fixed top bar and the page move down by the banner's height.
  useEffect(() => {
    const root = document.documentElement
    if (!show || !bar.current) { root.style.removeProperty('--ann-h'); return }
    const el = bar.current
    const set = () => root.style.setProperty('--ann-h', `${el.offsetHeight}px`)
    set()
    const ro = new ResizeObserver(set)
    ro.observe(el)
    return () => { ro.disconnect(); root.style.removeProperty('--ann-h') }
  }, [show, a?.text])
  if (!a || !show) return null
  const close = () => { try { localStorage.setItem(KEY, a.id) } catch { /* private window */ } setClosed(a.id) }
  const label = a.link_label || 'Open'
  return (
    <div ref={bar} className={`ann-bar ${a.level}`} role="status">
      <span className="ann-ic" aria-hidden>{a.level === 'urgent' ? '⚠️' : a.level === 'good' ? '✅' : '📢'}</span>
      <p translate="no">{a.text}</p>
      {a.link && (a.link.startsWith('/') ? <Link to={a.link} className="ann-go">{label} ›</Link> : <a href={a.link} className="ann-go" target="_blank" rel="noopener noreferrer">{label} ›</a>)}
      <button className="ann-x" onClick={close} aria-label="Close">×</button>
    </div>
  )
}
