import { motion } from 'framer-motion'
import { useEffect, useState } from 'react'
import { api } from '../api'

export function BookmarkIcon({ size = 18, filled = false }: { size?: number; filled?: boolean }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill={filled ? 'currentColor' : 'none'} stroke="currentColor" strokeWidth="2" strokeLinejoin="round" aria-hidden="true">
      <path d="M6 3.5h12a1 1 0 011 1V21l-7-4.5L5 21V4.5a1 1 0 011-1z" />
    </svg>
  )
}

/** Save a post to my private Saved list (shown on my profile). */
export function SaveButton({ id, saved, onToast }: { id: number; saved?: boolean; onToast?: (t: string) => void }) {
  const [on, setOn] = useState(!!saved)
  const [busy, setBusy] = useState(false)
  useEffect(() => setOn(!!saved), [saved, id])
  async function toggle(e: React.MouseEvent) {
    e.stopPropagation()
    if (busy) return
    setBusy(true)
    setOn(!on)
    try {
      const r = await api.post<{ saved: boolean }>(`/posts/${id}/save`)
      setOn(r.data.saved)
      onToast?.(r.data.saved ? 'Saved to your profile.' : 'Removed from saved.')
    } catch {
      setOn(on)
    } finally { setBusy(false) }
  }
  return (
    <motion.button type="button" className={`save-btn ${on ? 'on-save' : ''}`} onClick={toggle} whileTap={{ scale: 1.3 }} aria-pressed={on} aria-label={on ? 'Unsave' : 'Save'} title={on ? 'Unsave' : 'Save'}>
      <BookmarkIcon filled={on} />
    </motion.button>
  )
}
