import { useState } from 'react'
import { api } from '../api'
import { fmtTime } from '../format'
import { ErrorBox } from './ui'

interface Check { key: string; label: string; status: 'ok' | 'warn' | 'bad'; detail: string }
interface Result { checked_at: string; took_ms: number; summary: { ok: number; warn: number; bad: number }; checks: Check[]; server: { php: string; laravel: string } }

const ICON = { ok: '✓', warn: '!', bad: '✕' }

/** Settings → Health check: runs only when the button is clicked. */
export default function HealthCheck() {
  const [r, setR] = useState<Result | null>(null)
  const [busy, setBusy] = useState(false)
  const [err, setErr] = useState<unknown>(null)

  async function run() {
    setBusy(true); setErr(null)
    try { setR((await api.post<Result>('/admin/settings/health', {})).data) } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Health check</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Checks the database, updates, photo storage, disk space, SMS, email, push and security settings. Nothing is sent to members.</p>
        </div>
        {r && <span className={`pill ${r.summary.bad ? 'bad' : r.summary.warn ? 'warn' : 'ok'}`}>{r.summary.bad ? `${r.summary.bad} problem${r.summary.bad > 1 ? 's' : ''}` : r.summary.warn ? `${r.summary.warn} to look at` : 'All good'}</span>}
      </div>
      <div><button className="btn primary" disabled={busy} onClick={run}>{busy ? 'Checking…' : r ? 'Check again' : 'Run health check'}</button></div>
      <ErrorBox error={err} />
      {r && (
        <>
          <ul className="health-list">
            {r.checks.map((c) => (
              <li key={c.key} className={c.status}>
                <span className="h-ic" aria-label={c.status}>{ICON[c.status]}</span>
                <span><b>{c.label}</b><small>{c.detail}</small></span>
              </li>
            ))}
          </ul>
          <p className="muted" style={{ fontSize: 12.5, margin: 0 }}>Checked {fmtTime(r.checked_at)} in {r.took_ms} ms · PHP {r.server.php} · Laravel {r.server.laravel}</p>
        </>
      )}
    </section>
  )
}
