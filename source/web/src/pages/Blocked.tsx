import { Link } from 'react-router-dom'
import { useState } from 'react'
import { unblockMember } from '../blocking'
import { Avatar, ErrorBox, Icon, Skeleton, Tick } from '../components/ui'
import { useSeo } from '../seo'
import { useFetch } from '../useFetch'

interface Row { name: string; member_id: string; verified: boolean; place: string | null; photo_url: string | null }

/** Me → Blocked members: everyone you blocked, with Unblock. */
export default function Blocked() {
  useSeo({ title: 'Blocked members', description: 'People you have blocked on ABVP Connect.', noindex: true })
  const list = useFetch<Row[]>('/me/blocked')
  const [busy, setBusy] = useState<string | null>(null)
  const [err, setErr] = useState<unknown>(null)
  async function unblock(r: Row) {
    setBusy(r.member_id); setErr(null)
    try { await unblockMember(r.member_id); list.reload() } catch (x) { setErr(x) } finally { setBusy(null) }
  }
  return (
    <div className="page wrap" style={{ maxWidth: 720 }}>
      <Link to="/me" className="btn sm" style={{ marginBottom: 16 }}><Icon name="back" size={16} /> Me</Link>
      <h1 style={{ fontSize: 32, fontWeight: 800 }}>Blocked members</h1>
      <p className="muted" style={{ marginBottom: 18 }}>You don’t see their posts, videos or comments, and they don’t see yours. They are not told.</p>
      <ErrorBox error={err ?? list.error} />
      {!list.data ? (!list.error && <Skeleton h={64} n={2} />) : list.data.length === 0 ? (
        <div className="card"><p className="muted">You have not blocked anyone. To block someone, open the ⋯ menu on their post or profile.</p></div>
      ) : (
        <div className="card" style={{ display: 'grid', gap: 4, padding: 8 }}>
          {list.data.map((r) => (
            <div key={r.member_id} style={{ display: 'flex', gap: 12, alignItems: 'center', padding: 10 }}>
              <Avatar name={r.name} src={r.photo_url} size={44} />
              <div style={{ flex: 1, minWidth: 0 }}><b>{r.name}{r.verified && <Tick size={15} />}</b>{r.place && <div className="muted" style={{ fontSize: 13.5 }}>{r.place}</div>}</div>
              <button className="btn sm" disabled={busy === r.member_id} onClick={() => unblock(r)}>{busy === r.member_id ? 'Unblocking…' : 'Unblock'}</button>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}
