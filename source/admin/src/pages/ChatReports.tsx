import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { Empty, ErrorBox, Skeleton } from '../components/ui'
import { fmtTime } from '../format'

interface Person { id: number; name: string | null; member_id: string | null }
interface Report {
  id: number; reason: string; note: string | null; reported_at: string; reviewed_at: string | null
  reporter: Person | null; sender: Person | null
  message: { text: string | null; deleted: boolean; shared_post_id: number | null; at: string | null } | null
  context: { from: 'sender' | 'reporter'; text: string | null; at: string | null }[]
}
interface Settings { enabled: boolean; chats: number; messages_today: number; pending_reports: number }

/**
 * Member chat: the on/off switch and messages members reported. Admins never see chats,
 * only a reported message and up to five messages before it, to judge it in context.
 */
export default function ChatReports() {
  const [settings, setSettings] = useState<Settings | null>(null)
  const [tab, setTab] = useState<'waiting' | 'reviewed'>('waiting')
  const [rows, setRows] = useState<Report[] | null>(null)
  const [error, setError] = useState<unknown>(null)
  const [saving, setSaving] = useState(false)

  const load = useCallback(async () => {
    try {
      setRows(null)
      const [s, r] = await Promise.all([
        api.get<Settings>('/admin/chat'),
        api.get<Report[]>(`/admin/chat/reports${tab === 'reviewed' ? '?status=reviewed' : ''}`),
      ])
      setSettings(s.data); setRows(r.data); setError(null)
    } catch (e) { setError(e) }
  }, [tab])

  useEffect(() => { load() }, [load])

  const toggle = async (enabled: boolean) => {
    if (!enabled && !confirm('Turn chat off for everyone? Members will not be able to open or send messages until you turn it back on. Nothing is deleted.')) return
    setSaving(true)
    try { setSettings((await api.put<Settings>('/admin/chat', { enabled })).data) } catch (e) { setError(e) } finally { setSaving(false) }
  }

  const review = async (r: Report) => {
    try {
      await api.post(`/admin/chat/reports/${r.id}/review`)
      setRows((rs) => rs?.filter((x) => x.id !== r.id) ?? null)
      setSettings((s) => s && { ...s, pending_reports: Math.max(0, s.pending_reports - 1) })
    } catch (e) { setError(e) }
  }

  return (
    <main className="content">
      <div className="page-head">
        <div>
          <h1>Member chat</h1>
          <p className="muted">One-to-one messages between members, like Instagram direct messages. Text is stored encrypted, and admins can't read chats. You only see a message someone reported, with a few messages before it.</p>
        </div>
      </div>

      {error != null && <ErrorBox error={error} />}

      <div className="card" style={{ marginBottom: 16 }}>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 16, alignItems: 'center', justifyContent: 'space-between' }}>
          <label className="check" style={{ margin: 0 }}>
            <input type="checkbox" disabled={!settings || saving} checked={!!settings?.enabled} onChange={(e) => toggle(e.target.checked)} />
            <span><b>Chat is {settings?.enabled ? 'on' : 'off'}</b> · {settings?.enabled ? 'members can message each other in the app' : 'the chat icon and Message buttons are hidden'}</span>
          </label>
          {settings && (
            <div style={{ display: 'flex', gap: 20 }}>
              <Stat label="Chats" value={settings.chats} />
              <Stat label="Messages today" value={settings.messages_today} />
              <Stat label="Reports waiting" value={settings.pending_reports} />
            </div>
          )}
        </div>
      </div>

      <div className="toolbar">
        <div className="chips" role="tablist" aria-label="Reports">
          <button role="tab" aria-selected={tab === 'waiting'} className={`chip ${tab === 'waiting' ? 'on' : ''}`} onClick={() => setTab('waiting')}>Waiting{settings?.pending_reports ? ` · ${settings.pending_reports}` : ''}</button>
          <button role="tab" aria-selected={tab === 'reviewed'} className={`chip ${tab === 'reviewed' ? 'on' : ''}`} onClick={() => setTab('reviewed')}>Reviewed</button>
        </div>
      </div>

      {rows == null ? <Skeleton rows={3} /> : rows.length === 0 ? (
        <Empty>{tab === 'waiting' ? 'No reported messages. 🎉' : 'Nothing reviewed yet.'}</Empty>
      ) : (
        <div style={{ display: 'grid', gap: 14 }}>
          {rows.map((r) => (
            <div key={r.id} className="card">
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 8, justifyContent: 'space-between', alignItems: 'baseline' }}>
                <div>
                  <span className="pill bad">{r.reason}</span>{' '}
                  <span className="muted">reported {fmtTime(r.reported_at)} by </span>
                  <PersonLink p={r.reporter} />
                </div>
                {r.reviewed_at ? <span className="muted">Reviewed {fmtTime(r.reviewed_at)}</span> : (
                  <button className="btn primary" onClick={() => review(r)}>Mark reviewed</button>
                )}
              </div>
              {r.note && <p style={{ margin: '8px 0 0' }}><b>Note:</b> {r.note}</p>}

              <div style={{ background: 'var(--ground, #fff7ef)', borderRadius: 14, padding: 12, marginTop: 12, display: 'grid', gap: 6 }}>
                {r.context.map((c, i) => (
                  <Bubble key={i} right={c.from === 'reporter'} text={c.text} at={c.at} />
                ))}
                {r.message && <Bubble right={false} text={r.message.deleted ? null : (r.message.text ?? (r.message.shared_post_id ? `[shared post #${r.message.shared_post_id}]` : ''))} at={r.message.at} reported />}
              </div>

              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 10, marginTop: 12, alignItems: 'center' }}>
                <span className="muted">Sent by</span> <PersonLink p={r.sender} />
                {r.sender && <Link className="btn ghost" to={`/people/${r.sender.id}`}>Open member · block if needed</Link>}
                {r.message?.shared_post_id && <Link className="btn ghost" to={`/moderation?post=${r.message.shared_post_id}`}>Shared post</Link>}
              </div>
            </div>
          ))}
        </div>
      )}
    </main>
  )
}

function Stat({ label, value }: { label: string; value: number }) {
  return <div style={{ textAlign: 'right' }}><div style={{ fontSize: 20, fontWeight: 800 }}>{value.toLocaleString('en-IN')}</div><div className="muted" style={{ fontSize: 12 }}>{label}</div></div>
}

function PersonLink({ p }: { p: Person | null }) {
  if (!p) return <span className="muted">Deleted account</span>
  return <Link to={`/people/${p.id}`}><b>{p.name || 'Member'}</b>{p.member_id ? <span className="muted"> · {p.member_id}</span> : null}</Link>
}

function Bubble({ right, text, at, reported }: { right: boolean; text: string | null; at: string | null; reported?: boolean }) {
  return (
    <div style={{ display: 'flex', justifyContent: right ? 'flex-end' : 'flex-start' }}>
      <div style={{
        maxWidth: '75%', padding: '8px 12px', borderRadius: 16, whiteSpace: 'pre-wrap', wordBreak: 'break-word',
        background: reported ? '#fbe7e5' : right ? '#e3620c' : '#fff', color: right && !reported ? '#fff' : '#171a2e',
        border: reported ? '2px solid #b8322a' : '1px solid #f1e1d2',
      }}>
        {text == null ? <i className="muted">Message deleted</i> : text}
        <div style={{ fontSize: 11, opacity: 0.7, marginTop: 2 }}>{reported ? '⚑ Reported · ' : ''}{at ? fmtTime(at) : ''}</div>
      </div>
    </div>
  )
}
