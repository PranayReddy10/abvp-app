import { motion } from 'framer-motion'
import { useMemo } from 'react'
import type { GuideItem } from '../types'
import { Icon } from './ui'

const year = (i: GuideItem) => Number(i.region?.match(/\d{3,4}/)?.[0] ?? 9999)

/**
 * The exhibition as a story: our journey on a timeline, a tribute wall for the karyakartas who
 * gave their lives, then the stalls and displays in the hall.
 */
export default function Exhibition({ items, onOpen }: { items: GuideItem[]; onOpen: (i: GuideItem) => void }) {
  const { timeline, martyrs, showcase } = useMemo(() => ({
    timeline: items.filter((i) => i.variant === 'timeline').sort((a, b) => year(a) - year(b)),
    martyrs: items.filter((i) => i.variant === 'martyr'),
    showcase: items.filter((i) => !i.variant || i.variant === 'showcase'),
  }), [items])

  if (items.length === 0) {
    return (
      <div className="tp-empty">
        <span>🖼</span>
        <h3>The exhibition opens soon</h3>
        <p className="muted">Our history, the karyakartas who gave their lives, and the stalls in the hall will be shown here.</p>
      </div>
    )
  }
  const parts = [
    timeline.length > 0 && { id: 'ex-timeline', label: `📜 Our journey · ${timeline.length}` },
    martyrs.length > 0 && { id: 'ex-martyrs', label: `🪔 Amar balidani · ${martyrs.length}` },
    showcase.length > 0 && { id: 'ex-showcase', label: `🖼 Showcase · ${showcase.length}` },
  ].filter(Boolean) as { id: string; label: string }[]

  return (
    <div className="ex">
      {parts.length > 1 && (
        <nav className="chips ex-jump" aria-label="Exhibition sections">
          {parts.map((p) => <a key={p.id} href={`#${p.id}`} className="chip-btn" onClick={(e) => { e.preventDefault(); document.getElementById(p.id)?.scrollIntoView({ behavior: 'smooth', block: 'start' }) }}>{p.label}</a>)}
        </nav>
      )}

      {timeline.length > 0 && (
        <section id="ex-timeline" className="ex-sec">
          <header className="ex-head">
            <small>इतिहास · OUR JOURNEY</small>
            <h2>From {timeline[0].region} to today</h2>
          </header>
          <ol className="ex-line">
            {timeline.map((it, i) => (
              <motion.li key={it.id} className={i % 2 ? 'r' : 'l'} initial={{ opacity: 0, y: 24 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true, margin: '-60px' }} transition={{ duration: .5 }}>
                <span className="ex-dot" aria-hidden />
                <button className="ex-card" onClick={() => onOpen(it)}>
                  <span className="ex-year">{it.region}</span>
                  {it.photo_urls[0] && <img src={it.photo_urls[0]} alt="" loading="lazy" />}
                  <span className="ex-text">
                    <b>{it.title}</b>
                    {it.subtitle && <span className="ex-sub">{it.subtitle}</span>}
                    {it.description && <span className="ex-desc">{it.description}</span>}
                    <span className="ex-more">Read more <Icon name="arrow" size={15} /></span>
                  </span>
                </button>
              </motion.li>
            ))}
          </ol>
        </section>
      )}

      {martyrs.length > 0 && (
        <section id="ex-martyrs" className="ex-sec ex-tribute">
          <header className="ex-head">
            <small>अमर बलिदानी · THEY GAVE THEIR LIVES</small>
            <h2>We remember</h2>
            <p>Karyakartas who gave everything for the nation and for students. Their sacrifice lights our path.</p>
          </header>
          <div className="ex-wall">
            {martyrs.map((it, i) => (
              <motion.button key={it.id} className="ex-martyr" onClick={() => onOpen(it)} initial={{ opacity: 0, y: 18 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true }} transition={{ delay: Math.min(i, 8) * .06 }}>
                <span className="ex-portrait">
                  {it.photo_urls[0] ? <img src={it.photo_urls[0]} alt="" loading="lazy" /> : <span className="ex-noface">{it.title.trim()[0]}</span>}
                  <span className="ex-flame" aria-hidden>🪔</span>
                </span>
                <b>{it.title}</b>
                {it.region && <span className="ex-life">{it.region}</span>}
                {it.subtitle && <span className="ex-sub">{it.subtitle}</span>}
              </motion.button>
            ))}
          </div>
        </section>
      )}

      {showcase.length > 0 && (
        <section id="ex-showcase" className="ex-sec">
          <header className="ex-head">
            <small>प्रदर्शनी · IN THE HALL</small>
            <h2>Showcase</h2>
          </header>
          <div className="ex-show">
            {showcase.map((it, i) => (
              <motion.button key={it.id} className="ex-stall" onClick={() => onOpen(it)} initial={{ opacity: 0, y: 18 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true }} transition={{ delay: Math.min(i, 8) * .05 }} whileHover={{ y: -4 }}>
                <span className="ex-stall-img">
                  {it.photo_urls[0] ? <img src={it.photo_urls[0]} alt="" loading="lazy" /> : <Icon name="image" size={40} />}
                  {it.photo_urls.length > 1 && <span className="tp-count">📷 {it.photo_urls.length}</span>}
                </span>
                <span className="ex-text">
                  {it.location && <span className="ex-where"><Icon name="pin" size={14} /> {it.location}</span>}
                  <b>{it.title}</b>
                  {it.subtitle && <span className="ex-sub">{it.subtitle}</span>}
                </span>
              </motion.button>
            ))}
          </div>
        </section>
      )}
    </div>
  )
}
