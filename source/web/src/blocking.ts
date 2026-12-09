import { api } from './api'

/** Fired after a block so every list on the page can drop that person's posts at once. */
export const BLOCKED_EVENT = 'abvp:blocked'

/** Asks, then blocks. Returns true when the member is now blocked. */
export async function blockMember(memberId: string, name: string): Promise<boolean> {
  const ok = window.confirm(`Block ${name}?\n\nYou will no longer see their posts, videos or comments, and they will not see yours. Neither of you can follow the other. They are not told. You can unblock them in Me → Blocked members.`)
  if (!ok) return false
  await api.post(`/members/${encodeURIComponent(memberId)}/block`)
  window.dispatchEvent(new CustomEvent(BLOCKED_EVENT, { detail: memberId }))
  return true
}

export async function unblockMember(memberId: string): Promise<void> {
  await api.del(`/members/${encodeURIComponent(memberId)}/block`)
}
