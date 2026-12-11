/** Instagram-style profile address: /@username, or /people/<ABVP member number> before a username exists. */
export function profilePath(p: { member_id?: string | null; username?: string | null } | null | undefined): string {
  if (p?.username) return `/@${p.username}`
  if (p?.member_id) return `/people/${encodeURIComponent(p.member_id)}`
  return '/me'
}
