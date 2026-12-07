import { motion } from 'framer-motion'
import { useMemo, useState } from 'react'
import type { GuideItem } from '../types'
import { Icon } from './ui'

/**
 * Tourist places: a big photo card for the nearest place, then a grid of photo cards. Filter by
 * kind of place (the tags), sort nearest first or A–Z, and get directions straight from a card.
 */
export default function TouristPlaces({ items, onOpen }: { items: GuideItem[]; onOpen: (i: GuideItem) => void }) {
  const [tag, setTag] = useState<string | null>(null)
  const [sort, setSort] = useState<'near' | 'az'>('near')
  const tags = useMemo(() => [...new Set(items.flatMap((i) => i.tags))], [items])
  const list = useMemo(() => {
    const l = tag ? items.filter((i) => i.tags.includes(tag)) : items
    return [...l].sort((a, b) => (sort === 'az' ? a.title.localeCompare(b.title) : (a.distance_km ?? 1e9) - (b.distance_km ?? 1e9)))
  }, [items, tag, sort])

  if (items.length === 0) {
    return (
      <div className="tp-empty">
        <span>🛕</span>
        <h3>Places to visit are coming soon</h3>
        <p className="muted">Temples, heritage sites and markets near the venue will be listed here with directions.</p>
      </div>
    )
  }
  const [first, ...rest] = list

  return (
    <div className="tp">
      <div className="tp-tools">
        <div className="chips">
          <button className={`chip-btn ${!tag ? 'on' : ''}`} onClick={() => setTag(null)}>All · {items.length}</button>
          {tags.map((t) => <button key={t} className={`chip-btn ${tag === t ? 'on' : ''}`} onClick={() => setTag(t)}>{t}</button>)}
        </div>
        <div className="tp-sort" role="radiogroup" aria-label="Sort">
          <button role="radio" aria-checked={sort === 'near'} className={sort === 'near' ? 'on' : ''} onClick={() => setSort('near')}>Nearest first</button>
          <button role="radio" aria-checked={sort === 'az'} className={sort === 'az' ? 'on' : ''} onClick={() => setSort('az')}>A–Z</button>
        </div>
      </div>

      {first && <Card item={first} onOpen={() => onOpen(first)} hero />}
      {rest.length > 0 && (
        <div className="tp-grid">
          {rest.map((it, i) => <Card key={it.id} item={it} i={i} onOpen={() => onOpen(it)} />)}
        </div>
      )}
    </div>
  )
}

function Card({ item, onOpen, hero = false, i = 0 }: { item: GuideItem; onOpen: () => void; hero?: boolean; i?: number }) {
  const km = item.distance_km
  return (
    <motion.article className={`tp-card ${hero ? 'hero' : ''}`} onClick={onOpen} tabIndex={0} onKeyDown={(e) => { if (e.key === 'Enter') onOpen() }}
      initial={{ opacity: 0, y: 18 }} whileInView={{ opacity: 1, y: 0 }} viewport={{ once: true }} transition={{ delay: Math.min(i, 8) * .05 }} whileHover={{ y: -5 }}>
      <div className="tp-photo">
        {item.photo_urls[0] ? <img src={item.photo_urls[0]} alt="" loading="lazy" /> : <div className="tp-ph"><Icon name="temple" size={hero ? 64 : 44} /></div>}
        <div className="tp-shade" />
        {km !== null && <span className="tp-km"><Icon name="route" size={14} /> {km} km</span>}
        {item.photo_urls.length > 1 && <span className="tp-count">📷 {item.photo_urls.length}</span>}
        <div className="tp-title">
          {hero && <small>{km !== null ? 'NEAREST TO THE VENUE' : 'PLACE TO VISIT'}</small>}
          <h3>{item.title}</h3>
          {item.subtitle && <p>{item.subtitle}</p>}
        </div>
      </div>
      <div className="tp-body">
        <div className="tp-facts">
          {item.travel_time && <span><Icon name="clock" size={15} /> {item.travel_time} away</span>}
          {item.timings && <span><Icon name="calendar" size={15} /> {item.timings}</span>}
          {item.landmark && <span><Icon name="ticket" size={15} /> {item.landmark}</span>}
        </div>
        {hero && item.description && <p className="tp-desc">{item.description}</p>}
        {item.tags.length > 0 && <div className="tp-tags">{item.tags.slice(0, 4).map((t) => <span key={t}>{t}</span>)}</div>}
        <div className="tp-actions">
          {item.directions_url && <a className="btn primary sm" href={item.directions_url} target="_blank" rel="noreferrer" onClick={(e) => e.stopPropagation()}><Icon name="route" size={16} /> Directions</a>}
          <button className="btn sm" onClick={(e) => { e.stopPropagation(); onOpen() }}>Details <Icon name="arrow" size={16} /></button>
        </div>
      </div>
    </motion.article>
  )
}
