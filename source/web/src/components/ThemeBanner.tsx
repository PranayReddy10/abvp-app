import { useEffect, useState, type CSSProperties } from 'react'
import { Link } from 'react-router-dom'
import { getTheme, onTheme, type Theme } from '../analytics'

const safeColor = (c: string | null | undefined, d: string) => (c && /^#[0-9a-f]{6}$/i.test(c) ? c : d)

/** The occasion theme from Admin → Settings (conference or festival), or null. */
export function useSiteTheme(): Theme | null {
  const [t, setT] = useState<Theme | null>(getTheme())
  useEffect(() => onTheme(setT), [])
  return t
}

/** Colours for the home hero while a theme is on. */
export function themeHeroStyle(t: Theme | null): CSSProperties | undefined {
  if (!t) return undefined
  return { background: `linear-gradient(180deg, ${safeColor(t.top, '#7a1f0e')} 0%, ${safeColor(t.bottom, '#d9480f')} 100%)` }
}

/** Garland along the top and the skyline along the bottom of the hero. */
export function ThemeArt({ t }: { t: Theme }) {
  const ground = t.ground ? safeColor(t.ground, '#3a1206') : null
  return (
    <div className="theme-art" aria-hidden="true">
      {t.garland_url && /^https:\/\//.test(t.garland_url) && <div className="theme-garland" style={{ backgroundImage: `url("${t.garland_url}")` }} />}
      <div className="theme-skyline">
        <img src={t.image_url} alt="" />
        {ground && <div className="theme-ground" style={{ background: ground }} />}
      </div>
    </div>
  )
}

/** The festive line above the headline, e.g. "✦ Swagatam to Bhagyanagar ✦". */
export function ThemeLine({ t }: { t: Theme }) {
  if (!t.title) return null
  const text = <>✦ {t.title} ✦</>
  if (!t.link) return <div className="theme-line">{text}</div>
  return t.link.startsWith('/')
    ? <Link to={t.link} className="theme-line">{text}</Link>
    : <a href={t.link} className="theme-line" target="_blank" rel="noreferrer noopener">{text}</a>
}
