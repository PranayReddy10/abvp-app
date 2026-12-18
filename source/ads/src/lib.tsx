import type { ReactNode } from 'react'
import type { Preview, Promotion } from './api'

export const rupees = (n: number) => '₹' + n.toLocaleString('en-IN', { maximumFractionDigits: 2 })
export const num = (n: number) => n.toLocaleString('en-IN')
export const day = (iso: string | null) => (iso ? new Date(iso).toLocaleDateString('en-IN', { day: 'numeric', month: 'short', year: 'numeric' }) : '')

export const KIND_ICON: Record<string, string> = {
  post: '🚀', profile: '👤', tag: '🏷️', birthday: '🎂', link: '🔗', business: '🏪', app: '📱', event: '📣',
}

const STATUS: Record<string, [string, string]> = {
  unpaid: ['Not paid', 'grey'],
  in_review: ['Being checked', 'amber'],
  rejected: ['Not approved', 'red'],
  showing: ['Live', 'green'],
  scheduled: ['Starts soon', 'blue'],
  paused: ['Paused', 'grey'],
  ended: ['Finished', 'grey'],
  views_reached: ['Finished', 'grey'],
  completed: ['Finished', 'grey'],
}

export function StatusChip({ p }: { p: Promotion }) {
  const [label, tone] = STATUS[p.status] ?? [p.status, 'grey']
  return (
    <span className={`chip ${tone}`}>
      {label}
      {p.payment_status === 'refunded' && ' · refunded'}
      {p.payment_status === 'refund_failed' && ' · refund pending'}
    </span>
  )
}

/** How the promotion looks in the ABVP Connect feed. */
export function AdPreview({ ad, tag }: { ad: Preview; tag?: string | null }) {
  if (ad.kind === 'tag' || tag) {
    return (
      <div className="preview tagprev">
        <div className="pv-head"><div className="pv-av">{(ad.advertiser || '?').slice(0, 1)}</div>
          <div><b>{ad.advertiser}</b><div className="ptag">{tag || '🏷️ Your tag'}</div></div></div>
        <p className="muted small">Shows on your profile, under your name.</p>
      </div>
    )
  }
  return (
    <div className="preview">
      <div className="pv-head">
        <div className="pv-av">{ad.kind === 'birthday' ? '🎂' : (ad.advertiser || '?').slice(0, 1)}</div>
        <div><b>{ad.advertiser || 'Your name'}</b><div className="muted small">Sponsored</div></div>
      </div>
      {ad.body && <p className="pv-body">{ad.body}</p>}
      {ad.media_url && (ad.media_type === 'video'
        ? <video className="pv-media" src={ad.media_url} muted playsInline controls />
        : <img className="pv-media" src={ad.media_url} alt="" />)}
      {ad.cta_label && <div className="pv-cta"><span>{ad.link_url ? new URL(ad.link_url).hostname.replace(/^www\./, '') : ''}</span><b>{ad.cta_label} →</b></div>}
    </div>
  )
}

export function Field({ label, hint, children }: { label: string; hint?: ReactNode; children: ReactNode }) {
  return (
    <label className="field">
      <span className="lbl">{label}</span>
      {children}
      {hint && <span className="hint">{hint}</span>}
    </label>
  )
}

export function ErrorBox({ error }: { error: unknown }) {
  if (!error) return null
  return <div className="error">{error instanceof Error ? error.message : 'Something went wrong.'}</div>
}
