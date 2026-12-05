const dateFmt = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short', year: 'numeric' })
const timeFmt = new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' })
const numFmt = new Intl.NumberFormat('en-IN')

export const fmtDate = (iso?: string | null) => (iso ? dateFmt.format(new Date(iso)) : '–')
export const fmtTime = (iso?: string | null) => (iso ? timeFmt.format(new Date(iso)) : '–')
/** "just now", "12 min ago", "3 h ago", "yesterday", else the date. */
export const fmtAgo = (iso?: string | null) => {
  if (!iso) return '–'
  const mins = Math.round((Date.now() - new Date(iso).getTime()) / 60000)
  if (mins < 2) return 'just now'
  if (mins < 60) return `${mins} min ago`
  if (mins < 24 * 60) return `${Math.round(mins / 60)} h ago`
  if (mins < 48 * 60) return 'yesterday'
  return fmtDate(iso)
}
/** The later of two times (last sign-in vs last seen). */
export const latest = (a?: string | null, b?: string | null) => (!a ? b ?? null : !b ? a : (new Date(a) > new Date(b) ? a : b))
export const fmtNum = (n?: number | null) => (n === undefined || n === null ? '–' : numFmt.format(n))
export const initials = (name?: string | null) =>
  (name ?? '?').split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]?.toUpperCase()).join('')

export const STATUS: Record<string, { label: string; tone: 'ok' | 'warn' | 'bad' | 'info' | 'mute' }> = {
  submitted: { label: 'Waiting', tone: 'warn' },
  more_info_required: { label: 'Returned', tone: 'warn' },
  approved: { label: 'Approved', tone: 'ok' },
  rejected: { label: 'Rejected', tone: 'bad' },
  draft: { label: 'Draft', tone: 'mute' },
  suspended: { label: 'Suspended', tone: 'bad' },
}

export const ACTION_LABEL: Record<string, string> = {
  submitted: 'Submitted by applicant',
  resubmitted: 'Resubmitted with corrections',
  approved: 'Approved',
  returned: 'Returned for correction',
  rejected: 'Rejected',
}
