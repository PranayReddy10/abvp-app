import { useEffect, useState, type FormEvent } from 'react'
import { api } from '../api'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

interface W {
  enabled: boolean; ready: boolean; phone_number_id: string | null; token_set: boolean
  template: string | null; language: string; sms_fallback: boolean
  waba_id: string | null; messaging_ready: boolean; app_secret_set: boolean; webhook_url: string; webhook_token: string | null
}

/** Settings → Sign-in & members → WhatsApp codes: every mobile code goes on WhatsApp instead of SMS. */
export default function WhatsAppSettings() {
  const { data, error, reload } = useFetch<W>('/admin/settings/whatsapp')
  const [f, setF] = useState({ enabled: false, phone_number_id: '', token: '', template: '', language: 'en', waba_id: '', app_secret: '' })
  const [to, setTo] = useState('')
  const [busy, setBusy] = useState<'save' | 'test' | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')
  const [help, setHelp] = useState(false)
  useEffect(() => {
    if (data) setF({ enabled: data.enabled, phone_number_id: data.phone_number_id ?? '', token: '', template: data.template ?? '', language: data.language || 'en', waba_id: data.waba_id ?? '', app_secret: '' })
  }, [data])

  if (!data) return <section className="card settings-card"><h3 style={{ margin: 0 }}>WhatsApp codes</h3><ErrorBox error={error} />{!error && <Skeleton rows={4} />}</section>

  const body = (enabled: boolean) => ({
    enabled, phone_number_id: f.phone_number_id.trim() || null, template: f.template.trim() || null,
    language: f.language.trim() || 'en', ...(f.token.trim() ? { token: f.token.trim() } : {}),
    waba_id: f.waba_id.trim() || null, ...(f.app_secret.trim() ? { app_secret: f.app_secret.trim() } : {}),
  })
  async function save(e?: FormEvent, enabled = f.enabled) {
    e?.preventDefault()
    setBusy('save'); setErr(null); setMsg('')
    try { await api.put('/admin/settings/whatsapp', body(enabled)); setMsg(enabled ? 'Saved. Codes now go on WhatsApp.' : 'Saved. Codes go by SMS.'); reload() }
    catch (x) { setErr(x) } finally { setBusy(null) }
  }
  async function test() {
    setBusy('test'); setErr(null); setMsg('')
    try {
      const r = await api.post<{ message: string }>('/admin/settings/whatsapp/test', {
        mobile: to, phone_number_id: f.phone_number_id.trim() || null, template: f.template.trim() || null,
        language: f.language.trim() || null, ...(f.token.trim() ? { token: f.token.trim() } : {}),
      })
      setMsg(r.data.message)
    } catch (x) { setErr(x) } finally { setBusy(null) }
  }

  return (
    <form className="card settings-card" onSubmit={save}>
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>WhatsApp codes</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>When on, every code for a mobile number (sign-in, sign-up check, forgot password, profile check, admin two-step) arrives on WhatsApp with a <b>Copy code</b> button instead of an SMS. No DLT registration needed.</p>
        </div>
        <span className={`pill ${data.ready ? 'ok' : 'warn'}`}>{data.ready ? 'On' : 'Off'}</span>
      </div>

      <label className="toolbar" style={{ gap: 10, cursor: 'pointer' }}>
        <input type="checkbox" style={{ width: 18, height: 18, accentColor: '#E8650C' }} checked={f.enabled} onChange={(e) => setF({ ...f, enabled: e.target.checked })} />
        <span><b>Send codes on WhatsApp</b> <span className="muted">{data.sms_fallback ? '– if WhatsApp fails, the code goes by SMS.' : '– SMS is not set up, so there is no fallback.'}</span></span>
      </label>

      <div className="settings-fields">
        <div className="field"><label htmlFor="wa-id">Phone number ID</label>
          <input id="wa-id" className="input mono" inputMode="numeric" placeholder="1234567890123456" value={f.phone_number_id} onChange={(e) => setF({ ...f, phone_number_id: e.target.value.replace(/\D/g, '') })} />
          <small className="muted">Meta → WhatsApp → API Setup → “Phone number ID” (not the phone number).</small></div>
        <div className="field"><label htmlFor="wa-tok">Access token</label>
          <input id="wa-tok" className="input mono" type="password" autoComplete="off" placeholder={data.token_set ? 'Saved – type a new one to replace it' : 'EAAG… (permanent System User token)'} value={f.token} onChange={(e) => setF({ ...f, token: e.target.value })} />
          <small className="muted">Stored encrypted and never shown again.</small></div>
        <div style={{ display: 'grid', gridTemplateColumns: '2fr 1fr', gap: 12 }}>
          <div className="field"><label htmlFor="wa-tpl">Template name</label>
            <input id="wa-tpl" className="input mono" placeholder="abvp_login_code" value={f.template} onChange={(e) => setF({ ...f, template: e.target.value.toLowerCase().replace(/[^a-z0-9_]/g, '') })} /></div>
          <div className="field"><label htmlFor="wa-lang">Language</label>
            <input id="wa-lang" className="input mono" placeholder="en" value={f.language} onChange={(e) => setF({ ...f, language: e.target.value.trim() })} /></div>
        </div>
      </div>

      <div className="settings-fields" style={{ borderTop: '1px solid var(--line, #eee)', paddingTop: 12 }}>
        <div>
          <b>WhatsApp messages</b> <span className={`pill ${data.messaging_ready ? 'ok' : 'mute'}`}>{data.messaging_ready ? 'Ready' : 'Not set up'}</span>
          <p className="muted" style={{ margin: '4px 0 0', fontSize: 13 }}>For announcements from <b>WhatsApp messages</b> in the menu. Uses the phone number ID and token above.</p>
        </div>
        <div className="field"><label htmlFor="wa-waba">WhatsApp Business Account ID</label>
          <input id="wa-waba" className="input mono" inputMode="numeric" placeholder="1407171760982012" value={f.waba_id} onChange={(e) => setF({ ...f, waba_id: e.target.value.replace(/\D/g, '') })} />
          <small className="muted">WhatsApp Manager → Account tools → Business account settings (the number under the account name). Its approved templates appear in WhatsApp messages.</small></div>
        <div className="field"><label>Delivery reports (webhook)</label>
          <div className="mono" style={{ fontSize: 12.5, wordBreak: 'break-all' }}>Callback URL: {data.webhook_url}<br />Verify token: {data.webhook_token ?? 'made when you press Save'}</div>
          <small className="muted">Meta app → WhatsApp → Configuration → Webhook → Edit: paste these two, then subscribe to <b>messages</b>. Shows delivered / read / failed for each message and stops sending to anyone who replies STOP.</small></div>
        <div className="field"><label htmlFor="wa-sec">App secret <span className="muted" style={{ fontWeight: 500 }}>(for the webhook)</span></label>
          <input id="wa-sec" className="input mono" type="password" autoComplete="off" placeholder={data.app_secret_set ? 'Saved – type a new one to replace it' : 'Meta app → App settings → Basic → App secret'} value={f.app_secret} onChange={(e) => setF({ ...f, app_secret: e.target.value.trim() })} />
          <small className="muted">Proves reports really come from Meta. Stored encrypted.</small></div>
      </div>

      <button type="button" className="btn small" style={{ justifySelf: 'start' }} onClick={() => setHelp(!help)}>{help ? 'Hide' : 'Show'} setup steps</button>
      {help && <div className="help-box">
        <ol>
          <li>At <b>business.facebook.com</b>, create or open your business (ABVP Connect) and verify it under Settings → Business info.</li>
          <li>At <b>developers.facebook.com</b> → My Apps → Create app → <b>Business</b> type → add <b>WhatsApp</b>.</li>
          <li>WhatsApp → API Setup → <b>Add phone number</b>: a number not used on the WhatsApp app, display name “ABVP Connect”. Copy its <b>Phone number ID</b> here.</li>
          <li>WhatsApp Manager → Message templates → <b>Create template</b> → category <b>Authentication</b> → <b>Copy code</b>. Name it e.g. <span className="mono">abvp_login_code</span>, language English, tick “Add security recommendation” and set expiry to 10 minutes. Submit; approval usually takes minutes.</li>
          <li>Business settings → Users → <b>System users</b> → Add (Admin) → Add assets: your app and WhatsApp account (full control) → <b>Generate token</b> with <span className="mono">whatsapp_business_messaging</span> and <span className="mono">whatsapp_business_management</span>, expiry <b>Never</b>. Paste it above.</li>
          <li>WhatsApp → API Setup → add a <b>payment method</b> (authentication messages are charged per message).</li>
          <li>Fill in the template name, press <b>Send test</b> to your own number, then switch on and Save.</li>
        </ol>
      </div>}

      <div className="field"><label htmlFor="wa-to">Send a test code (123456) to</label>
        <div style={{ display: 'flex', gap: 8 }}>
          <input id="wa-to" className="input mono" inputMode="tel" placeholder="98765 43210" value={to} onChange={(e) => setTo(e.target.value)} />
          <button type="button" className="btn" disabled={busy !== null || to.replace(/\D/g, '').length < 10} onClick={test}>{busy === 'test' ? 'Sending…' : 'Send test'}</button>
        </div>
      </div>
      <ErrorBox error={err} />
      {msg && <div className="pill ok" style={{ justifySelf: 'start' }}>{msg}</div>}
      <div><button className="btn primary" disabled={busy !== null}>{busy === 'save' ? 'Saving…' : 'Save'}</button></div>
    </form>
  )
}
