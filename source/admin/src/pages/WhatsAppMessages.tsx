import { useEffect, useMemo, useRef, useState, type FormEvent, type KeyboardEvent } from 'react'
import { Link } from 'react-router-dom'
import { api } from '../api'
import { useAuth } from '../auth'
import AreaPicker from '../components/AreaPicker'
import WhatsAppInsights from '../components/WhatsAppInsights'
import { Empty, ErrorBox, Skeleton } from '../components/ui'
import { fmtNum, fmtTime } from '../format'
import { useFetch } from '../useFetch'

interface Slot { key: string; where: 'header' | 'body' | 'button'; param: string; label: string }
interface Template {
  name: string; language: string; category: string; named: boolean
  header: { format: string; text: string | null } | null
  body: string; footer: string | null
  buttons: { type: string; text: string; url: string | null }[]
  slots: Slot[]
}
interface Campaign {
  id: number; template: string; language: string; category: string | null; preview: string; to: string
  status: 'sending' | 'sent' | 'cancelled'; recipients: number; sent: number; delivered: number; read: number; failed: number; skipped: number
  last_error: string | null; sent_by: string | null; at: string; finished_at: string | null
}
interface Info {
  ready: boolean
  groups: { key: string; label: string }[]
  national: boolean
  tokens: { key: string; label: string }[]
  conference: { conference: string; dates: string; venue: string }
  max_list: number
  opted_out: number
  history: Campaign[]
}
interface Person { user_id: number; name: string; member_id: string | null; mobile: string; prant: string | null }
interface Row { mobile: string; fields: Record<string, string> }
interface Sheet { headers: string[]; mobileCol: number; rows: Row[]; bad: number; dupes: number }

const STATUS: Record<Campaign['status'], [string, string]> = {
  sending: ['warn', 'Sending'], sent: ['ok', 'Sent'], cancelled: ['mute', 'Stopped'],
}

/** A 10-digit Indian mobile, or null. */
function mobileOf(v: string): string | null {
  let d = v.replace(/\D/g, '')
  if (d.length === 12 && d.startsWith('91')) d = d.slice(2)
  else if (d.length === 11 && d.startsWith('0')) d = d.slice(1)
  return /^[6-9]\d{9}$/.test(d) ? d : null
}

/** Splits CSV / tab-separated text (pasted from Excel or Google Sheets) into rows of cells. */
function cells(text: string): string[][] {
  const tab = text.includes('\t')
  const out: string[][] = []
  let row: string[] = []
  let cell = ''
  let q = false
  for (let i = 0; i < text.length; i++) {
    const c = text[i]
    if (q) {
      if (c === '"' && text[i + 1] === '"') { cell += '"'; i++ } else if (c === '"') q = false; else cell += c
    } else if (c === '"' && cell === '') q = true
    else if (c === (tab ? '\t' : ',')) { row.push(cell.trim()); cell = '' }
    else if (c === '\n' || c === '\r') {
      if (c === '\r' && text[i + 1] === '\n') i++
      row.push(cell.trim()); cell = ''
      if (row.some((x) => x !== '')) out.push(row)
      row = []
    } else cell += c
  }
  row.push(cell.trim())
  if (row.some((x) => x !== '')) out.push(row)
  return out
}

/** Finds the mobile column and the heading row; everything else becomes {Column} values. */
function parseSheet(text: string): Sheet | null {
  const all = cells(text)
  if (!all.length) return null
  const width = Math.max(...all.map((r) => r.length))
  const hasHead = !all[0].some((c) => mobileOf(c))
  const headers = hasHead
    ? Array.from({ length: width }, (_, i) => (all[0][i] || `Column ${i + 1}`).replace(/[{}]/g, '').trim())
    : Array.from({ length: width }, (_, i) => (width === 1 ? 'Mobile' : `Column ${i + 1}`))
  const body = hasHead ? all.slice(1) : all
  let mobileCol = headers.findIndex((h) => /mobile|phone|whats\s*app|contact|number|cell|ఫోన్|मोबाइल/i.test(h))
  if (mobileCol < 0 || !body.some((r) => mobileOf(r[mobileCol] ?? ''))) {
    let best = -1
    for (let i = 0; i < width; i++) {
      const n = body.filter((r) => mobileOf(r[i] ?? '')).length
      if (n > best) { best = n; mobileCol = i }
    }
  }
  const seen = new Set<string>()
  const rows: Row[] = []
  let bad = 0
  let dupes = 0
  for (const r of body) {
    const m = mobileOf(r[mobileCol] ?? '')
    if (!m) { bad++; continue }
    if (seen.has(m)) { dupes++; continue }
    seen.add(m)
    const fields: Record<string, string> = {}
    headers.forEach((h, i) => { if (i !== mobileCol && r[i]) fields[h] = r[i].slice(0, 300) })
    rows.push({ mobile: m, fields })
  }
  return { headers, mobileCol, rows, bad, dupes }
}

