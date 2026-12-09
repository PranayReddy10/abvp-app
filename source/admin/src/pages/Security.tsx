import { useState, type FormEvent } from 'react'
import { api, qs } from '../api'
import { useAuth } from '../auth'
import { Columns } from '../components/charts'
import { Icon, type IconName } from '../components/icons'
import { ErrorBox, Skeleton } from '../components/ui'
import { fmtNum } from '../format'
import { createPortal } from 'react-dom'
import { PLATFORM, PLATFORM_ORDER } from '../platforms'
import { useFetch } from '../useFetch'

interface Overview {
  today: { logins: number; people_signed_in: number; failed: number; active: number; new_users: number; online_now: number }
  active_7d: number; active_30d: number; total_users: number; blocked_ips: number
  platforms_today: Record<string, number>; methods_today: Record<string, number>
  platforms_30d?: Record<string, number>
  suspicious_ips: { ip: string; failed: number; accounts: number; last_at: string; blocked: boolean; place: string | null; isp: string | null }[]
  series: { day: string; logins: number; failed: number; active: number; new: number }[]
}
interface Login {
  id: number; user_id: number | null; name: string | null; member_id: string | null; login: string | null; method: string; success: boolean
  reason: string | null; ip: string | null; platform: string | null; device: string | null; user_agent: string | null; at: string
  blocked: boolean; place: string | null; isp: string | null
}
interface Blocked { id: number; ip: string; reason: string | null; by: string | null; expires_at: string | null; active: boolean; at: string; place: string | null }

const METHOD: Record<string, string> = { password: 'Password', sms_code: 'SMS code', google: 'Google', signup: 'Sign-up', sign_in: 'Sign-in' }
const REASON: Record<string, string> = { wrong_password: 'Wrong password', unknown_account: 'No such account', suspended: 'Blocked account', otp_expired: 'Code expired', otp_invalid: 'Wrong code', otp_too_many_attempts: 'Too many codes' }
const when = (iso: string) => new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' }).format(new Date(iso))
const dayLabel = (d: string) => new Intl.DateTimeFormat('en-IN', { day: 'numeric', month: 'short' }).format(new Date(d))

function Kpi({ icon, label, value, sub, tone }: { icon: IconName; label: string; value: number; sub?: string; tone: 1 | 2 | 3 | 4 }) {
  return (
    <div className={`stat t${tone}`}>
      <span className="ico"><Icon name={icon} size={22} /></span>
      <span className="label">{label}</span>
      <b className="num">{fmtNum(value)}</b>
      <span className="foot">{sub}</span>
    </div>
  )
}

