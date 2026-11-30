import { useState, type FormEvent } from 'react'
import { api } from '../api'
import { useAuth } from '../auth'
import { useFetch } from '../useFetch'
import { createPortal } from 'react-dom'
import { ErrorBox, Skeleton } from './ui'

export interface AccessRole { key: string; label: string; description: string | null; rank: number; is_system: boolean; locked: boolean; permissions: string[]; people: number }
interface Perm { key: string; group: string; label: string; description: string | null }
export interface Catalog { roles: AccessRole[]; permissions: Perm[] }

type Draft = { key: string | null; label: string; description: string; rank: number; permissions: string[] }

/** Roles & access: every role with what it can do; super admins create roles and tick permissions. */
export default function RolesAccess() {
  const { can } = useAuth()
  const manage = can('roles.manage')
  const { data, error, reload } = useFetch<Catalog>('/admin/access/roles')
  const [draft, setDraft] = useState<Draft | null>(null)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')

  if (!data) return <section className="card"><ErrorBox error={error} />{!error && <Skeleton />}</section>
  const groups = [...new Set(data.permissions.map((p) => p.group))]
  const locked = draft?.key === 'super_admin'

  async function save(e: FormEvent) {
    e.preventDefault()
    if (!draft) return
    setBusy(true); setErr(null); setMsg('')
    try {
      const body = { label: draft.label.trim(), description: draft.description.trim() || null, rank: draft.rank, permissions: draft.permissions }
      if (draft.key) await api.patch(`/admin/access/roles/${draft.key}`, body)
      else await api.post('/admin/access/roles', body)
      setMsg(draft.key ? `Saved “${body.label}”. People with this role get the change the next time they open the admin panel.` : `Created “${body.label}”. Give it to people under “People with roles”.`)
      setDraft(null); reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }
  async function remove(r: AccessRole) {
    if (!confirm(`Delete the role “${r.label}”?`)) return
    setErr(null); setMsg('')
    try { await api.del(`/admin/access/roles/${r.key}`); setMsg(`Deleted “${r.label}”.`); reload() } catch (x) { setErr(x) }
  }
  const toggle = (k: string) => draft && !locked && setDraft({ ...draft, permissions: draft.permissions.includes(k) ? draft.permissions.filter((p) => p !== k) : [...draft.permissions, k] })

  return (
    <div style={{ display: 'grid', gap: 16 }}>
      {msg && <div className="notice" role="status">{msg}</div>}
      <ErrorBox error={err} />
      <section className="card">
        <div className="card-head">
          <div>
            <h3 style={{ margin: 0 }}>Roles and what they can do</h3>
            <p className="muted" style={{ margin: '4px 0 0' }}>A role works inside the area it is given for (and everything below it). Rank decides who can give it: an admin can only give roles ranked below their own.</p>
          </div>
          {manage && <button className="btn primary" onClick={() => { setDraft({ key: null, label: '', description: '', rank: 35, permissions: ['admin.access'] }); setErr(null) }}>+ New role</button>}
        </div>
        <div className="table-wrap"><table>
          <thead><tr><th>Role</th><th>Rank</th><th>Can do</th><th>People</th><th /></tr></thead>
          <tbody>{data.roles.map((r) => (
            <tr key={r.key}>
              <td><b>{r.label}</b>{!r.is_system && <span className="pill info" style={{ marginLeft: 6 }}>Custom</span>}{r.description && <div className="muted" style={{ fontSize: 12.5 }}>{r.description}</div>}</td>
              <td>{r.rank}</td>
              <td style={{ maxWidth: 420 }}>{r.locked ? <span className="pill ok">Everything</span> : <span className="muted" style={{ fontSize: 13 }}>{r.permissions.map((k) => data.permissions.find((p) => p.key === k)?.label ?? k).join(' · ') || 'Nothing yet'}</span>}</td>
              <td>{r.people}</td>
              <td style={{ whiteSpace: 'nowrap' }}>
                <button className="btn small" onClick={() => { setDraft({ key: r.key, label: r.label, description: r.description ?? '', rank: r.rank, permissions: r.permissions }); setErr(null) }}>{manage ? 'Edit' : 'View'}</button>
                {manage && !r.is_system && <button className="btn small danger" style={{ marginLeft: 6 }} onClick={() => remove(r)}>Delete</button>}
              </td>
            </tr>
          ))}</tbody>
        </table></div>
      </section>

      {draft && createPortal(
        <div className="modal-backdrop" onMouseDown={(e) => { if (e.target === e.currentTarget) setDraft(null) }}>
          <form className="card" style={{ width: 'min(760px, 96vw)', maxHeight: '92vh', overflowY: 'auto', display: 'grid', gap: 14 }} onSubmit={save}>
            <div className="card-head"><h3 style={{ margin: 0 }}>{draft.key ? (manage ? 'Edit role' : 'Role') : 'New role'}</h3><button type="button" className="icon-btn" onClick={() => setDraft(null)} aria-label="Close">✕</button></div>
            {locked && <div className="notice">Super Admin always has every permission, so the platform can never be locked out. You can rename it.</div>}
            <div className="grid2" style={{ gap: 10 }}>
              <div className="field"><label htmlFor="rl">Name</label><input id="rl" className="input" required minLength={2} maxLength={60} disabled={!manage} value={draft.label} onChange={(e) => setDraft({ ...draft, label: e.target.value })} placeholder="e.g. Media team" /></div>
              <div className="field"><label htmlFor="rr">Rank (1–99)</label><input id="rr" className="input" type="number" min={1} max={99} disabled={!manage || locked} value={locked ? 100 : draft.rank} onChange={(e) => setDraft({ ...draft, rank: Number(e.target.value) })} />
                <small className="muted">Super 100 · National 90 · State 70 · District 50 · Vibhag 40 · Verification 30</small></div>
            </div>
            <div className="field"><label htmlFor="rd">What this role is for (optional)</label><input id="rd" className="input" maxLength={200} disabled={!manage} value={draft.description} onChange={(e) => setDraft({ ...draft, description: e.target.value })} /></div>
            {groups.map((g) => (
              <fieldset key={g} className="fs">
                <legend>{g}</legend>
                <div style={{ display: 'grid', gap: 8 }}>
                  {data.permissions.filter((p) => p.group === g).map((p) => (
                    <label key={p.key} style={{ display: 'flex', gap: 10, alignItems: 'flex-start', cursor: manage && !locked ? 'pointer' : 'default' }}>
                      <input type="checkbox" style={{ marginTop: 4, width: 18, height: 18 }} disabled={!manage || locked} checked={locked || draft.permissions.includes(p.key)} onChange={() => toggle(p.key)} />
                      <span><b>{p.label}</b>{p.description && <span className="muted" style={{ display: 'block', fontSize: 13 }}>{p.description}</span>}</span>
                    </label>
                  ))}
                </div>
              </fieldset>
            ))}
            {!draft.permissions.includes('admin.access') && !locked && <div className="hint">Without “Open the admin panel” people with this role cannot sign in to the admin panel.</div>}
            <ErrorBox error={err} />
            {manage && <div className="toolbar"><button className="btn primary" disabled={busy}>{busy ? 'Saving…' : draft.key ? 'Save role' : 'Create role'}</button><button type="button" className="btn ghost" onClick={() => setDraft(null)}>Cancel</button></div>}
          </form>
        </div>,
        document.body,
      )}
    </div>
  )
}
