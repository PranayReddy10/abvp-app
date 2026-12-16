import type { Socials } from '../types'

const IG = <svg viewBox="0 0 24 24" width="15" height="15" aria-hidden="true"><rect x="3" y="3" width="18" height="18" rx="5" fill="none" stroke="currentColor" strokeWidth="2" /><circle cx="12" cy="12" r="4" fill="none" stroke="currentColor" strokeWidth="2" /><circle cx="17.3" cy="6.7" r="1.3" fill="currentColor" /></svg>
const FB = <svg viewBox="0 0 24 24" width="15" height="15" aria-hidden="true"><path fill="currentColor" d="M14 8h3V4h-3c-2.8 0-4.5 1.8-4.5 4.6V11H7v4h2.5v6h4v-6h3l.5-4h-3.5V9c0-.6.4-1 1-1z" /></svg>

/** Instagram and Facebook buttons, shown only for what the member added. `compact`: icons only, for lists. */
export default function SocialLinks({ s, compact = false }: { s?: Socials | null; compact?: boolean }) {
  if (!s?.instagram && !s?.facebook) return null
  return (
    <span className={`social-links ${compact ? 'compact' : ''}`} onClick={(e) => e.stopPropagation()}>
      {s.instagram && <a className="soc ig" href={s.instagram.url} target="_blank" rel="noreferrer" title={`Instagram: @${s.instagram.handle}`}>{IG}{!compact && <span>@{s.instagram.handle}</span>}</a>}
      {s.facebook && <a className="soc fb" href={s.facebook.url} target="_blank" rel="noreferrer" title={`Facebook: ${s.facebook.handle}`}>{FB}{!compact && <span>{s.facebook.handle}</span>}</a>}
    </span>
  )
}
