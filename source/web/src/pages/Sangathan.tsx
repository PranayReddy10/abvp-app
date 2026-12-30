import { Link, useParams } from 'react-router-dom'
import { Avatar, ErrorBox, Icon, Skeleton } from '../components/ui'
import { useSeo } from '../seo'
import { useFetch } from '../useFetch'

interface Person { name: string; username?: string; member_id?: string; photo_url?: string; post?: string; post_hi?: string; role?: 'head' | 'member' }
interface Node {
  term: string
  unit: { id: number; name: string; type: string }
  trail: { id: number; name: string; type: string }[]
  people: Person[]
  teams: { id: number; name: string; name_hi?: string; people: Person[] }[]
  children: { id: number; name: string; type: string; people: number }[]
}
interface Home { term: string; home: { id: number; name: string; type: string }[]; kendriya: Node | null }

const LEVEL: Record<string, string> = { national: 'Kendriya', state: 'Prant', vibhag: 'Vibhag', district: 'Jila', unit: 'Unit' }
const hi = () => (typeof document !== 'undefined' && document.documentElement.lang === 'hi')

function PersonCard({ p, role }: { p: Person; role: string }) {
  const handle = p.username ? `/@${p.username}` : p.member_id ? `/people/${p.member_id}` : null
  const inner = (
    <>
      <Avatar name={p.name} src={p.photo_url} size={60} />
      <b>{p.name}</b>
      <span className="sg-role">{role}</span>
    </>
  )
  return handle ? <Link to={handle} className="sg-card">{inner}</Link> : <div className="sg-card">{inner}</div>
}

function NodeBody({ n }: { n: Node }) {
  return (
    <>
      <h2 className="sg-h"><Icon name="users" size={20} /> {LEVEL[n.unit.type] ?? ''} team · {n.unit.name}</h2>
      {n.people.length === 0 ? <p className="muted">No dayitva added here yet.</p> : (
        <div className="sg-grid">{n.people.map((p, i) => <PersonCard key={i} p={p} role={(hi() && p.post_hi) || p.post || ''} />)}</div>
      )}
      {n.teams.map((t) => (
        <div key={t.id}>
          <h2 className="sg-h"><Icon name="users" size={20} /> {(hi() && t.name_hi) || t.name} team</h2>
          <div className="sg-grid">{t.people.map((p, i) => <PersonCard key={i} p={p} role={p.role === 'head' ? 'Team head' : 'Team member'} />)}</div>
        </div>
      ))}
      {n.children.length > 0 && (
        <>
          <h2 className="sg-h"><Icon name="pin" size={20} /> Areas below</h2>
          <div style={{ display: 'grid', gap: 8 }}>
            {n.children.map((c) => (
              <Link key={c.id} to={`/sangathan/${c.id}`} className="sg-area">
                <span><b>{c.name}</b><small className="muted">{c.people ? `${c.people} with dayitva` : LEVEL[c.type] ?? ''}</small></span>
                <Icon name="arrow" size={18} />
              </Link>
            ))}
          </div>
        </>
      )}
    </>
  )
}

/** Sangathan: the dayitva team. Only karyakartas and admins can open it; no phone numbers. */
export default function Sangathan() {
  useSeo({ title: 'Sangathan', description: 'The dayitva team of ABVP.', noindex: true })
  const { unitId } = useParams()
  const home = useFetch<Home>(unitId ? null : '/sangathan')
  const unit = useFetch<Node>(unitId ? `/sangathan/units/${unitId}` : null)
  const err = home.error ?? unit.error
  const n = unit.data

  return (
    <div className="page wrap" style={{ maxWidth: 860 }}>
      <div className="sg-banner">
        <Icon name="users" size={34} />
        <div style={{ flex: 1 }}><h1>Sangathan</h1><span>Dayitva team{(home.data ?? n) ? ` · ${(home.data ?? n)!.term}` : ''}</span></div>
        <Link to="/sangathan/requests" className="btn sm" style={{ background: 'rgba(255,255,255,.2)', color: '#fff', boxShadow: 'none' }}>Request a change</Link>
      </div>
      <ErrorBox error={err} />
      {unitId ? (
        !n ? (!err && <Skeleton h={120} n={2} />) : (
          <>
            <div className="crumbs" style={{ margin: '14px 0' }}>
              <Link to="/sangathan">Sangathan</Link>
              {n.trail.map((t, i) => <span key={t.id}> › {i < n.trail.length - 1 ? <Link to={`/sangathan/${t.id}`}>{t.name}</Link> : <b>{t.name}</b>}</span>)}
            </div>
            <NodeBody n={n} />
          </>
        )
      ) : !home.data ? (!err && <Skeleton h={120} n={2} />) : (
        <>
          <div style={{ display: 'grid', gap: 8, margin: '16px 0' }}>
            {home.data.home.map((h) => (
              <Link key={h.id} to={`/sangathan/${h.id}`} className="sg-area sg-own">
                <span><b>{h.name}</b><small className="muted">Your prant</small></span>
                <Icon name="arrow" size={18} />
              </Link>
            ))}
          </div>
          {home.data.kendriya && <NodeBody n={home.data.kendriya} />}
        </>
      )}
    </div>
  )
}
