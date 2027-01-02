import { useCallback, useEffect, useRef, useState } from 'react'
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

      <OfficialChat />

      <h2 style={{ margin: '8px 0 10px' }}>Reported messages</h2>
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

interface Announcement {
  id: number; body: string; link_url: string | null; link_label: string | null; image_url: string | null; at: string
  sent_by: string | null; seen: number; notified: boolean; pushed: number
}

/**
 * The official ABVP Connect chat: a one-way channel at the top of every member's chat list,
 * like WhatsApp's update messages. Members can read and tap the link but cannot reply.
 */
/**
 * Ready-made buttons. abvpconnect.org links open the matching screen in the app;
 * "Update the app" opens the Play Store or App Store.
 */
const BUTTONS: { key: string; name: string; label: string; url: string }[] = [
  { key: 'none', name: 'No button', label: '', url: '' },
  { key: 'update', name: 'Update the app', label: 'Update now', url: 'https://abvpconnect.org/app' },
  { key: 'community', name: 'Open Community', label: 'Open Community', url: 'https://abvpconnect.org/community' },
  { key: 'post', name: 'Write a post', label: 'Write a post', url: 'https://abvpconnect.org/community/new' },
  { key: 'reels', name: 'Watch reels', label: 'Watch reels', url: 'https://abvpconnect.org/reels' },
  { key: 'live', name: 'Watch live', label: 'Watch live', url: 'https://abvpconnect.org/live' },
  { key: 'events', name: 'See events', label: 'See events', url: 'https://abvpconnect.org/events' },
  { key: 'profile', name: 'Complete profile', label: 'Complete your profile', url: 'https://abvpconnect.org/me/edit' },
  { key: 'qr', name: 'My QR code', label: 'Show my QR', url: 'https://abvpconnect.org/me/qr' },
  { key: 'custom', name: 'Custom link', label: '', url: '' },
]

