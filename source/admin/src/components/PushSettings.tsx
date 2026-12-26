import { useState } from 'react'
import { api } from '../api'
import { fmtNum } from '../format'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface Push { enabled: boolean; project_id: string | null; client_email: string | null; devices: number; people: number; app_project_id: string | null }

/**
 * Push notifications: paste the Firebase service-account key once. Then every notification
 * (announcements, team chat, help replies, team added, approvals…) also reaches phones with the app closed.
 */
export default function PushSettings() {
  const { data, error, reload } = useFetch<Push>('/admin/push')
  const [key, setKey] = useState('')
  const [busy, setBusy] = useState<'' | 'save' | 'test' | 'off'>('')
  const [msg, setMsg] = useState('')
  const [err, setErr] = useState<unknown>(null)

  async function save(off = false) {
    setBusy(off ? 'off' : 'save'); setErr(null); setMsg('')
    try { await api.put('/admin/push', { service_account: off ? null : key }); setKey(''); setMsg(off ? 'Push notifications are off.' : 'Saved. Press “Send test push to me”.'); reload() } catch (x) { setErr(x) } finally { setBusy('') }
  }
  async function test() {
    setBusy('test'); setErr(null); setMsg('')
    try { const r = await api.post<{ sent: number; failed: number; removed?: number; reason?: string | null; phones?: number }>('/admin/push/test'); setMsg(r.data.sent ? `Google accepted it for ${r.data.sent} phone${r.data.sent === 1 ? '' : 's'}${r.data.failed ? ` (${r.data.failed} refused: ${r.data.reason ?? 'unknown'})` : ''}. If nothing arrives, the phone is blocking it: check the phone's notification settings for ABVP Connect and battery saver.` : `Google refused all ${r.data.failed} phone${r.data.failed === 1 ? '' : 's'}${r.data.removed ? ` (${r.data.removed} old phone${r.data.removed === 1 ? '' : 's'} removed – open the app again to re-register)` : ''}. Google said: ${r.data.reason ?? 'no reason given'}`) } catch (x) { setErr(x) } finally { setBusy('') }
  }

  return (
    <section className="card settings-card">
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Push notifications</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>Phone alerts even when the app is closed: announcements, team chat, help replies, “added to a team”, approvals.</p>
        </div>
        {data && <span className={`pill ${data.enabled ? 'ok' : 'mute'}`}>{data.enabled ? 'On' : 'Off'}</span>}
      </div>
      <ErrorBox error={error ?? err} />
      {!data && !error && <Skeleton rows={3} />}
      {data && (
        <>
          <div className="seo-counts" style={{ gridTemplateColumns: 'repeat(2, minmax(0,1fr))' }}>
            <div><b>{fmtNum(data.people)}</b><span>People with alerts on</span></div>
            <div><b>{fmtNum(data.devices)}</b><span>Phones</span></div>
          </div>
          {data.enabled && <p className="muted" style={{ fontSize: 13, margin: 0 }}>Firebase project <b>{data.project_id}</b> · {data.client_email}</p>}
          <div className="field">
            <label htmlFor="push-key">{data.enabled ? 'Replace the service-account key' : 'Firebase service-account key (JSON)'}</label>
            <textarea id="push-key" className="input mono" rows={4} placeholder='{"type": "service_account", "project_id": "…", "private_key": "…", "client_email": "…"}' value={key} onChange={(e) => setKey(e.target.value)} />
            <small className="muted">Firebase console → ⚙ Project settings → <b>Service accounts</b> → <b>Generate new private key</b> → open the downloaded file and paste everything here. It is stored encrypted and never shown again. Use the same project as the app{data.app_project_id ? ` (${data.app_project_id})` : ''}.</small>
          </div>
          <div style={{ display: 'flex', gap: 8, flexWrap: 'wrap' }}>
            <button className="btn primary" disabled={!!busy || key.trim().length < 100} onClick={() => save()}>{busy === 'save' ? 'Saving…' : 'Save key'}</button>
            <button className="btn" disabled={!!busy || !data.enabled} onClick={test}>{busy === 'test' ? 'Sending…' : 'Send test push to me'}</button>
            {data.enabled && <button className="btn ghost" disabled={!!busy} onClick={() => { if (confirm('Turn push notifications off?')) save(true) }}>Turn off</button>}
          </div>
          {msg && <div className="notice" role="status">{msg}</div>}
        </>
      )}
    </section>
  )
}
