import { useEffect, useMemo, useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { api, type Kind, type Options, type Preview, type Promotion } from '../api'
import { AdPreview, ErrorBox, Field, KIND_ICON, num, rupees } from '../lib'
import { payFor } from '../pay'

const CARD = ['link', 'business', 'app', 'event', 'birthday']
const STEPS = ['What', 'Details', 'Audience', 'Pay']

export default function New() {
  const nav = useNavigate()
  const [qs] = useSearchParams()
  const [o, setO] = useState<Options | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [step, setStep] = useState(0)
  const [kind, setKind] = useState<string>(qs.get('kind') ?? '')
  const [postId, setPostId] = useState<number | null>(qs.get('post') ? Number(qs.get('post')) : null)
  const [tag, setTag] = useState('')
  const [person, setPerson] = useState('')
  const [advertiser, setAdvertiser] = useState('')
  const [body, setBody] = useState('')
  const [link, setLink] = useState('')
  const [cta, setCta] = useState('Learn more')
  const [file, setFile] = useState<File | null>(null)
  const [states, setStates] = useState<string[]>([])
  const [choosing, setChoosing] = useState(false)
  const [picker, setPicker] = useState(false)
  const [perDay, setPerDay] = useState(0)
  const [days, setDays] = useState(3)
  const [start, setStart] = useState('')
  const [busy, setBusy] = useState(false)

  useEffect(() => {
    api.get<Options>('/promotions/options').then((x) => { setO(x); if (qs.get('kind')) setStep(1) }).catch(setErr)
  }, [qs])

  const k: Kind | undefined = o?.kinds.find((x) => x.key === kind)
  useEffect(() => { if (k && (perDay < k.min_per_day || !k.cpm)) setPerDay(k.min_per_day) }, [k]) // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    if (kind === 'birthday' && !body) setBody('Wishing you a very happy birthday! 🎉')
    if (kind === 'birthday') setCta('Send wishes')
    if (kind === 'event') setCta('Register')
    if (kind === 'app') setCta('Download')
  }, [kind]) // eslint-disable-line react-hooks/exhaustive-deps

  const preview = useMemo(() => (file ? URL.createObjectURL(file) : null), [file])
  useEffect(() => () => { if (preview) URL.revokeObjectURL(preview) }, [preview])

  if (err && !o) return <ErrorBox error={err} />
  if (!o) return <p className="muted">Loading…</p>
  if (!o.enabled) return <div className="card empty"><span className="big">⏳</span><h2>Promotions open soon</h2><p className="muted">The ABVP Connect team has not opened promotions yet.</p></div>

  const amount = perDay * days
  const views = k && k.cpm > 0 ? Math.floor((perDay * 1000) / k.cpm) : 0
  const post = o.posts.find((p) => p.id === postId)
  const pv: Preview = kind === 'post' && post
    ? { id: 0, kind, advertiser: o.me.name, body: post.body, media_type: post.is_video ? 'video' : 'image', media_url: post.thumb, link_url: null, cta_label: post.is_video ? 'Watch' : 'View post' }
    : kind === 'profile'
      ? { id: 0, kind, advertiser: o.me.name, body: o.me.username ? '@' + o.me.username : o.me.member_id, media_type: 'image', media_url: o.me.photo_url, link_url: null, cta_label: 'View profile' }
      : kind === 'birthday'
        ? { id: 0, kind, advertiser: '🎂 Birthday wishes', body: `${advertiser ? advertiser + ' — ' : ''}${body}`, media_type: file?.type.startsWith('video') ? 'video' : 'image', media_url: preview, link_url: null, cta_label: 'Send wishes' }
        : { id: 0, kind, advertiser: advertiser || o.me.name, body, media_type: file?.type.startsWith('video') ? 'video' : 'image', media_url: preview, link_url: /^https:\/\/.+\..+/.test(link) ? link : null, cta_label: cta }

  const detailsOk = kind === 'post' ? !!postId
    : kind === 'profile' ? true
      : kind === 'tag' ? tag.trim().length >= 2
        : kind === 'birthday' ? advertiser.trim().length >= 2 && body.trim().length > 0 && !!start
          : advertiser.trim().length >= 2 && body.trim().length > 0 && /^https:\/\/.+\..+/.test(link)
  const budgetOk = !!k && perDay >= k.min_per_day && days >= 1 && days <= o.max_days

  const submit = async () => {
    setBusy(true); setErr(null)
    try {
      const f = new FormData()
      f.append('kind', kind); f.append('per_day', String(perDay)); f.append('days', String(days))
      if (start) f.append('starts_on', start)
      states.forEach((s) => f.append('audience_states[]', s))
      if (kind === 'post' && postId) f.append('post_id', String(postId))
      if (kind === 'tag') f.append('tag_text', tag.trim())
      if (CARD.includes(kind)) {
        f.append('advertiser', advertiser.trim()); f.append('body', body.trim())
        if (kind !== 'birthday') { f.append('link_url', link.trim()); f.append('cta_label', cta) }
        if (file) f.append('media', file)
      }
      if (kind === 'birthday' && person.trim()) f.append('person', person.trim())
      const p = await api.post<Promotion>('/promotions', f)
      if (!o.payments_ready) { nav(`/promotions/${p.id}`); return }
      try { await payFor(p.id) } catch (e) { nav(`/promotions/${p.id}`, { state: { error: e instanceof Error ? e.message : '' } }) }
    } catch (e) { setErr(e); setBusy(false) }
  }

  return (
    <>
      <div className="row between head">
        <h1>Create a promotion</h1>
        <Link to="/" className="btn ghost sm">Cancel</Link>
      </div>
      <ol className="stepper">{STEPS.map((s, i) => <li key={s} className={i === step ? 'on' : i < step ? 'done' : ''}><span>{i < step ? '✓' : i + 1}</span>{s}</li>)}</ol>

      <div className={step > 0 ? 'split' : ''}>
        <div className="card form">
          {step === 0 && (
            <>
              <h2>What do you want to promote?</h2>
              <div className="kind-list">
                {o.kinds.map((x) => (
                  <button key={x.key} type="button" className={`kind-row ${kind === x.key ? 'sel' : ''}`} onClick={() => { setKind(x.key); setPerDay(x.min_per_day); setStep(1) }}>
                    <span className="kicon">{KIND_ICON[x.key] ?? '📣'}</span>
                    <span className="grow"><b>{x.label}</b><span className="muted small">{x.about}</span></span>
                    <span className="chev">›</span>
                  </button>
                ))}
              </div>
            </>
          )}

          {step === 1 && k && (
            <>
              <h2>{KIND_ICON[kind]} {k.label}</h2>
              {kind === 'post' && (o.posts.length === 0
                ? <p className="muted">You have no published posts yet. Post something in the ABVP Connect app first.</p>
                : <div className="posts">{o.posts.map((p) => (
                  <button type="button" key={p.id} className={`post ${postId === p.id ? 'sel' : ''}`} onClick={() => setPostId(p.id)}>
                    {p.thumb ? <img src={p.thumb} alt="" /> : <span className="noimg">📝</span>}
                    {p.is_video && <span className="vid">▶</span>}
                    <span className="small clamp">{p.body || 'Post'}</span>
                  </button>))}</div>)}
              {kind === 'profile' && <p className="muted">People see a card with your photo, name and a <b>View profile</b> button that opens your profile so they can follow you.</p>}
              {kind === 'tag' && (
                <Field label="Your tag" hint={`${tag.length}/30 · shows under your name on your profile while the promotion runs. Emoji welcome.`}>
                  <input value={tag} maxLength={30} onChange={(e) => setTag(e.target.value)} placeholder="🎓 State topper 2026" />
                </Field>
              )}
              {kind === 'birthday' && (
                <>
                  <Field label="Whose birthday?" hint="Their name as it should appear."><input value={advertiser} maxLength={80} onChange={(e) => setAdvertiser(e.target.value)} placeholder="Ramesh Singh ji" /></Field>
                  <Field label="Their member ID or @username (optional)" hint="Shows their photo and opens their profile."><input value={person} onChange={(e) => setPerson(e.target.value)} placeholder="@ramesh.singh" /></Field>
                  <Field label="Birthday date" hint="The wish shows from this day."><input type="date" value={start} min={new Date().toISOString().slice(0, 10)} onChange={(e) => setStart(e.target.value)} /></Field>
                  <Field label="Your wish"><textarea rows={3} maxLength={500} value={body} onChange={(e) => setBody(e.target.value)} /></Field>
                  <Field label="Photo (optional)"><input type="file" accept="image/*" onChange={(e) => setFile(e.target.files?.[0] ?? null)} /></Field>
                </>
              )}
              {['link', 'business', 'app', 'event'].includes(kind) && (
                <>
                  <Field label={kind === 'business' ? 'Business name' : kind === 'event' ? 'Event or organiser name' : 'Name shown on the ad'}><input value={advertiser} maxLength={80} onChange={(e) => setAdvertiser(e.target.value)} /></Field>
                  <Field label="Text" hint={`${body.length}/500`}><textarea rows={4} maxLength={500} value={body} onChange={(e) => setBody(e.target.value)} placeholder={kind === 'event' ? 'Registrations open for the state conference. Register before 30 Dec.' : 'Tell people what you offer.'} /></Field>
                  <Field label="Link" hint="Starts with https://"><input value={link} onChange={(e) => setLink(e.target.value)} placeholder="https://" inputMode="url" /></Field>
                  <Field label="Button"><select value={cta} onChange={(e) => setCta(e.target.value)}>{o.ctas.map((c) => <option key={c}>{c}</option>)}</select></Field>
                  <Field label="Photo or video (optional)" hint="Up to 50 MB. Square or 4:5 photos look best."><input type="file" accept="image/*,video/mp4,video/quicktime,video/webm" onChange={(e) => setFile(e.target.files?.[0] ?? null)} /></Field>
                </>
              )}
              <div className="row between actions">
                <button className="btn ghost" onClick={() => setStep(0)}>← Back</button>
                <button className="btn primary" disabled={!detailsOk} onClick={() => setStep(2)}>Next</button>
              </div>
            </>
          )}

          {step === 2 && k && (
            <>
              {kind !== 'tag' && (
                <>
                  <h2>Who should see it?</h2>
                  <div className="aud">
                    <button type="button" className={`aud-opt ${!choosing ? 'sel' : ''}`} onClick={() => { setStates([]); setChoosing(false) }}>
                      <span className="aud-ic">🌏</span><b>All of Bharat</b><span className="muted small">Every state</span>
                    </button>
                    <button type="button" className={`aud-opt ${choosing ? 'sel' : ''}`} onClick={() => { setChoosing(true); if (!states.length) setPicker(true) }}>
                      <span className="aud-ic">📍</span><b>Choose states</b><span className="muted small">Only where you want</span>
                    </button>
                  </div>
                  {choosing && (
                    <div className="row gap-s wrapchips">
                      {states.map((s) => (
                        <span key={s} className="state-chip">{s}<button type="button" aria-label={`Remove ${s}`} onClick={() => { const n = states.filter((x) => x !== s); setStates(n); if (!n.length) setChoosing(false) }}>×</button></span>
                      ))}
                      <button type="button" className="state-chip add" onClick={() => setPicker(true)}>＋ {states.length ? 'Add' : 'Choose states'}</button>
                    </div>
                  )}
                  <p className="muted small">{states.length ? `Shown to members in ${states.join(', ')}.` : 'Shown to members in every state.'}</p>
                  {picker && <StatePicker all={o.states} chosen={states} onClose={() => setPicker(false)} onDone={(n) => { setStates(n); setChoosing(n.length > 0); setPicker(false) }} />}
                </>
              )}
              <h2>Budget and dates</h2>
              <div className="budget">
                <Field label={k.cpm ? 'Daily budget (₹)' : 'Price per day (₹)'} hint={k.cpm ? `Minimum ${rupees(k.min_per_day)} a day` : 'Fixed price'}>
                  <input type="number" min={k.min_per_day} step={10} value={perDay} disabled={!k.cpm} onChange={(e) => setPerDay(Math.max(0, Math.floor(Number(e.target.value) || 0)))} />
                </Field>
                <Field label="Days" hint={`1 to ${o.max_days}`}>
                  <input type="number" min={1} max={o.max_days} value={days} onChange={(e) => setDays(Math.min(o.max_days, Math.max(1, Math.floor(Number(e.target.value) || 1))))} />
                </Field>
                {kind !== 'birthday' && (
                  <Field label="Start" hint="Empty = as soon as it is approved">
                    <input type="date" value={start} min={new Date().toISOString().slice(0, 10)} onChange={(e) => setStart(e.target.value)} />
                  </Field>
                )}
              </div>
              {k.cpm > 0 && <input className="slider" type="range" min={k.min_per_day} max={Math.max(k.min_per_day * 20, 2000)} step={10} value={perDay} onChange={(e) => setPerDay(Number(e.target.value))} />}
              <div className="estimate">
                <div><span className="muted small">Total</span><b>{rupees(amount)}</b></div>
                {k.cpm > 0 && <div><span className="muted small">About</span><b>{num(views)} views/day</b></div>}
                {k.cpm > 0 && <div><span className="muted small">Up to</span><b>{num(views * days)} views</b></div>}
              </div>
              {perDay < k.min_per_day && <div className="error">The minimum is {rupees(k.min_per_day)} a day.</div>}
              <div className="row between actions">
                <button className="btn ghost" onClick={() => setStep(1)}>← Back</button>
                <button className="btn primary" disabled={!budgetOk} onClick={() => setStep(3)}>Next</button>
              </div>
            </>
          )}

          {step === 3 && k && (
            <>
              <h2>Review</h2>
              <dl className="review">
                <dt>Promotion</dt><dd>{KIND_ICON[kind]} {k.label}</dd>
                {kind !== 'tag' && <><dt>Audience</dt><dd>{states.length ? states.join(', ') : 'All of Bharat'}</dd></>}
                <dt>Budget</dt><dd>{rupees(perDay)} × {days} day{days === 1 ? '' : 's'}</dd>
                {k.cpm > 0 && <><dt>Estimated views</dt><dd>up to {num(views * days)}</dd></>}
                <dt>Starts</dt><dd>{start ? new Date(start).toLocaleDateString('en-IN', { day: 'numeric', month: 'short' }) : 'When approved'}</dd>
                <dt>Total</dt><dd><b className="total">{rupees(amount)}</b></dd>
              </dl>
              <p className="muted small">After you pay, the ABVP Connect team checks your promotion, usually within a day. If it is not approved, the full amount is refunded to you.</p>
              {!o.me.has_mobile && <div className="error">Add your mobile number in the ABVP Connect app (Edit profile) before paying; the payment page needs it.</div>}
              {!o.payments_ready && <div className="error">Payments are not switched on yet. You can save this promotion and pay later.</div>}
              {o.mode === 'sandbox' && o.payments_ready && <p className="chip amber">Test mode: no real money is taken.</p>}
              <ErrorBox error={err} />
              <div className="row between actions">
                <button className="btn ghost" disabled={busy} onClick={() => setStep(2)}>← Back</button>
                <button className="btn primary" disabled={busy || !o.me.has_mobile} onClick={submit}>{busy ? 'Opening payment…' : o.payments_ready ? `Pay ${rupees(amount)}` : 'Save promotion'}</button>
              </div>
            </>
          )}
        </div>

        {step > 0 && k && (
          <aside className="side">
            <span className="muted small">Preview</span>
            <AdPreview ad={pv} tag={kind === 'tag' ? (tag || null) : null} />
          </aside>
        )}
      </div>
    </>
  )
}

