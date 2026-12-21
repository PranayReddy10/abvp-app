/**
 * Downloaded photos get a small "www.abvpconnect.org" mark in the bottom-right corner, with the
 * ABVP emblem, on a soft dark pill so it reads on light and dark photos. Viewing on the site stays clean.
 * If the photo cannot be drawn (very old browser), the original is saved instead.
 */
export const WATERMARK_TEXT = 'www.abvpconnect.org'
const MAX = 2560 // keep files a sensible size

let emblem: Promise<HTMLImageElement | null> | null = null
function loadEmblem() {
  emblem ??= new Promise((resolve) => {
    const img = new Image()
    img.onload = () => resolve(img)
    img.onerror = () => resolve(null)
    img.src = '/abvp-emblem-r.png?v=3'
  })
  return emblem
}

export async function watermark(blob: Blob): Promise<Blob> {
  try {
    const bmp = await createImageBitmap(blob)
    const scale = Math.min(1, MAX / Math.max(bmp.width, bmp.height))
    const w = Math.round(bmp.width * scale), h = Math.round(bmp.height * scale)
    const c = document.createElement('canvas')
    c.width = w; c.height = h
    const g = c.getContext('2d')
    if (!g) return blob
    g.drawImage(bmp, 0, 0, w, h)

    // Size follows the photo: about 2.4% of the shorter side, never tiny.
    const fs = Math.max(10, Math.round(Math.min(w, h) * 0.02)) // small: about 2% of the photo
    const pad = Math.round(fs * 0.5), gap = Math.round(fs * 0.35), margin = Math.round(fs * 0.9)
    g.font = `700 ${fs}px "Plus Jakarta Sans", system-ui, -apple-system, "Segoe UI", sans-serif`
    const tw = g.measureText(WATERMARK_TEXT).width
    const icon = await loadEmblem()
    const iw = icon ? Math.round(fs * 1.35) : 0
    const bw = pad * 2 + iw + (icon ? gap : 0) + tw, bh = Math.round(fs * 1.35) + pad
    const x = w - margin - bw, y = h - margin - bh

    g.save()
    g.fillStyle = 'rgba(0,0,0,0.42)'
    g.beginPath()
    if (g.roundRect) g.roundRect(x, y, bw, bh, bh / 2); else g.rect(x, y, bw, bh)
    g.fill()
    if (icon) {
      g.beginPath(); g.arc(x + pad + iw / 2, y + bh / 2, iw / 2, 0, Math.PI * 2); g.fillStyle = '#fff'; g.fill()
      g.drawImage(icon, x + pad, y + (bh - iw) / 2, iw, iw)
    }
    g.fillStyle = 'rgba(255,255,255,0.95)'
    g.textBaseline = 'middle'
    g.shadowColor = 'rgba(0,0,0,0.35)'; g.shadowBlur = Math.round(fs * 0.15)
    g.fillText(WATERMARK_TEXT, x + pad + iw + (icon ? gap : 0), y + bh / 2 + fs * 0.04)
    g.restore()

    return await new Promise<Blob>((resolve) => c.toBlob((b) => resolve(b ?? blob), 'image/jpeg', 0.92))
  } catch {
    return blob
  }
}
