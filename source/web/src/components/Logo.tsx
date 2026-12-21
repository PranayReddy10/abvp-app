import { useEffect, useState } from 'react'
import { getLogo, onLogo } from '../analytics'

/** The ABVP logo: the one uploaded in the admin panel, otherwise the built-in emblem. */
export default function Logo({ size, alt = '' }: { size: number; alt?: string }) {
  const [url, setUrl] = useState(getLogo())
  useEffect(() => onLogo(setUrl), [])
  return (
    <img
      src={url ?? '/abvp-emblem-r.png?v=3'}
      alt={alt}
      width={size}
      height={size}
      style={url ? { borderRadius: '50%', objectFit: 'cover' } : undefined}
      onError={(e) => { if (url) e.currentTarget.src = '/abvp-emblem-r.png?v=3' }}
    />
  )
}
