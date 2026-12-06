import { useState } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Thought { id: number; date: string; text: string; by: string | null }
interface Data { today: string; items: Thought[] }

const empty = { date: '', text: '', by: '' }

/**
 * Thought for today on the app and website Home. Add one for a date and members see it that day;
 * on days without one the app keeps showing its own thought, a new one each day.
 */
export default function ThoughtSettings() {
  const { data, error, reload } = useFetch<Data>('/admin/thoughts')
  const [f, setF] = useState(empty)
  const [editing, setEditing] = useState<number | null>(null)
  const [busy, setBusy] = useState(false)
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)

  async function save() {
    setBusy(true); setErr(null); setMsg('')
    try {
      const body = { date: f.date, text: f.text.trim(), by: f.by.trim() || null }
      if (editing) await api.put(`/admin/thoughts/${editing}`, body)
      else await api.post('/admin/thoughts', body)
      setMsg(`Saved. Members see it on ${fmt(f.date)}.`)
      setF(empty); setEditing(null)
      reload()
    } catch (x) { setErr(x) } finally { setBusy(false) }
  }

  async function remove(t: Thought) {
    if (!window.confirm(`Remove the thought for ${fmt(t.date)}? That day shows the app's own thought instead.`)) return
    setErr(null); setMsg('')
    try { await api.del(`/admin/thoughts/${t.id}`); reload() } catch (x) { setErr(x) }
  }

  function edit(t: Thought) {
    setEditing(t.id); setF({ date: t.date, text: t.text, by: t.by ?? '' }); setMsg('')
  }

  const todays = data?.items.find((t) => t.date === data.today)

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Thought for today</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Write a thought for a date and the app and website Home show it on that day. Days without one show the app's own thought, a new one each day.</p>
        </div>
        {data && <span className={`pill ${todays ? 'ok' : ''}`}>{todays ? 'Yours today' : 'Automatic today'}</span>}
      </div>
      <ErrorBox error={error ?? err} />
      {!data && !error && <Skeleton rows={3} />}
      {data && (
        <>
          <div className="field">
            <label htmlFor="th-date">Date</label>
            <input id="th-date" type="date" className="input" min={editing ? undefined : data.today} value={f.date} onChange={(e) => setF({ ...f, date: e.target.value })} />
          </div>
          <div className="field">
            <label htmlFor="th-text">Thought</label>
            <textarea id="th-text" className="input" rows={3} maxLength={500} value={f.text} placeholder="Arise, awake, and stop not till the goal is reached." onChange={(e) => setF({ ...f, text: e.target.value })} />
          </div>
          <div className="field">
            <label htmlFor="th-by">By (optional)</label>
            <input id="th-by" className="input" maxLength={120} value={f.by} placeholder="Swami Vivekananda" onChange={(e) => setF({ ...f, by: e.target.value })} />
          </div>
          <div className="toolbar">
            <button className="btn primary" disabled={busy || !f.date || !f.text.trim()} onClick={save}>{busy ? 'Saving…' : editing ? 'Save changes' : 'Add thought'}</button>
            {editing && <button className="btn" onClick={() => { setEditing(null); setF(empty) }}>Cancel</button>}
          </div>
          {msg && <div className="notice" role="status">{msg}</div>}
          {data.items.length > 0 && (
            <ul className="health-list">
              {data.items.map((t) => (
                <li key={t.id} className={t.date < data.today ? 'warn' : undefined}>
                  <span className="h-ic">{t.date === data.today ? '★' : '“'}</span>
                  <span style={{ flex: 1 }}>
                    <b>{fmt(t.date)}{t.date === data.today ? ' · today' : t.date < data.today ? ' · past' : ''}</b>
                    <small>“{t.text}”{t.by ? ` — ${t.by}` : ''}</small>
                  </span>
                  <span style={{ display: 'flex', gap: 6 }}>
                    <button className="btn small" onClick={() => edit(t)}>Edit</button>
                    <button className="btn small" onClick={() => remove(t)}>Remove</button>
                  </span>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
    </section>
  )
}

function fmt(d: string) {
  return new Date(`${d}T00:00:00`).toLocaleDateString('en-IN', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' })
}