/** Activity & security: sign-ins, active people, new people, IP addresses and blocking. */
export default function Security() {
  const { can } = useAuth()
  const manage = can('security.manage')
  const ov = useFetch<Overview>('/admin/security/overview')
  const [status, setStatus] = useState<'all' | 'failed'>('all')
  const [q, setQ] = useState('')
  const [search, setSearch] = useState('')
  const [page, setPage] = useState(1)
  const logins = useFetch<Login[]>(`/admin/security/logins${qs({ status, q: search, page })}`)
  const blocked = useFetch<Blocked[]>('/admin/security/blocked')
  const [chart, setChart] = useState<'active' | 'logins' | 'new' | 'failed'>('active')
  const [blockIp, setBlockIp] = useState<{ ip: string; reason: string; hours: string } | null>(null)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)

  const reloadAll = () => { ov.reload(); logins.reload(); blocked.reload() }

  async function block(e: FormEvent) {
    e.preventDefault()
    if (!blockIp) return
    setBusy(true); setErr(null)
    try {
      await api.post('/admin/security/blocked', { ip: blockIp.ip, reason: blockIp.reason || null, hours: blockIp.hours ? Number(blockIp.hours) : null })
      setBlockIp(null); reloadAll()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  async function unblock(id: number) {
    setBusy(true); setErr(null)
    try { await api.del(`/admin/security/blocked/${id}`); reloadAll() } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  const d = ov.data
  const last = Number(logins.meta?.last_page ?? 1)
  return (
    <main className="content">
      <div className="page-head">
        <div>
          <h1>Activity &amp; security</h1>
          <p className="page-sub">Who signs in, how many are active, and where sign-ins come from. Block an address that keeps trying wrong passwords.</p>
        </div>
        <button className="btn" onClick={reloadAll}><Icon name="clock" size={16} /> Refresh</button>
      </div>
      <ErrorBox error={ov.error ?? err} />
      {!d && !ov.error && <section className="card"><Skeleton /></section>}
      {d && (
        <>
          <div className="kpis">
            <Kpi tone={1} icon="members" label="Active today" value={d.today.active} sub={`${fmtNum(d.today.online_now)} online now`} />
            <Kpi tone={2} icon="lock" label="Sign-ins today" value={d.today.logins} sub={`${fmtNum(d.today.people_signed_in)} people`} />
            <Kpi tone={3} icon="trend" label="New users today" value={d.today.new_users} sub={`${fmtNum(d.total_users)} accounts in all`} />
            <Kpi tone={4} icon="shield" label="Failed sign-ins today" value={d.today.failed} sub={`${fmtNum(d.blocked_ips)} addresses blocked`} />
          </div>

          <div className="grid2" style={{ marginTop: 16 }}>
            <section className="card">
              <div className="card-head">
                <h3 style={{ margin: 0 }}>Last 14 days</h3>
                <div className="chips">
                  {([['active', 'Active'], ['logins', 'Sign-ins'], ['new', 'New users'], ['failed', 'Failed']] as const).map(([k, l]) => (
                    <button key={k} className={`chip ${chart === k ? 'on' : ''}`} onClick={() => setChart(k)}>{l}</button>
                  ))}
                </div>
              </div>
              <Columns data={d.series.map((s) => ({ label: s.day.slice(8), full: dayLabel(s.day), value: s[chart] }))} unit={chart === 'active' ? 'active' : chart === 'new' ? 'new' : 'sign-ins'} />
            </section>
            <section className="card" style={{ display: 'grid', gap: 10, alignContent: 'start' }}>
              <h3 style={{ margin: 0 }}>At a glance</h3>
              <div className="dl"><span>Active last 7 days</span><b>{fmtNum(d.active_7d)}</b></div>
              <div className="dl"><span>Active last 30 days</span><b>{fmtNum(d.active_30d)}</b></div>
              <div className="dl"><span>Sign-ins today by</span><b>{Object.entries(d.platforms_today).map(([k, v]) => `${PLATFORM[k] ?? k} ${v}`).join(' · ') || '–'}</b></div>
              <div className="dl"><span>Sign-in methods today</span><b>{Object.entries(d.methods_today).map(([k, v]) => `${METHOD[k] ?? k} ${v}`).join(' · ') || '–'}</b></div>
            </section>
          </div>

          {d.platforms_30d && Object.keys(d.platforms_30d).length > 0 && (() => {
            const rows = PLATFORM_ORDER.filter((k) => d.platforms_30d![k]).map((k) => [k, d.platforms_30d![k]] as const)
            const max = Math.max(...rows.map(([, n]) => n))
            return (
              <section className="card" style={{ marginTop: 16, display: 'grid', gap: 10 }}>
                <div className="card-head"><h3 style={{ margin: 0 }}>Where people use ABVP Connect</h3><span className="muted" style={{ fontSize: 13 }}>People active in the last 30 days · someone using both the app and the website counts in both</span></div>
                {rows.map(([k, n]) => (
                  <div key={k} className="plat-row">
                    <span>{PLATFORM[k] ?? k}</span>
                    <div className="plat-bar"><i style={{ width: `${Math.max(4, (n / max) * 100)}%` }} /></div>
                    <b>{fmtNum(n)}</b>
                  </div>
                ))}
              </section>
            )
          })()}

          {d.suspicious_ips.length > 0 && (
            <section className="card" style={{ marginTop: 16 }}>
              <div className="card-head"><h3 style={{ margin: 0 }}>Suspicious addresses (5+ failed sign-ins in 24 hours)</h3></div>
              <div className="table-wrap"><table>
                <thead><tr><th>IP address</th><th>Place</th><th>Failed</th><th>Accounts tried</th><th>Last try</th><th /></tr></thead>
                <tbody>{d.suspicious_ips.map((s) => (
                  <tr key={s.ip}><td className="mono">{s.ip}</td><td>{s.place ?? '–'}{s.isp && <div className="muted" style={{ fontSize: 12 }}>{s.isp}</div>}</td><td>{s.failed}</td><td>{s.accounts}</td><td>{when(s.last_at)}</td>
                    <td>{s.blocked ? <span className="pill bad">Blocked</span> : manage && <button className="btn small danger" onClick={() => setBlockIp({ ip: s.ip, reason: `${s.failed} failed sign-ins`, hours: '24' })}>Block</button>}</td></tr>
                ))}</tbody>
              </table></div>
            </section>
          )}
        </>
      )}

      <section className="card" style={{ marginTop: 16 }}>
        <div className="card-head" style={{ flexWrap: 'wrap', gap: 10 }}>
          <h3 style={{ margin: 0 }}>Sign-in history</h3>
          <div className="toolbar" style={{ flex: 1, justifyContent: 'flex-end' }}>
            <div className="chips">
              <button className={`chip ${status === 'all' ? 'on' : ''}`} onClick={() => { setStatus('all'); setPage(1) }}>All</button>
              <button className={`chip ${status === 'failed' ? 'on' : ''}`} onClick={() => { setStatus('failed'); setPage(1) }}>Failed only</button>
            </div>
            <form onSubmit={(e) => { e.preventDefault(); setSearch(q.trim()); setPage(1) }} style={{ display: 'flex', gap: 6 }}>
              <input className="input" placeholder="Name, mobile, member ID or IP" value={q} onChange={(e) => setQ(e.target.value)} style={{ minWidth: 220 }} />
              <button className="btn">Search</button>
            </form>
          </div>
        </div>
        <ErrorBox error={logins.error} />
        {!logins.data ? <Skeleton /> : logins.data.length === 0 ? <p className="muted">No sign-ins yet.</p> : (
          <div className="table-wrap"><table>
            <thead><tr><th>When</th><th>Person</th><th>Result</th><th>How</th><th>IP address</th><th>Place</th><th /></tr></thead>
            <tbody>{logins.data.map((l) => (
              <tr key={l.id}>
                <td style={{ whiteSpace: 'nowrap' }}>{when(l.at)}</td>
                <td>{l.name ?? <span className="muted">{l.login ?? 'Unknown'}</span>}{l.member_id && <div className="muted mono" style={{ fontSize: 12 }}>{l.member_id}</div>}</td>
                <td>{l.success ? <span className="pill ok">Signed in</span> : <span className="pill bad">{REASON[l.reason ?? ''] ?? l.reason ?? 'Failed'}</span>}</td>
                <td>{METHOD[l.method] ?? l.method}<div className="muted" style={{ fontSize: 12 }} title={l.user_agent ?? ''}>{PLATFORM[l.platform ?? ''] ?? l.platform}</div></td>
                <td className="mono">{l.ip ?? '–'}</td>
                <td>{l.place ?? '–'}{l.isp && <div className="muted" style={{ fontSize: 12 }}>{l.isp}</div>}</td>
                <td>{l.ip && (l.blocked ? <span className="pill bad">Blocked</span> : manage && <button className="btn small" onClick={() => setBlockIp({ ip: l.ip!, reason: '', hours: '' })}>Block IP</button>)}</td>
              </tr>
            ))}</tbody>
          </table></div>
        )}
        {last > 1 && (
          <div className="toolbar" style={{ justifyContent: 'center', marginTop: 10 }}>
            <button className="btn small" disabled={page <= 1} onClick={() => setPage(page - 1)}>Newer</button>
            <span className="muted">Page {page} of {last}</span>
            <button className="btn small" disabled={page >= last} onClick={() => setPage(page + 1)}>Older</button>
          </div>
        )}
        <p className="muted" style={{ fontSize: 12.5, margin: '10px 0 0' }}>Kept for 180 days. Places are worked out from the IP address and are approximate (often the city of the mobile network).</p>
      </section>

      <section className="card" style={{ marginTop: 16 }}>
        <div className="card-head">
          <h3 style={{ margin: 0 }}>Blocked addresses</h3>
          {manage && <button className="btn small" onClick={() => setBlockIp({ ip: '', reason: '', hours: '' })}>+ Block an address</button>}
        </div>
        {!blocked.data ? <Skeleton rows={2} /> : blocked.data.length === 0 ? <p className="muted">Nothing blocked.</p> : (
          <div className="table-wrap"><table>
            <thead><tr><th>IP address</th><th>Place</th><th>Reason</th><th>Until</th><th>By</th><th /></tr></thead>
            <tbody>{blocked.data.map((b) => (
              <tr key={b.id}>
                <td className="mono">{b.ip}</td><td>{b.place ?? '–'}</td><td>{b.reason ?? '–'}</td>
                <td>{b.expires_at ? (b.active ? when(b.expires_at) : <span className="pill mute">Ended</span>) : 'For good'}</td>
                <td>{b.by ?? '–'}</td>
                <td>{manage && <button className="btn small" disabled={busy} onClick={() => unblock(b.id)}>Unblock</button>}</td>
              </tr>
            ))}</tbody>
          </table></div>
        )}
        <p className="muted" style={{ fontSize: 12.5, margin: '10px 0 0' }}>A blocked address cannot use the app, website or admin panel. Many people can share one mobile-network address, so prefer a time limit and block an account (Members) when it is one person.</p>
      </section>

      {blockIp && createPortal(
        <div className="modal-backdrop" onMouseDown={(e) => { if (e.target === e.currentTarget) setBlockIp(null) }}>
          <form className="card" style={{ width: 'min(440px, 92vw)', display: 'grid', gap: 12 }} onSubmit={block}>
            <h3 style={{ margin: 0 }}>Block an IP address</h3>
            <div className="field"><label htmlFor="bip">IP address</label><input id="bip" className="input mono" required value={blockIp.ip} onChange={(e) => setBlockIp({ ...blockIp, ip: e.target.value.trim() })} /></div>
            <div className="field"><label htmlFor="brs">Reason</label><input id="brs" className="input" placeholder="e.g. many wrong passwords" value={blockIp.reason} onChange={(e) => setBlockIp({ ...blockIp, reason: e.target.value })} /></div>
            <div className="field"><label htmlFor="bh">For how long</label>
              <select id="bh" className="input" value={blockIp.hours} onChange={(e) => setBlockIp({ ...blockIp, hours: e.target.value })}>
                <option value="1">1 hour</option><option value="24">1 day</option><option value="168">1 week</option><option value="720">30 days</option><option value="">For good</option>
              </select>
            </div>
            <ErrorBox error={err} />
            <div className="toolbar"><button className="btn danger" disabled={busy}>{busy ? 'Blocking…' : 'Block'}</button><button type="button" className="btn ghost" onClick={() => setBlockIp(null)}>Cancel</button></div>
          </form>
        </div>,
        document.body,
      )}
    </main>
  )
}