/** Searchable list of states with tick boxes, in a sheet over the page. */
function StatePicker({ all, chosen, onClose, onDone }: { all: string[]; chosen: string[]; onClose: () => void; onDone: (s: string[]) => void }) {
  const [q, setQ] = useState('')
  const [sel, setSel] = useState<string[]>(chosen)
  const list = all.filter((s) => s.toLowerCase().includes(q.trim().toLowerCase()))
  const toggle = (s: string) => setSel(sel.includes(s) ? sel.filter((x) => x !== s) : [...sel, s])
  useEffect(() => {
    const esc = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose() }
    window.addEventListener('keydown', esc)
    return () => window.removeEventListener('keydown', esc)
  }, [onClose])
  return (
    <div className="sheet-bg" onMouseDown={(e) => { if (e.target === e.currentTarget) onClose() }}>
      <div className="sheet" role="dialog" aria-label="Choose states">
        <div className="row between"><h3>Choose states</h3><button type="button" className="x" onClick={onClose} aria-label="Close">×</button></div>
        <input autoFocus value={q} onChange={(e) => setQ(e.target.value)} placeholder="🔍  Search states" />
        <div className="sheet-list">
          {list.length === 0 && <p className="muted small">No state matches “{q}”.</p>}
          {list.map((s) => (
            <label key={s} className={`sheet-row ${sel.includes(s) ? 'on' : ''}`}>
              <span>{s}</span>
              <input type="checkbox" checked={sel.includes(s)} onChange={() => toggle(s)} />
            </label>
          ))}
        </div>
        <div className="row gap-s sheet-foot">
          <button type="button" className="btn ghost" onClick={() => setSel([])} disabled={!sel.length}>Clear</button>
          <button type="button" className="btn primary grow" onClick={() => onDone(sel)}>{sel.length ? `Done (${sel.length})` : 'All of Bharat'}</button>
        </div>
      </div>
    </div>
  )
}
