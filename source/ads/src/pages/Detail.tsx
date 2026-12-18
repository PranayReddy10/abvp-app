import { useCallback, useEffect, useState } from 'react'
import { Link, useLocation, useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { api, type Promotion } from '../api'
import { AdPreview, ErrorBox, KIND_ICON, StatusChip, day, num, rupees } from '../lib'
import { payFor } from '../pay'

export default function Detail() {
  const { id } = useParams()
  const [qs, setQs] = useSearchParams()
  const loc = useLocation()
  const nav = useNavigate()
  const [p, setP] = useState<Promotion | null>(null)
  const [err, setErr] = useState<unknown>((loc.state as { error?: string } | null)?.error ? new Error((loc.state as { error: string }).error) : null)
  const [busy, setBusy] = useState(false)
  const [checking, setChecking] = useState(!!qs.get('order_id'))

  const load = useCallback(() => api.get<Promotion>(`/promotions/${id}`).then(setP).catch(setErr), [id])

  useEffect(() => {
    if (qs.get('order_id')) {
      // Back from the payment page: ask the server to confirm with Cashfree.
      api.post<Promotion>(`/promotions/${id}/verify`).then(setP).catch(setErr).finally(() => {
        setChecking(false); setQs({}, { replace: true })
      })
    } else load()
  }, [id]) // eslint-disable-line react-hooks/exhaustive-deps

  if (!p) return err ? <ErrorBox error={err} /> : <p className="muted">{checking ? 'Confirming your payment…' : 'Loading…'}</p>

  const pay = async () => { setBusy(true); setErr(null); try { await payFor(p.id) } catch (e) { setErr(e); setBusy(false) } }
  const remove = async () => {
    if (!confirm('Delete this unpaid promotion?')) return
    setBusy(true)
    try { await api.del(`/promotions/${p.id}`); nav('/') } catch (e) { setErr(e); setBusy(false) }
  }
  const ctr = p.impressions ? ((p.clicks / p.impressions) * 100).toFixed(1) : '0'
  const progress = p.views_total ? Math.min(100, Math.round((p.impressions / p.views_total) * 100)) : 0

  return (
    <>
      <Link to="/" className="back muted small">← All promotions</Link>
      <div className="row between head">
        <div className="row gap-s"><span className="kicon">{KIND_ICON[p.kind] ?? '📣'}</span><h1>{p.kind_label}</h1><StatusChip p={p} /></div>
      </div>
      <ErrorBox error={err} />

      {p.status === 'unpaid' && (
        <div className="card note amber">
          <b>Not paid yet.</b> Pay to send it for checking.
          <div className="row gap-s"><button className="btn primary" disabled={busy} onClick={pay}>{busy ? 'Opening…' : `Pay ${rupees(p.amount_rupees)}`}</button>
            <button className="btn ghost" disabled={busy} onClick={remove}>Delete</button></div>
        </div>
      )}
      {p.status === 'in_review' && <div className="card note blue"><b>Paid — being checked.</b> The ABVP Connect team usually approves promotions within a day. You get a notification when it goes live.</div>}
      {p.status === 'rejected' && (
        <div className="card note red"><b>Not approved.</b> {p.review_note}
          <div className="small">{p.payment_status === 'refunded' ? `${rupees(p.amount_rupees)} was refunded on ${day(p.refunded_at)}. It reaches your account in 5–7 working days.` : 'Your refund is being processed.'}</div>
        </div>
      )}

      <div className="split">
        <div>
          {p.kind !== 'tag' && (
            <div className="stats">
              <div className="card stat"><b>{num(p.impressions)}</b><span>Views</span></div>
              <div className="card stat"><b>{num(p.clicks)}</b><span>Taps</span></div>
              <div className="card stat"><b>{ctr}%</b><span>Tap rate</span></div>
            </div>
          )}
          {p.kind !== 'tag' && p.views_total ? (
            <div className="card">
              <div className="row between small"><span>Delivered</span><span className="muted">{num(p.impressions)} / {num(p.views_total)} views</span></div>
              <div className="bar"><span style={{ width: `${progress}%` }} /></div>
            </div>
          ) : null}
          <div className="card">
            <dl className="review">
              <dt>Budget</dt><dd>{rupees(p.per_day)} × {p.days} day{p.days === 1 ? '' : 's'} = <b>{rupees(p.amount_rupees)}</b></dd>
              {p.spent_rupees !== null && <><dt>Used so far</dt><dd>{rupees(p.spent_rupees)}</dd></>}
              {p.kind !== 'tag' && <><dt>Audience</dt><dd>{p.audience_states?.length ? p.audience_states.join(', ') : 'All of Bharat'}</dd></>}
              <dt>Runs</dt><dd>{p.starts_at ? `${day(p.starts_at)} – ${day(p.ends_at)}` : 'Starts when approved'}</dd>
              {p.paid_at && <><dt>Paid</dt><dd>{day(p.paid_at)}</dd></>}
              <dt>Created</dt><dd>{day(p.created_at)}</dd>
            </dl>
          </div>
        </div>
        <aside className="side"><span className="muted small">How it looks</span><AdPreview ad={p.preview} tag={p.kind === 'tag' ? p.tag_text : null} /></aside>
      </div>
    </>
  )
}