/** What a value looks like for one person: {first_name} and {Column} filled in. */
function fillValue(v: string, person: Record<string, string>): string {
  return v.replace(/\{([^{}]{1,60})\}/g, (m, k: string) => {
    const key = k.trim().toLowerCase()
    return key in person ? person[key] : m
  }).replace(/\s+/g, ' ').trim()
}

/** WhatsApp messages: approved Meta templates to a group, picked members, or numbers from a sheet. */
export default function WhatsAppMessages() {
  const { data, error, reload } = useFetch<Info>('/admin/whatsapp-campaigns')
  const { me } = useAuth()
  const [templates, setTemplates] = useState<Template[] | null>(null)
  const [tplErr, setTplErr] = useState<unknown>(null)
  const [tplKey, setTplKey] = useState('')
  const [values, setValues] = useState<Record<string, string>>({})
  const [headerUrl, setHeaderUrl] = useState('')
  const [mode, setMode] = useState<'group' | 'list'>('list')
  const [group, setGroup] = useState('delegates')
  const [area, setArea] = useState(me?.roles[0]?.org_unit ? String(me.roles[0].org_unit.id) : '')
  const [count, setCount] = useState<{ people: number; reachable: number } | null>(null)
  const [counting, setCounting] = useState(false)
  const [picked, setPicked] = useState<Person[]>([])
  const [q, setQ] = useState('')
  const [found, setFound] = useState<Person[]>([])
  const [paste, setPaste] = useState('')
  const [fileName, setFileName] = useState('')
  const [testTo, setTestTo] = useState('')
  const [busy, setBusy] = useState<'send' | 'test' | 'tpl' | number | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [msg, setMsg] = useState('')
  const [failures, setFailures] = useState<{ id: number; rows: { mobile: string; name: string | null; error: string | null }[] } | null>(null)
  const lastFocus = useRef<string | null>(null)

  async function loadTemplates(fresh = false) {
    setBusy('tpl'); setTplErr(null)
    try {
      const r = await api.get<Template[]>(`/admin/whatsapp-campaigns/templates${fresh ? '?fresh=1' : ''}`)
      setTemplates(r.data)
      if (r.data.length && !r.data.some((t) => `${t.name}|${t.language}` === tplKey)) {
        const welcome = r.data.find((t) => t.name.includes('welcome')) ?? r.data[0]
        setTplKey(`${welcome.name}|${welcome.language}`)
      }
    } catch (x) { setTplErr(x) } finally { setBusy(null) }
  }
  useEffect(() => { if (data?.ready) loadTemplates() }, [data?.ready]) // eslint-disable-line react-hooks/exhaustive-deps

  const tpl = templates?.find((t) => `${t.name}|${t.language}` === tplKey) ?? null

  // Sensible first values for a new template: names get {first_name}, the rest is typed by the admin.
  useEffect(() => {
    if (!tpl) return
    const v: Record<string, string> = {}
    const tokens = new Set((data?.tokens ?? []).map((t) => t.key))
    tpl.slots.forEach((s, i) => {
      const p = s.param.toLowerCase()
      v[s.key] = s.where !== 'button' && tokens.has(p) ? `{${p}}`
        : s.where === 'body' && i === tpl.slots.findIndex((x) => x.where === 'body') && /namaste|dear|hello|\bhi\b/i.test(tpl.body) ? '{first_name}'
          : /^prant/.test(p) ? '{prant}' : /^(event|conference)/.test(p) ? '{conference}' : /^date/.test(p) ? '{dates}' : /^venue/.test(p) ? '{venue}' : ''
    })
    setValues(v); setHeaderUrl('')
  }, [tplKey]) // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (mode !== 'group') return
    let stop = false
    setCounting(true)
    const t = setTimeout(async () => {
      try {
        const r = await api.post<{ people: number; reachable: number }>('/admin/whatsapp-campaigns/preview', { group, org_unit_id: area ? Number(area) : null })
        if (!stop) setCount(r.data)
      } catch (x) { if (!stop) { setCount(null); setErr(x) } } finally { if (!stop) setCounting(false) }
    }, 250)
    return () => { stop = true; clearTimeout(t) }
  }, [mode, group, area])

  useEffect(() => {
    const t = q.trim()
    if (t.length < 2 || mobileOf(t)) { setFound([]); return }
    let stop = false
    const h = setTimeout(async () => {
      try {
        const r = await api.get<Person[]>(`/admin/whatsapp-campaigns/people?q=${encodeURIComponent(t)}`)
        if (!stop) setFound(r.data)
      } catch { if (!stop) setFound([]) }
    }, 250)
    return () => { stop = true; clearTimeout(h) }
  }, [q])

  const sending = data?.history.some((h) => h.status === 'sending')
  useEffect(() => {
    if (!sending) return
    const t = setInterval(reload, 15000)
    return () => clearInterval(t)
  }, [sending, reload])

  const sheet = useMemo(() => (paste.trim() ? parseSheet(paste) : null), [paste])
  const columns = sheet ? sheet.headers.filter((_, i) => i !== sheet.mobileCol) : []

  // The person the preview is filled for: the first sheet row, else the first member picked, else the admin.
  const sample = useMemo(() => {
    const p: Record<string, string> = {
      ...Object.fromEntries(Object.entries(data?.conference ?? {})),
      name: me?.name ?? 'Ravi Kumar', first_name: (me?.name ?? 'Ravi').split(' ')[0], prant: 'Telangana', member_id: 'ABVP-0001',
    }
    if (mode === 'list' && picked[0]) Object.assign(p, { name: picked[0].name, first_name: picked[0].name.split(' ')[0], prant: picked[0].prant ?? p.prant })
    if (mode === 'list' && sheet?.rows[0]) {
      for (const [k, v] of Object.entries(sheet.rows[0].fields)) p[k.toLowerCase()] = v
      if (sheet.rows[0].fields.Name || sheet.rows[0].fields.name) p.first_name = (sheet.rows[0].fields.Name ?? sheet.rows[0].fields.name).split(' ')[0]
    }
    return p
  }, [data?.conference, me?.name, mode, picked, sheet])

  if (!data) return <main className="content"><h1>WhatsApp messages</h1><ErrorBox error={error} />{!error && <section className="card"><Skeleton rows={5} /></section>}</main>

  const listCount = picked.length + (sheet?.rows.length ?? 0)
  const total = mode === 'group' ? (count?.reachable ?? 0) : listCount
  const media = tpl?.header && ['IMAGE', 'VIDEO', 'DOCUMENT'].includes(tpl.header.format) ? tpl.header.format.toLowerCase() : null
  const ready = data.ready && !!tpl && (!media || /^https:\/\//.test(headerUrl.trim())) && total > 0

  const payload = () => ({
    template: tpl!.name, language: tpl!.language, values, header_url: headerUrl.trim() || null,
  })
  const render = (text: string, where: Slot['where']) => {
    let out = text
    for (const s of tpl?.slots ?? []) {
      if (s.where !== where) continue
      const v = fillValue(values[s.key] ?? '', sample)
      out = out.replace(new RegExp(`\\{\\{\\s*${s.param}\\s*\\}\\}`, 'g'), v || `{{${s.param}}}`)
    }
    return out
  }
  const insert = (token: string) => {
    const k = lastFocus.current ?? tpl?.slots[0]?.key
    if (!k) return
    setValues((v) => ({ ...v, [k]: `${(v[k] ?? '').trimEnd()}${v[k]?.trim() ? ' ' : ''}{${token}}` }))
  }
  const pick = (p: Person) => {
    if (!picked.some((x) => x.user_id === p.user_id)) setPicked([...picked, p])
    setQ(''); setFound([])
  }
  const onKey = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.key !== 'Enter' && e.key !== ',') return
    e.preventDefault()
    const m = mobileOf(q)
    if (m) { setPaste((p) => (p.trim() ? `${p.trimEnd()}\n${m}` : m)); setQ('') } else if (found[0]) pick(found[0])
  }
  async function readFile(f: File | undefined) {
    if (!f) return
    if (/\.xlsx?$/i.test(f.name)) { setErr(new Error('Excel files: open the sheet, select the cells (with the heading row) and paste them in the box below, or save it as CSV first.')); return }
    setFileName(f.name); setPaste(await f.text())
  }

  async function send(e: FormEvent) {
    e.preventDefault()
    if (!ready || !tpl) return
    if (!window.confirm(`Send the WhatsApp template “${tpl.name}” to ${fmtNum(total)} ${total === 1 ? 'number' : 'numbers'}?\n\nMeta charges for each message (${tpl.category === 'MARKETING' ? 'about ₹0.80–0.90' : 'about ₹0.12–0.15'} each in India). It cannot be taken back once sent.`)) return
    setBusy('send'); setErr(null); setMsg('')
    try {
      const body = mode === 'group'
        ? { ...payload(), audience: 'group', group, org_unit_id: area ? Number(area) : null }
        : { ...payload(), audience: 'list', user_ids: picked.map((p) => p.user_id), rows: sheet?.rows ?? [] }
      const r = await api.post<Campaign>('/admin/whatsapp-campaigns', body)
      setMsg(`Sending to ${fmtNum(r.data.recipients)} numbers. About 200 go out every minute; delivered and read counts fill in below.`)
      setPicked([]); setPaste(''); setFileName('')
      reload()
    } catch (x) { setErr(x) } finally { setBusy(null) }
  }
  async function test() {
    if (!tpl) return
    setBusy('test'); setErr(null); setMsg('')
    try {
      const fields = mode === 'list' ? sheet?.rows[0]?.fields : undefined
      setMsg((await api.post<{ message: string }>('/admin/whatsapp-campaigns/test', { ...payload(), mobile: testTo, fields })).data.message)
    } catch (x) { setErr(x) } finally { setBusy(null) }
  }
  async function cancel(c: Campaign) {
    if (!window.confirm(`Stop sending “${c.template}”? Messages already sent cannot be taken back.`)) return
    setBusy(c.id); setErr(null)
    try { await api.post(`/admin/whatsapp-campaigns/${c.id}/cancel`); reload() } catch (x) { setErr(x) } finally { setBusy(null) }
  }
  async function showFailures(c: Campaign) {
    if (failures?.id === c.id) { setFailures(null); return }
    try { setFailures({ id: c.id, rows: (await api.get<{ mobile: string; name: string | null; error: string | null }[]>(`/admin/whatsapp-campaigns/${c.id}/failures`)).data }) } catch (x) { setErr(x) }
  }

  return (
    <main className="content">
      <div className="page-head">
        <div>
          <h1>WhatsApp messages</h1>
          <p className="muted" style={{ margin: '4px 0 0' }}>Send an approved WhatsApp template to a group of members, to members you pick, or to numbers from a sheet. Each person gets it with their own name and details. Anyone who replies <b>STOP</b> is not sent announcements again.</p>
        </div>
      </div>

      {data.national && <WhatsAppInsights />}

      {!data.ready && (
        <div className="card notify-warn">WhatsApp messages are not set up yet. Fill in the <b>WhatsApp Business Account ID</b> in <Link to="/settings">Settings → Sign-in & members → WhatsApp →</Link></div>
      )}

      <div className="notify-grid">
        <form className="card notify-form" onSubmit={send}>
          <div className="field">
            <label htmlFor="wa-tpl">Template</label>
            <div style={{ display: 'flex', gap: 8 }}>
              <select id="wa-tpl" className="input" value={tplKey} onChange={(e) => setTplKey(e.target.value)} disabled={!templates?.length}>
                {!templates && <option value="">{data.ready ? 'Loading templates…' : 'Set up WhatsApp first'}</option>}
                {templates?.length === 0 && <option value="">No approved templates yet</option>}
                {templates?.map((t) => <option key={`${t.name}|${t.language}`} value={`${t.name}|${t.language}`}>{t.name} · {t.language} · {t.category.toLowerCase()}</option>)}
              </select>
              <button type="button" className="btn" disabled={!data.ready || busy === 'tpl'} onClick={() => loadTemplates(true)} title="Load templates again from Meta">{busy === 'tpl' ? '…' : '↻'}</button>
            </div>
            <ErrorBox error={tplErr} />
            <small className="muted">WhatsApp only allows business messages from templates Meta has approved. Make new ones in <a href="https://business.facebook.com/latest/whatsapp_manager/message_templates" target="_blank" rel="noreferrer">WhatsApp Manager → Message templates</a> (category Marketing or Utility), then press ↻.</small>
          </div>

          {tpl && media && (
            <div className="field">
              <label htmlFor="wa-media">Heading {media} link</label>
              <input id="wa-media" className="input" type="url" placeholder={media === 'image' ? 'https://abvpconnect.org/img/welcome.jpg' : 'https://…'} value={headerUrl} onChange={(e) => setHeaderUrl(e.target.value)} />
              <small className="muted">A public https link to the {media === 'document' ? 'PDF' : media} (JPG/PNG up to 5 MB, MP4 up to 16 MB).</small>
            </div>
          )}

          {tpl && tpl.slots.length > 0 && (
            <div className="field">
              <label>Fill in the template</label>
              <div style={{ display: 'grid', gap: 8 }}>
                {tpl.slots.map((s) => (
                  <div key={s.key} style={{ display: 'grid', gridTemplateColumns: 'minmax(90px, 140px) 1fr', gap: 8, alignItems: 'center' }}>
                    <span className="mono" style={{ fontSize: 13 }}>{s.label}</span>
                    <input className="input" maxLength={500} value={values[s.key] ?? ''} placeholder={s.where === 'button' ? 'e.g. guide/1' : 'Type text, or insert {first_name}'}
                      onFocus={() => { lastFocus.current = s.key }} onChange={(e) => setValues({ ...values, [s.key]: e.target.value })} />
                  </div>
                ))}
              </div>
              <div className="chips" style={{ marginTop: 8 }}>
                <span className="muted" style={{ fontSize: 12.5, alignSelf: 'center' }}>Insert:</span>
                {data.tokens.map((t) => <button type="button" key={t.key} className="chip" onClick={() => insert(t.key)}>{t.label}</button>)}
                {columns.map((c) => <button type="button" key={c} className="chip" onClick={() => insert(c)}>📄 {c}</button>)}
              </div>
              <small className="muted">Each person gets their own details. A blank name becomes “Karyakarta”. Sheet columns (📄) work for numbers from a sheet.</small>
            </div>
          )}

          <div className="chips" role="tablist">
            <button type="button" role="tab" aria-selected={mode === 'list'} className={`chip ${mode === 'list' ? 'on' : ''}`} onClick={() => setMode('list')}>📄 Sheet, numbers or picked members</button>
            <button type="button" role="tab" aria-selected={mode === 'group'} className={`chip ${mode === 'group' ? 'on' : ''}`} onClick={() => setMode('group')}>📣 A group of members</button>
          </div>

          {mode === 'group' ? <>
            <div className="field">
              <label>Send to</label>
              <div className="notify-groups" role="radiogroup" aria-label="Who gets it">
                {data.groups.map((g) => (
                  <button type="button" role="radio" aria-checked={group === g.key} key={g.key} className={`notify-group ${group === g.key ? 'on' : ''}`} onClick={() => setGroup(g.key)}><b>{g.label}</b></button>
                ))}
              </div>
            </div>
            <div className="field"><label htmlFor="wa-area">Area</label><AreaPicker id="wa-area" value={area} onChange={setArea} /></div>
          </> : <>
            <div className="field">
              <label htmlFor="wa-q">Members <span className="muted" style={{ fontWeight: 500 }}>({picked.length})</span></label>
              <div className="de-to">
                {picked.map((p) => (
                  <span key={p.user_id} className="de-chip">👤 {p.name}<small>{p.mobile}</small>
                    <button type="button" aria-label={`Remove ${p.name}`} onClick={() => setPicked(picked.filter((x) => x.user_id !== p.user_id))}>×</button></span>
                ))}
                <input id="wa-q" value={q} onChange={(e) => setQ(e.target.value)} onKeyDown={onKey} placeholder="Search a member by name, member ID or mobile, or type a number and press Enter" />
              </div>
              {found.length > 0 && (
                <div className="de-found" role="listbox">
                  {found.map((p) => (
                    <button key={p.user_id} type="button" role="option" aria-selected={false} onMouseDown={(e) => e.preventDefault()} onClick={() => pick(p)}>
                      <b>{p.name}</b><span className="muted">{[p.member_id, p.prant, p.mobile].filter(Boolean).join(' · ')}</span>
                    </button>
                  ))}
                </div>
              )}
            </div>
            <div className="field">
              <label htmlFor="wa-paste">Numbers from a sheet</label>
              <textarea id="wa-paste" className="input mono" rows={6} value={paste} onChange={(e) => { setPaste(e.target.value); setFileName('') }}
                placeholder={'Paste from Excel / Google Sheets with the heading row, e.g.\nName\tMobile\tPrant\nRavi Kumar\t9876543210\tTelangana\n\nor just numbers, one per line.'} />
              <div className="toolbar" style={{ gap: 8, marginTop: 6 }}>
                <label className="btn small" style={{ cursor: 'pointer' }}>Upload CSV<input type="file" accept=".csv,.tsv,.txt,text/csv" hidden onChange={(e) => { readFile(e.target.files?.[0]); e.target.value = '' }} /></label>
                {fileName && <span className="muted" style={{ fontSize: 13 }}>{fileName}</span>}
                {paste && <button type="button" className="btn small" onClick={() => { setPaste(''); setFileName('') }}>Clear</button>}
              </div>
              {sheet && (
                <div style={{ marginTop: 8, fontSize: 13 }}>
                  <b>{fmtNum(sheet.rows.length)}</b> numbers found in column “{sheet.headers[sheet.mobileCol]}”
                  {sheet.bad > 0 && <span className="pill warn" style={{ marginLeft: 6 }}>{sheet.bad} rows without a valid mobile left out</span>}
                  {sheet.dupes > 0 && <span className="pill mute" style={{ marginLeft: 6 }}>{sheet.dupes} repeated</span>}
                  {sheet.rows.length > 0 && (
                    <div style={{ overflowX: 'auto', marginTop: 6 }}>
                      <table style={{ fontSize: 12.5 }}>
                        <thead><tr><th>Mobile</th>{columns.map((c) => <th key={c}>{c}</th>)}</tr></thead>
                        <tbody>{sheet.rows.slice(0, 3).map((r) => <tr key={r.mobile}><td className="mono">{r.mobile}</td>{columns.map((c) => <td key={c}>{r.fields[c] ?? ''}</td>)}</tr>)}</tbody>
                      </table>
                      {sheet.rows.length > 3 && <small className="muted">…and {fmtNum(sheet.rows.length - 3)} more</small>}
                    </div>
                  )}
                </div>
              )}
              <small className="muted">Numbers that belong to members also get the member’s name and prant. Up to {fmtNum(data.max_list)} at a time.</small>
            </div>
          </>}

          <div className="field">
            <label htmlFor="wa-test">Send a test first</label>
            <div style={{ display: 'flex', gap: 8 }}>
              <input id="wa-test" className="input mono" inputMode="tel" placeholder="Your mobile, e.g. 98765 43210" value={testTo} onChange={(e) => setTestTo(e.target.value)} />
              <button type="button" className="btn" disabled={!!busy || !tpl || !mobileOf(testTo)} onClick={test}>{busy === 'test' ? 'Sending…' : 'Send test'}</button>
            </div>
            <small className="muted">Filled in with that number’s member details{mode === 'list' && sheet?.rows[0] ? ' and the first row of your sheet' : ''}.</small>
          </div>

          <div className="notify-reach" aria-live="polite">
            {mode === 'group'
              ? (counting ? <span className="muted">Counting…</span> : count && <><b>{fmtNum(count.reachable)}</b> numbers will get it<span className="muted"> · {fmtNum(count.people)} in this group; members without a mobile or who replied STOP are left out</span></>)
              : <><b>{fmtNum(total)}</b> {total === 1 ? 'number' : 'numbers'} will get it{data.opted_out > 0 && <span className="muted"> · numbers that replied STOP ({fmtNum(data.opted_out)} so far) are left out</span>}</>}
          </div>
          <ErrorBox error={err} />
          {msg && <div className="notice" role="status">{msg}</div>}
          <div><button className="btn primary" disabled={!ready || !!busy || counting}>{busy === 'send' ? 'Starting…' : `Send to ${fmtNum(total)} ${total === 1 ? 'number' : 'numbers'}`}</button></div>
        </form>

        <aside className="card notify-preview" aria-label="Preview">
          <span className="muted" style={{ fontSize: 12, fontWeight: 600 }}>How it looks on WhatsApp{sample.first_name ? ` (for ${sample.first_name})` : ''}</span>
          <div className="wa-chat">
            <div className="wa-head"><img src="/abvp-emblem-r.png?v=3" alt="" width={32} height={32} /><div><b>ABVP Connect</b><small>Business account</small></div></div>
            <div className="wa-body">
              {tpl ? (
                <div className="wa-bubble">
                  {media && <div className="wa-media">{headerUrl && media === 'image' ? <img src={headerUrl} alt="" /> : <span>{media === 'image' ? '🖼' : media === 'video' ? '🎬' : '📄'} {media}</span>}</div>}
                  {tpl.header?.format === 'TEXT' && tpl.header.text && <b className="wa-title">{render(tpl.header.text, 'header')}</b>}
                  <div className="wa-text">{render(tpl.body, 'body')}</div>
                  {tpl.footer && <small className="wa-foot">{tpl.footer}</small>}
                  <small className="wa-time">{new Date().toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}</small>
                  {tpl.buttons.map((b, i) => <div key={i} className="wa-btn">{b.type === 'URL' ? '↗ ' : b.type === 'PHONE_NUMBER' ? '📞 ' : '↩ '}{b.text}</div>)}
                </div>
              ) : <p className="muted" style={{ textAlign: 'center' }}>Pick a template to see it here.</p>}
            </div>
          </div>
        </aside>
      </div>

      <section className="card" style={{ marginTop: 18 }}>
        <h3 style={{ margin: '0 0 10px' }}>Sent before</h3>
        {data.history.length === 0 && <Empty>No WhatsApp messages sent yet.</Empty>}
        <div className="notify-history">
          {data.history.map((h) => {
            const [tone, label] = STATUS[h.status]
            const done = h.sent + h.failed + h.skipped
            return (
              <article key={h.id}>
                <div className="toolbar" style={{ justifyContent: 'space-between' }}>
                  <b className="mono">{h.template}</b>
                  <span className="muted" style={{ fontSize: 12.5 }}>{fmtTime(h.at)}{h.sent_by ? ` · ${h.sent_by}` : ''}</span>
                </div>
                <p style={{ margin: '4px 0', whiteSpace: 'pre-wrap' }}>{h.preview.length > 280 ? h.preview.slice(0, 280) + '…' : h.preview}</p>
                {h.last_error && <div className="notify-warn" style={{ fontSize: 13, padding: '6px 10px', borderRadius: 8 }}>{h.last_error}</div>}
                <div className="toolbar">
                  <span className={`pill ${tone}`}>{label}{h.status === 'sending' ? ` · ${fmtNum(done)} / ${fmtNum(h.recipients)}` : ''}</span>
                  <span className="pill info">{h.to}</span>
                  <span className="pill ok">✓ {fmtNum(h.sent)} sent</span>
                  <span className="pill ok">✓✓ {fmtNum(h.delivered)} delivered</span>
                  {h.read > 0 && <span className="pill info">{fmtNum(h.read)} read</span>}
                  {h.failed > 0 && <button type="button" className="pill warn" style={{ border: 0, cursor: 'pointer' }} onClick={() => showFailures(h)}>{fmtNum(h.failed)} failed – why?</button>}
                  {h.skipped > 0 && <span className="pill mute">{fmtNum(h.skipped)} skipped</span>}
                  {h.status === 'sending' && <button type="button" className="btn" style={{ marginLeft: 'auto' }} disabled={busy === h.id} onClick={() => cancel(h)}>Stop sending</button>}
                </div>
                {failures?.id === h.id && (
                  <div style={{ marginTop: 8, fontSize: 13 }}>
                    {failures.rows.map((f, i) => <div key={i}><span className="mono">{f.mobile}</span>{f.name ? ` · ${f.name}` : ''} – <span className="muted">{f.error}</span></div>)}
                  </div>
                )}
              </article>
            )
          })}
        </div>
      </section>
    </main>
  )
}
