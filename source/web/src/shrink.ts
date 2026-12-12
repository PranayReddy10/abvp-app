/**
 * Photos are made smaller in the browser before upload, like the app does: at most 2000 px on the
 * longest side, JPEG quality 0.82. A 4–6 MB camera photo becomes about 0.3–0.7 MB. Small photos,
 * GIFs and anything the browser cannot read go up unchanged.
 */
const MAX = 2000
const QUALITY = 0.82

export async function shrinkImage(file: File): Promise<File> {
  if (!/^image\/(jpeg|png|webp|heic|heif)$/i.test(file.type)) return file
  try {
    // Browsers apply the camera's rotation here, so the photo comes out the right way up.
    const bmp = await createImageBitmap(file)
    const scale = Math.min(1, MAX / Math.max(bmp.width, bmp.height))
    if (scale === 1 && file.size <= 700 * 1024) { bmp.close(); return file }
    const w = Math.round(bmp.width * scale), h = Math.round(bmp.height * scale)
    const c = document.createElement('canvas')
    c.width = w; c.height = h
    const g = c.getContext('2d')!
    g.fillStyle = '#fff' // transparent PNGs on white
    g.fillRect(0, 0, w, h)
    g.imageSmoothingQuality = 'high'
    g.drawImage(bmp, 0, 0, w, h)
    bmp.close()
    const blob = await new Promise<Blob | null>((r) => c.toBlob(r, 'image/jpeg', QUALITY))
    if (!blob || blob.size >= file.size) return file
    return new File([blob], file.name.replace(/\.\w+$/, '') + '.jpg', { type: 'image/jpeg', lastModified: file.lastModified })
  } catch {
    return file
  }
}
