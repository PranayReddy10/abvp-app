import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { api, type Options, type Promotion } from '../api'
import { ErrorBox, KIND_ICON, StatusChip, day, num, rupees } from '../lib'

export default function Home() {
  const [list, setList] = useState<Promotion[] | null>(null)
  const [err, setErr] = useState<unknown>(null)
  const [me, setMe] = useState<Options['me'] | null>(null)
  useEffect(() => { api.get<Promotion[]>('/promotions').then(setList).catch(setErr) }, [])
  useEffect(() => { api.get<Options>('/promotions/options').then((o) => setMe(o.me)).catch(() => {}) }, [])

  const live = list?.filter((p) => p.status === 'showing') ?? []
  const views = list?.reduce((s, p) => s + p.impressions, 0) ?? 0
  const taps = list?.reduce((s, p) => s + p.clicks, 0) ?? 0

  return (
    <>
      {me && (
        <div className="card hello">
          {me.photo_url ? <img src={me.photo_url} alt="" /> : <span className="me-av lg">{(me.name || '?').slice(0, 1).toUpperCase()}</span>}
          <div className="grow">
            <div className="muted small">Namaste 🙏</div>
            <b className="hello-name">{me.name}</b>
            <div className="hello-ids">
              {me.username && <span className="chip grey">@{me.username}</span>}
              {me.member_id && <span className="chip grey">{me.member_id}</span>}
              {!me.has_mobile && <span className="chip amber">Add a mobile number in the app to pay</span>}
            </div>
          </div>
        </div>
      )}
      <div className="row between head">
        <div><h1>Your promotions</h1><p className="muted">Create, pay and follow every promotion here.</p></div>
        <Link to="/new" className="btn primary">+ Create promotion</Link>
      </div>
      <ErrorBox error={err} />
      {list && list.length > 0 && (
        <div className="stats">
          <div className="card stat"><b>{live.length}</b><span>Live now</span></div>
          <div className="card stat"><b>{num(views)}</b><span>Views</span></div>
          <div className="card stat"><b>{num(taps)}</b><span>Taps</span></div>
        </div>
      )}
      {list === null && !err && <p className="muted">Loading…</p>}
      {list?.length === 0 && (
        <div className="card empty">
          <span className="big">📣</span>
          <h2>No promotions yet</h2>
          <p className="muted">Boost a post, promote your profile or business, or wish someone a happy birthday.</p>
          <Link to="/new" className="btn primary">Create your first promotion</Link>
        </div>
      )}
      <div className="list">
        {list?.map((p) => (
          <Link key={p.id} to={`/promotions/${p.id}`} className="card prow">
            <span className="kicon">{KIND_ICON[p.kind] ?? '📣'}</span>
            <div className="grow">
              <div className="row gap-s"><b>{p.kind_label}</b><StatusChip p={p} /></div>
              <div className="muted small clamp">{p.tag_text || p.preview.body || p.preview.advertiser}</div>
              <div className="muted small">{rupees(p.amount_rupees)} · {p.days} day{p.days === 1 ? '' : 's'}{p.starts_at ? ` · from ${day(p.starts_at)}` : ''}</div>
            </div>
            {p.kind !== 'tag' && <div className="nums"><b>{num(p.impressions)}</b><span className="muted small">views</span></div>}
          </Link>
        ))}
      </div>
    </>
  )
}
