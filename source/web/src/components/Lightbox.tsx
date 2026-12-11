import { AnimatePresence, motion } from 'framer-motion'
import { useCallback, useEffect, useState } from 'react'
import { Icon } from './ui'
import { watermark } from '../watermark'

/**
 * Full-screen photo viewer: swipe or drag left and right (or use the arrow keys and buttons) to
 * move through the album, and Download to save the photo.
 */
export default function Lightbox({ photos, start, title, onClose }: { photos: string[]; start: number; title?: string; onClose: () => void }) {
  const [[i, dir], setI] = useState<[number, number]>([start, 0])
  const [saving, setSaving] = useState(false)
  const n = photos.length
  const go = useCallback((d: number) => setI(([c]) => [(c + d + n) % n, d]), [n])

  useEffect(() => {
    const k = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
      else if (e.key === 'ArrowRight') go(1)
      else if (e.key === 'ArrowLeft') go(-1)
    }
    window.addEventListener('keydown', k)
    document.body.style.overflow = 'hidden'
    return () => { window.removeEventListener('keydown', k); document.body.style.overflow = '' }
  }, [go, onClose])

  async function download() {
    const url = photos[i]
    const name = `${(title || 'abvp-photo').replace(/[^\w-]+/g, '-').toLowerCase()}-${i + 1}`
    setSaving(true)
    try {
      const r = await fetch(url)
      if (!r.ok) throw new Error()
      // Saved copies carry www.abvpconnect.org in the corner.
      const blob = await watermark(await r.blob())
      const ext = (blob.type.split('/')[1] || 'jpg').replace('jpeg', 'jpg')
      const a = document.createElement('a')
      a.href = URL.createObjectURL(blob)
      a.download = `${name}.${ext}`
      document.body.appendChild(a)
      a.click()
      a.remove()
      setTimeout(() => URL.revokeObjectURL(a.href), 2000)
    } catch {
      // The file server did not allow a direct save: open the photo so it can be saved from there.
      window.open(url, '_blank', 'noopener')
    } finally { setSaving(false) }
  }

  return (
    <motion.div className="gal-light" onMouseDown={(e) => { if (e.target === e.currentTarget) onClose() }} initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} role="dialog" aria-label="Photo">
      <div className="gal-bar">
        <span>{i + 1} / {n}</span>
        <div style={{ display: 'flex', gap: 8 }}>
          <button className="btn sm" onClick={download} disabled={saving} style={{ background: '#fff', color: 'var(--ink)' }}><Icon name="download" size={16} /> {saving ? 'Saving…' : 'Download'}</button>
          <button className="icon-btn gal-close" aria-label="Close" title="Close (Esc)" onClick={onClose}><Icon name="close" /></button>
        </div>
      </div>
      <AnimatePresence initial={false} custom={dir} mode="popLayout">
        <motion.img
          key={i} src={photos[i]} alt="" draggable={false} custom={dir}
          initial={{ x: dir * 120, opacity: 0 }} animate={{ x: 0, opacity: 1 }} exit={{ x: dir * -120, opacity: 0 }}
          transition={{ type: 'spring', stiffness: 300, damping: 32 }}
          drag={n > 1 ? 'x' : false} dragConstraints={{ left: 0, right: 0 }} dragElastic={0.7}
          onDragEnd={(_, info) => {
            if (info.offset.x < -60 || info.velocity.x < -400) go(1)
            else if (info.offset.x > 60 || info.velocity.x > 400) go(-1)
          }}
        />
      </AnimatePresence>
      {n > 1 && <>
        <button className="gal-nav prev" aria-label="Previous photo" onClick={() => go(-1)}><Icon name="back" /></button>
        <button className="gal-nav next" aria-label="Next photo" onClick={() => go(1)}><Icon name="arrow" /></button>
      </>}
    </motion.div>
  )
}
