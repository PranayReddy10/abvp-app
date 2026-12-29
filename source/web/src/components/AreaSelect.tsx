import { useEffect, useState } from 'react'
import { api } from '../api'
import type { OrgUnit } from '../types'

export interface AreaPick { unitId: number | null; prant: string | null; complete: boolean }
export interface AreaStart { state_id?: number | null; vibhag_id?: number | null; district_id?: number | null }

const LABEL: Record<string, string> = { vibhag: 'Vibhag', district: 'Jila', unit: 'Unit' }

/** Prant → Vibhag → Jila, from the Areas the admin panel manages. The level under the prant is needed when it has any; the jila is optional. */
export default function AreaSelect({ start, onChange, disabled, idPrefix = 'area' }: { start?: AreaStart | null; onChange: (p: AreaPick) => void; disabled?: boolean; idPrefix?: string }) {
  const [prants, setPrants] = useState<OrgUnit[] | null>(null)
  const [l2, setL2] = useState<OrgUnit[] | null>(null)
  const [l3, setL3] = useState<OrgUnit[] | null>(null)
  const [p, setP] = useState<number | null>(null)
  const [a, setA] = useState<number | null>(null)
  const [b, setB] = useState<number | null>(null)

  useEffect(() => { api.get<OrgUnit[]>('/org/units').then((r) => setPrants(r.data)).catch(() => setPrants([])) }, [])
  // Start from the member's current area once the lists arrive.
  useEffect(() => {
    if (!start?.state_id || p) return
    setP(start.state_id)
    setA(start.vibhag_id ?? start.district_id ?? null)
    if (start.vibhag_id && start.district_id) setB(start.district_id)
  }, [start?.state_id]) // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => {
    setL2(null)
    if (p) api.get<OrgUnit[]>(`/org/units?parent_id=${p}`).then((r) => setL2(r.data)).catch(() => setL2([]))
  }, [p])
  const second = l2?.find((x) => x.id === a)
  useEffect(() => {
    setL3(null)
    if (a && second?.type === 'vibhag') api.get<OrgUnit[]>(`/org/units?parent_id=${a}`).then((r) => setL3(r.data)).catch(() => setL3([]))
  }, [a, second?.type])

  useEffect(() => {
    const prant = prants?.find((x) => x.id === p)?.name ?? null
    const needSecond = !!l2?.length
    onChange({ unitId: b ?? a ?? (needSecond ? null : p), prant, complete: !!p && l2 !== null && (!needSecond || !!a) })
  }, [p, a, b, l2, prants]) // eslint-disable-line react-hooks/exhaustive-deps

  const l2Label = LABEL[l2?.[0]?.type ?? 'vibhag'] ?? 'Vibhag'
  return (
    <>
      <div className="field"><label htmlFor={`${idPrefix}-p`}>Prant *</label>
        <select id={`${idPrefix}-p`} className="input" required disabled={disabled} value={p ?? ''} onChange={(e) => { setP(e.target.value ? Number(e.target.value) : null); setA(null); setB(null) }}>
          <option value="">{prants ? 'Choose your prant' : 'Loading…'}</option>
          {prants?.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
        </select>
      </div>
      {p && (l2 === null || l2.length > 0) && (
        <div className="field"><label htmlFor={`${idPrefix}-v`}>{l2Label} *</label>
          <select id={`${idPrefix}-v`} className="input" required disabled={disabled || !l2} value={a ?? ''} onChange={(e) => { setA(e.target.value ? Number(e.target.value) : null); setB(null) }}>
            <option value="">{l2 ? `Choose your ${l2Label.toLowerCase()}` : 'Loading…'}</option>
            {l2?.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
          </select>
        </div>
      )}
      {a && second?.type === 'vibhag' && !!l3?.length && (
        <div className="field"><label htmlFor={`${idPrefix}-j`}>Jila (optional)</label>
          <select id={`${idPrefix}-j`} className="input" disabled={disabled} value={b ?? ''} onChange={(e) => setB(e.target.value ? Number(e.target.value) : null)}>
            <option value="">Choose your jila</option>
            {l3.map((x) => <option key={x.id} value={x.id}>{x.name}</option>)}
          </select>
        </div>
      )}
    </>
  )
}