function OfficialChat() {
  const [data, setData] = useState<{ members: number; push_on: boolean; items: Announcement[] } | null>(null)
  const [body, setBody] = useState('')
  const [link, setLink] = useState('')
  const [label, setLabel] = useState('')
  const [button, setButton] = useState('none')
  const [image, setImage] = useState<File | null>(null)
  const [preview, setPreview] = useState<string | null>(null)
  const pickRef = useRef<HTMLInputElement>(null)
  const [notify, setNotify] = useState(true)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<unknown>(null)

  const load = useCallback(async () => {
    try { setData((await api.get<typeof data & object>('/admin/chat/announcements')).data); setError(null) } catch (e) { setError(e) }
  }, [])
  useEffect(() => { load() }, [load])

  const choose = (key: string) => {
    setButton(key)
    const b = BUTTONS.find((x) => x.key === key)
    if (b && key !== 'custom') { setLink(b.url); setLabel(b.label) } else if (key === 'custom') { setLink(''); setLabel('') }
  }

  const pick = (f: File | undefined) => {
    if (!f) return
    if (f.size > 8 * 1024 * 1024) { setError(new Error('The picture must be under 8 MB.')); return }
    if (preview) URL.revokeObjectURL(preview)
    setImage(f); setPreview(URL.createObjectURL(f))
  }

  const clearPicture = () => { if (preview) URL.revokeObjectURL(preview); setImage(null); setPreview(null) }

  const send = async () => {
    if (!body.trim()) return
    if (!confirm(`Send this to every member${data ? ` (${data.members.toLocaleString('en-IN')})` : ''}${notify ? ' and notify their phones' : ''}? They can read it but not reply.`)) return
    setBusy(true)
    try {
      const form = new FormData()
      form.append('body', body)
      if (link.trim()) { form.append('link_url', link.trim()); if (label.trim()) form.append('link_label', label.trim()) }
      form.append('notify', notify ? '1' : '0')
      if (image) form.append('image', image)
      await api.post('/admin/chat/announcements', form)
      setBody(''); setLink(''); setLabel(''); setButton('none'); clearPicture()
      await load()
    } catch (e) { setError(e) } finally { setBusy(false) }
  }

  const remove = async (a: Announcement) => {
    if (!confirm('Delete this message for everyone?')) return
    try { await api.del(`/admin/chat/announcements/${a.id}`); await load() } catch (e) { setError(e) }
  }

  return (
    <div className="card" style={{ marginBottom: 20 }}>
      <h2 style={{ margin: 0 }}>ABVP Connect updates</h2>
      <p className="muted" style={{ margin: '4px 0 14px' }}>
        A one-way chat pinned at the top of every member's messages. Use it for new app versions, circulars and events. Members can open the link but cannot reply.
      </p>
      {error != null && <ErrorBox error={error} />}

      <div style={{ display: 'grid', gap: 10 }}>
        <div className="field">
          <label htmlFor="oc-body">Message</label>
          <textarea id="oc-body" className="input" rows={4} maxLength={2000} value={body} onChange={(e) => setBody(e.target.value)}
            placeholder="A new version of ABVP Connect is out, with chat and the membership card. Update from the store." />
        </div>
        <div className="field">
          <label htmlFor="oc-button">Button (optional)</label>
          <select id="oc-button" className="input" value={button} onChange={(e) => choose(e.target.value)}>
            {BUTTONS.map((b) => <option key={b.key} value={b.key}>{b.name}</option>)}
          </select>
          {button !== 'none' && button !== 'custom' && (
            <small className="muted">Opens {button === 'update' ? 'the Play Store or App Store' : 'that screen in the app'}. You can change the button text below.</small>
          )}
        </div>
        {button !== 'none' && (
          <div style={{ display: 'grid', gap: 10, gridTemplateColumns: 'minmax(0, 2fr) minmax(0, 1fr)' }}>
            <div className="field">
              <label htmlFor="oc-link">Link</label>
              <input id="oc-link" className="input" type="url" value={link} onChange={(e) => { setLink(e.target.value); if (button !== 'custom') setButton('custom') }} placeholder="https://abvpconnect.org/app" />
            </div>
            <div className="field">
              <label htmlFor="oc-label">Button text</label>
              <input id="oc-label" className="input" maxLength={40} value={label} onChange={(e) => setLabel(e.target.value)} placeholder="Open link" />
            </div>
          </div>
        )}
        <div className="field">
          <label>Picture (optional)</label>
          <input ref={pickRef} type="file" accept="image/jpeg,image/png,image/webp" hidden onChange={(e) => { pick(e.target.files?.[0]); e.target.value = '' }} />
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 10, alignItems: 'center' }}>
            <button type="button" className="btn" onClick={() => pickRef.current?.click()}>{image ? 'Change picture' : 'Add picture'}</button>
            {image && <button type="button" className="btn ghost" onClick={clearPicture}>Remove</button>}
            {image && <span className="muted" style={{ fontSize: 13 }}>{image.name}</span>}
          </div>
          {preview && <img src={preview} alt="" style={{ marginTop: 8, maxWidth: 280, maxHeight: 220, borderRadius: 12, objectFit: 'cover', border: '1px solid var(--line)' }} />}
        </div>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 14, alignItems: 'center', justifyContent: 'space-between' }}>
          <label className="check" style={{ margin: 0 }}>
            <input type="checkbox" checked={notify} onChange={(e) => setNotify(e.target.checked)} />
            <span>Also send a phone notification{data && !data.push_on ? ' (notifications are not set up)' : ''}</span>
          </label>
          <button className="btn primary" disabled={busy || !body.trim()} onClick={send}>
            {busy ? 'Sending…' : `Send to all members${data ? ` (${data.members.toLocaleString('en-IN')})` : ''}`}
          </button>
        </div>
      </div>

      {data && data.items.length > 0 && (
        <div style={{ marginTop: 18, display: 'grid', gap: 10 }}>
          <h3 style={{ margin: 0 }}>Sent</h3>
          {data.items.map((a) => (
            <div key={a.id} style={{ border: '1px solid var(--line)', borderRadius: 12, padding: 12 }}>
              {a.image_url && <img src={a.image_url} alt="" loading="lazy" style={{ display: 'block', maxWidth: 240, maxHeight: 180, borderRadius: 10, objectFit: 'cover', marginBottom: 8 }} />}
              <div style={{ whiteSpace: 'pre-wrap' }}>{a.body}</div>
              {a.link_url && (
                <a href={a.link_url} target="_blank" rel="noreferrer" style={{ display: 'inline-block', marginTop: 6 }}>{a.link_label ?? 'Open link'}: {a.link_url}</a>
              )}
              <div className="muted" style={{ display: 'flex', flexWrap: 'wrap', gap: 14, marginTop: 8, fontSize: 13, alignItems: 'center' }}>
                <span>{fmtTime(a.at)}{a.sent_by ? `, by ${a.sent_by}` : ''}</span>
                <span>Seen by {a.seen.toLocaleString('en-IN')}</span>
                {a.notified && <span>Notified {a.pushed.toLocaleString('en-IN')} phones</span>}
                <button className="btn ghost" style={{ marginLeft: 'auto' }} onClick={() => remove(a)}>Delete</button>
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  )
}
