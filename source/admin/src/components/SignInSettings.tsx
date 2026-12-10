import { useEffect, useState, type FormEvent } from 'react'
import { api, ApiError } from '../api'
import { useAuth } from '../auth'
import { useFetch } from '../useFetch'
import { ErrorBox, Skeleton } from './ui'

type Driver = 'msg91' | 'twofactor' | 'smsalert' | 'log'

interface SignIn {
  otp_enabled: boolean
  verify_signup?: boolean
  sms_driver: Driver
  msg91: { template_id: string | null; key_hint: string | null; has_key: boolean }
  twofactor: { template: string | null; key_hint: string | null; has_key: boolean }
  smsalert: { sender: string | null; text: string | null; key_hint: string | null; has_key: boolean }
  google_enabled: boolean
  admins_with_password: number
}

/** Settings → Sign-in: switch sign-in with a mobile code on or off, and choose how codes are sent. */
export default function SignInSettings() {
  const { me } = useAuth()
  const { data, error, reload } = useFetch<SignIn>('/admin/settings/sign-in')
  const [otp, setOtp] = useState(true)
  const [verifySignup, setVerifySignup] = useState(false)
  const [driver, setDriver] = useState<Driver>('log')
  const [key, setKey] = useState('')
  const [template, setTemplate] = useState('')
  const [tfKey, setTfKey] = useState('')
  const [tfTemplate, setTfTemplate] = useState('')
  const [saKey, setSaKey] = useState('')
  const [saSender, setSaSender] = useState('')
  const [saText, setSaText] = useState('')
  const [testTo, setTestTo] = useState('')
  const [busy, setBusy] = useState<'save' | 'test' | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')

  useEffect(() => {
    if (!data) return
    setOtp(data.otp_enabled); setVerifySignup(!!data.verify_signup); setDriver(data.sms_driver); setTemplate(data.msg91.template_id ?? ''); setTfTemplate(data.twofactor?.template ?? ''); setSaSender(data.smsalert?.sender ?? ''); setSaText(data.smsalert?.text ?? '')
  }, [data])

  if (!data) return <section className="card settings-card"><h3 style={{ margin: 0 }}>Sign-in</h3><ErrorBox error={error} />{!error && <Skeleton rows={4} />}</section>

  const changed = otp !== data.otp_enabled || verifySignup !== !!data.verify_signup || driver !== data.sms_driver || key !== '' || template !== (data.msg91.template_id ?? '') || tfKey !== '' || tfTemplate !== (data.twofactor?.template ?? '') || saKey !== '' || saSender !== (data.smsalert?.sender ?? '') || saText !== (data.smsalert?.text ?? '')
  const lockRisk = !otp && !me?.has_password

  async function save(e: FormEvent) {
    e.preventDefault()
    setBusy('save'); setErr(null); setMsg('')
    try {
      await api.put('/admin/settings/sign-in', { otp_enabled: otp, verify_signup: verifySignup, sms_driver: driver, msg91_key: key || undefined, msg91_template: template || undefined, twofactor_key: tfKey || undefined, twofactor_template: tfTemplate, smsalert_key: saKey || undefined, smsalert_sender: saSender, smsalert_text: saText })
      setKey(''); setTfKey(''); setSaKey(''); setMsg('Saved.'); reload()
    } catch (x) { setErr(x) } finally { setBusy(null) }
  }

  async function test() {
    setBusy('test'); setErr(null); setMsg('')
    try {
      const r = await api.post<{ message: string }>('/admin/settings/sign-in/test-sms', { mobile: testTo, driver, msg91_key: key || undefined, msg91_template: template || undefined, twofactor_key: tfKey || undefined, twofactor_template: tfTemplate || undefined, smsalert_key: saKey || undefined, smsalert_sender: saSender || undefined, smsalert_text: saText || undefined })
      setMsg(r.data.message)
    } catch (x) { setErr(x) } finally { setBusy(null) }
  }

  return (
    <form className="card settings-card" onSubmit={save}>
      <div className="settings-head">
        <div>
          <h3 style={{ margin: 0 }}>Sign-in</h3>
          <p className="muted" style={{ margin: '4px 0 0' }}>How members and admins sign in to the app, the website and this panel.</p>
        </div>
        <span className={`pill ${data.otp_enabled ? (data.sms_driver !== 'log' ? 'info' : 'mute') : 'bad'}`}>
          {!data.otp_enabled ? 'Codes off' : data.sms_driver === 'msg91' ? 'SMS · MSG91' : data.sms_driver === 'twofactor' ? 'SMS · 2Factor' : data.sms_driver === 'smsalert' ? 'SMS · SMS Alert' : 'Codes in server log'}
        </span>
      </div>

      <div className="toggle-row">
        <div>
          <b>Sign in with a code on mobile (OTP)</b>
          <p className="muted" style={{ margin: '2px 0 0', fontSize: 13.5 }}>A 6-digit code by SMS. New members also need it to sign up.</p>
        </div>
        <button type="button" role="switch" aria-checked={otp} aria-label="Sign in with a code on mobile" className={`switch ${otp ? 'on' : ''}`} onClick={() => setOtp(!otp)}><i /></button>
      </div>
      {!otp && (
        <div className={lockRisk ? 'error' : 'hint-box'} role="status">
          {lockRisk
            ? 'Set your own password under My account first – otherwise you could lock yourself out.'
            : `With codes off, only password${data.google_enabled ? ' and Google sign-in work' : ' sign-in works'}. Members without a password cannot sign in or sign up on the app and website. ${data.admins_with_password} admin${data.admins_with_password === 1 ? ' has' : 's have'} a password.`}
        </div>
      )}

      <div className="toggle-row">
        <div>
          <b>Verify the mobile number at sign-up</b>
          <p className="muted" style={{ margin: '2px 0 0', fontSize: 13.5 }}>
            {otp
              ? 'Always on while sign-in with a code is on: new accounts confirm their mobile with the SMS code.'
              : 'New accounts – with a password, Google or Apple – confirm their mobile with a 6-digit SMS code before the account is made. Sign-in stays with password, Google or Apple.'}
          </p>
        </div>
        <button type="button" role="switch" aria-checked={otp || verifySignup} aria-label="Verify the mobile number at sign-up" disabled={otp}
          className={`switch ${otp || verifySignup ? 'on' : ''}`} onClick={() => setVerifySignup(!verifySignup)}><i /></button>
      </div>
      {!otp && verifySignup && driver === 'log' && (
        <div className="error" role="status">Choose how SMS is sent below (MSG91, 2Factor or SMS Alert). Until then sign-up works without a code.</div>
      )}

      {(otp || verifySignup) && (
        <>
          <div className="choice-grid" role="radiogroup" aria-label="How codes are sent">
            <label className={`choice ${driver === 'msg91' ? 'on' : ''}`}>
              <input type="radio" name="sms" checked={driver === 'msg91'} onChange={() => setDriver('msg91')} />
              <b>SMS through MSG91</b>
              <span className="muted">Real SMS to every phone. Needs an MSG91 account and a DLT-approved OTP template.</span>
            </label>
            <label className={`choice ${driver === 'twofactor' ? 'on' : ''}`}>
              <input type="radio" name="sms" checked={driver === 'twofactor'} onChange={() => setDriver('twofactor')} />
              <b>SMS through 2Factor</b>
              <span className="muted">Real SMS through 2factor.in. Needs a 2Factor API key and an approved OTP SMS template.</span>
            </label>
            <label className={`choice ${driver === 'smsalert' ? 'on' : ''}`}>
              <input type="radio" name="sms" checked={driver === 'smsalert'} onChange={() => setDriver('smsalert')} />
              <b>SMS through SMS Alert</b>
              <span className="muted">Real SMS through smsalert.co.in. Only the API key is needed; sender ID and message are optional.</span>
            </label>
            <label className={`choice ${driver === 'log' ? 'on' : ''}`}>
              <input type="radio" name="sms" checked={driver === 'log'} onChange={() => setDriver('log')} />
              <b>Testing: server log</b>
              <span className="muted">No SMS is sent. Codes are written to api/storage/logs/laravel.log for your technical team.</span>
            </label>
          </div>
          {driver === 'msg91' && (
            <div className="settings-fields">
              <div className="field">
                <label htmlFor="m-key">MSG91 auth key</label>
                <input id="m-key" className="input" type="password" autoComplete="off" value={key} onChange={(e) => setKey(e.target.value.trim())}
                  placeholder={data.msg91.has_key ? `Saved (${data.msg91.key_hint}) – type only to replace` : 'From MSG91 → API → Auth key'} />
              </div>
              <div className="field">
                <label htmlFor="m-tpl">OTP template ID</label>
                <input id="m-tpl" className="input" autoComplete="off" value={template} onChange={(e) => setTemplate(e.target.value.trim())} placeholder="From MSG91 → Flow / Templates" />
                <small className="muted">The template's message must contain the variable <code>##otp##</code>.</small>
              </div>
              <div className="field">
                <label htmlFor="m-test">Send a test SMS to</label>
                <div style={{ display: 'flex', gap: 8 }}>
                  <input id="m-test" className="input" inputMode="tel" placeholder="98480 12345" value={testTo} onChange={(e) => setTestTo(e.target.value)} />
                  <button type="button" className="btn" disabled={!!busy || testTo.replace(/\D/g, '').length < 10 || (!key && !data.msg91.has_key) || !template} onClick={test}>{busy === 'test' ? 'Sending…' : 'Send test'}</button>
                </div>
              </div>
            </div>
          )}
          {driver === 'twofactor' && (
            <div className="settings-fields">
              <div className="field">
                <label htmlFor="tf-key">2Factor API key</label>
                <input id="tf-key" className="input" type="password" autoComplete="off" value={tfKey} onChange={(e) => setTfKey(e.target.value.trim())}
                  placeholder={data.twofactor?.has_key ? `Saved (${data.twofactor.key_hint}) – type only to replace` : 'From 2factor.in → Dashboard → API key'} />
              </div>
              <div className="field">
                <label htmlFor="tf-tpl">OTP SMS template name</label>
                <input id="tf-tpl" className="input" autoComplete="off" value={tfTemplate} onChange={(e) => setTfTemplate(e.target.value.trim())} placeholder="e.g. ABVPOTP" />
                <small className="muted">Required. Without an approved OTP SMS template 2Factor sends a <b>voice call</b> instead of a text. Create it in the 2Factor dashboard (SMS → OTP templates) with your DLT-registered sender ID and template, wait for approval, then type its exact name here.</small>
              </div>
              <div className="field">
                <label htmlFor="tf-test">Send a test SMS to</label>
                <div style={{ display: 'flex', gap: 8 }}>
                  <input id="tf-test" className="input" inputMode="tel" placeholder="98480 12345" value={testTo} onChange={(e) => setTestTo(e.target.value)} />
                  <button type="button" className="btn" disabled={!!busy || testTo.replace(/\D/g, '').length < 10 || (!tfKey && !data.twofactor?.has_key) || !tfTemplate} onClick={test}>{busy === 'test' ? 'Sending…' : 'Send test'}</button>
                </div>
              </div>
            </div>
          )}
          {driver === 'smsalert' && (
            <div className="settings-fields">
              <div className="field">
                <label htmlFor="sa-key">SMS Alert API key</label>
                <input id="sa-key" className="input" type="password" autoComplete="off" value={saKey} onChange={(e) => setSaKey(e.target.value.trim())}
                  placeholder={data.smsalert?.has_key ? `Saved (${data.smsalert.key_hint}) – type only to replace` : 'From SMS Alert → Developers / API key'} />
              </div>
              <div className="field">
                <label htmlFor="sa-sender">Sender ID (optional)</label>
                <input id="sa-sender" className="input mono" autoComplete="off" maxLength={11} value={saSender} onChange={(e) => setSaSender(e.target.value.trim())} placeholder="e.g. ABVPCN" />
                <small className="muted">Leave empty to use SMS Alert's demo sender <code>CVDEMO</code>. With DLT registration, enter your approved header.</small>
              </div>
              <div className="field">
                <label htmlFor="sa-text">OTP message (optional)</label>
                <textarea id="sa-text" className="input" rows={3} value={saText} onChange={(e) => setSaText(e.target.value)} placeholder="{otp} is your ABVP Connect verification code. Do not share it with anyone." />
                <small className="muted">Leave empty for the message shown above. With DLT registration it must match your approved template word for word; <code>{'{otp}'}</code> is replaced with the code.</small>
                {saText && !saText.includes('{otp}') && <small className="bad-text">Add {'{otp}'} where the code goes.</small>}
              </div>
              <div className="field">
                <label htmlFor="sa-test">Send a test SMS to</label>
                <div style={{ display: 'flex', gap: 8 }}>
                  <input id="sa-test" className="input" inputMode="tel" placeholder="98480 12345" value={testTo} onChange={(e) => setTestTo(e.target.value)} />
                  <button type="button" className="btn" disabled={!!busy || testTo.replace(/\D/g, '').length < 10 || (!saKey && !data.smsalert?.has_key) || (!!saText && !saText.includes('{otp}'))} onClick={test}>{busy === 'test' ? 'Sending…' : 'Send test'}</button>
                </div>
              </div>
            </div>
          )}
          {driver === 'log' && <div className="hint-box">Use this only while testing. Switch to MSG91, 2Factor or SMS Alert before members start signing in.</div>}
        </>
      )}

      {msg && <div className="notice" role="status">{msg}</div>}
      <ErrorBox error={err instanceof ApiError || err instanceof Error ? err : null} />
      <div><button className="btn primary" disabled={!!busy || !changed || lockRisk}>{busy === 'save' ? 'Saving…' : 'Save'}</button></div>
      <p className="muted" style={{ fontSize: 12.5, margin: 0 }}>Password sign-in is always on for anyone who has set a password. Google sign-in is {data.google_enabled ? 'on' : 'off (set GOOGLE_CLIENT_IDS on the server)'}.</p>
    </form>
  )
}
