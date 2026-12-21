import { motion } from 'framer-motion'
import { QRCodeCanvas } from 'qrcode.react'
import { useRef, useState } from 'react'
import { Avatar, Icon, Tick } from './ui'

/**
 * A member's QR code, like WhatsApp: scanning it with a phone camera opens their profile – in the
 * ABVP Connect app when it is installed, otherwise on abvpconnect.org.
 */
export default function ProfileQr({ url, name, handle, photo, verified, onClose }: { url: string; name: string; handle: string | null; photo: string | null; verified: boolean; onClose: () => void }) {
  const box = useRef<HTMLDivElement>(null)
  const [msg, setMsg] = useState('')
  function save() {
    const c = box.current?.querySelector('canvas')
    if (!c) return
    const a = document.createElement('a')
    a.href = c.toDataURL('image/png')
    a.download = `${(handle || name).replace(/[^\w.-]+/g, '-')}-abvp-connect-qr.png`
    a.click()
  }
  async function share() {
    try {
      if (navigator.share) { await navigator.share({ title: name, url }); return }
      await navigator.clipboard.writeText(url); setMsg('Link copied')
    } catch { /* cancelled */ }
  }
  return (
    <motion.div className="scrim" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }} onClick={onClose}>
      <motion.div className="modal qr-card" role="dialog" aria-modal="true" aria-label={`QR code for ${name}`} onClick={(e) => e.stopPropagation()}
        initial={{ y: 30, opacity: 0, scale: .98 }} animate={{ y: 0, opacity: 1, scale: 1 }} exit={{ y: 30, opacity: 0 }}>
        <button className="icon-btn sm" style={{ position: 'absolute', right: 14, top: 14 }} onClick={onClose} aria-label="Close"><Icon name="close" size={18} /></button>
        <div className="qr-who">
          <Avatar name={name} src={photo} size={56} />
          <div><b translate="no">{name}{verified && <Tick size={16} />}</b>{handle && <span className="muted qr-handle" translate="no">@{handle}</span>}</div>
        </div>
        <div className="qr-code" ref={box}>
          <QRCodeCanvas value={url} size={600} level="Q" marginSize={2} imageSettings={{ src: '/abvp-emblem-r.png?v=3', height: 120, width: 120, excavate: true }} style={{ width: '100%', height: 'auto' }} />
        </div>
        <p className="muted qr-hint">Scan with a phone camera or the ABVP Connect app to open this profile.</p>
        <div className="qr-actions">
          <button className="btn" onClick={share}><Icon name="send" size={16} /> Share</button>
          <button className="btn primary" onClick={save}>⬇ Save QR</button>
        </div>
        {msg && <p className="muted" role="status" style={{ textAlign: 'center', margin: 0 }}>{msg}</p>}
      </motion.div>
    </motion.div>
  )
}
