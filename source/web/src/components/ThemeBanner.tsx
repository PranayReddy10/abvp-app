import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { getTheme, onTheme, type Theme } from '../analytics'

const safeColor = (c: string, d: string) => (/^#[0-9a-f]{6}$/i.test(c) ? c : d)

/** The festive banner admins switch on for the conference or a festival. */
export default function ThemeBanner({ className = '', wrap }: { className?: string; wrap?: string }) {
  const [t, setT] = useState<Theme | null>(getTheme())
  useEffect(() => onTheme(setT), [])
  if (!t) return null
  const internal = t.link?.startsWith('/')
  const button = t.link && (internal
    ? <Link to={t.link} className="theme-btn">{t.link_label || 'Open'} →</Link>
    : <a href={t.link} className="theme-btn" target="_blank" rel="noreferrer noopener">{t.link_label || 'Open'} →</a>)
  const banner = (
    <section className={`theme-banner ${className}`} style={{ background: `linear-gradient(180deg, ${safeColor(t.top, '#7a1f0e')}, ${safeColor(t.bottom, '#d9480f')})` }}>
      <img src={t.image_url} alt={t.title} />
      <div className="theme-text">
        <div>
          <h2>{t.title}</h2>
          {t.subtitle && <p>{t.subtitle}</p>}
        </div>
        {button}
      </div>
    </section>
  )
  return wrap ? <div className={wrap}>{banner}</div> : banner
}
