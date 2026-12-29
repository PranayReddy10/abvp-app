import { useState } from 'react'
import { fmtNum } from '../format'

/** Single-series column chart with a hover tooltip. One colour, one axis. */
export function Columns({ data, unit }: { data: { label: string; full: string; value: number }[]; unit: string }) {
  const [hover, setHover] = useState<number | null>(null)
  const max = Math.max(1, ...data.map((d) => d.value))
  return (
    <div>
      <div className="cols" role="img" aria-label={data.map((d) => `${d.full}: ${d.value} ${unit}`).join(', ')}>
        {data.map((d, i) => (
          <div key={d.full} className="slot" tabIndex={0}
            onMouseEnter={() => setHover(i)} onMouseLeave={() => setHover(null)} onFocus={() => setHover(i)} onBlur={() => setHover(null)}>
            {hover === i && <span className="tip">{d.full}: {fmtNum(d.value)} {unit}</span>}
            <div className={`colbar ${d.value === 0 ? 'zero' : ''}`} style={{ height: `${(d.value / max) * 100}%` }} />
          </div>
        ))}
      </div>
      <div className={`collabels ${data.length > 14 ? 'many' : ''}`} aria-hidden>{data.map((d) => <span key={d.full}>{d.label}</span>)}</div>
    </div>
  )
}

/** Horizontal bars for magnitude by category, value printed at the end. */
export function HBars({ rows, color = 'var(--saffron)', format = fmtNum, unit = '' }: {
  rows: { label: string; value: number; hint?: string }[]; color?: string; format?: (n: number) => string; unit?: string
}) {
  const [hover, setHover] = useState<number | null>(null)
  const max = Math.max(1, ...rows.map((r) => r.value))
  if (rows.length === 0) return <p className="muted">Nothing recorded in this period.</p>
  return (
    <div className="hbars">
      {rows.map((r, i) => (
        <div className="hbar" key={r.label} onMouseEnter={() => setHover(i)} onMouseLeave={() => setHover(null)}>
          <span title={r.label} style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{r.label}</span>
          <div className="t">
            <i style={{ width: `${(r.value / max) * 100}%`, background: color, minWidth: r.value ? 2 : 0 }} />
            {hover === i && r.hint && <span className="tip" style={{ left: `${Math.min(90, (r.value / max) * 100)}%` }}>{r.hint}</span>}
          </div>
          <b>{format(r.value)}{unit}</b>
        </div>
      ))}
    </div>
  )
}

/** Parts of a whole: one tall segmented bar with a legend that carries the numbers. */
export function Split({ parts }: { parts: { label: string; value: number; color: string }[] }) {
  const total = parts.reduce((a, p) => a + p.value, 0)
  if (!total) return <p className="muted">No data yet.</p>
  return (
    <div style={{ display: 'grid', gap: 10 }}>
      <div className="seg" role="img" aria-label={parts.map((p) => `${p.label} ${p.value}`).join(', ')}>
        {parts.filter((p) => p.value > 0).map((p) => (
          <i key={p.label} title={`${p.label}: ${fmtNum(p.value)} (${Math.round((p.value / total) * 100)}%)`} style={{ flex: p.value, background: p.color }} />
        ))}
      </div>
      <div className="legend">
        {parts.map((p) => (
          <span key={p.label}><i style={{ background: p.color }} />{p.label} <b>{fmtNum(p.value)}</b> ({Math.round((p.value / total) * 100)}%)</span>
        ))}
      </div>
    </div>
  )
}

/** Download rows as a CSV file (opens in Excel). */
export function downloadCsv(filename: string, rows: Record<string, unknown>[]) {
  if (!rows.length) return
  const cols = Object.keys(rows[0])
  const esc = (v: unknown) => {
    const s = Array.isArray(v) ? v.join('; ') : v === null || v === undefined ? '' : String(v)
    return /[",\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s
  }
  const csv = [cols.join(','), ...rows.map((r) => cols.map((c) => esc(r[c])).join(','))].join('\n')
  const url = URL.createObjectURL(new Blob(['﻿' + csv], { type: 'text/csv;charset=utf-8' }))
  const a = document.createElement('a')
  a.href = url
  a.download = filename
  a.click()
  URL.revokeObjectURL(url)
}

/** Line chart for up to three series over the same dates, with a hover readout. */
export function Lines({ dates, series, label }: {
  dates: { short: string; full: string }[]
  series: { name: string; color: string; values: number[] }[]
  label: string
}) {
  const [hover, setHover] = useState<number | null>(null)
  const W = 640, H = 200, P = 6
  const n = dates.length
  const max = Math.max(1, ...series.flatMap((s) => s.values))
  const x = (i: number) => (n <= 1 ? W / 2 : P + (i * (W - 2 * P)) / (n - 1))
  const y = (v: number) => H - P - (v / max) * (H - 2 * P - 10)
  const step = Math.max(1, Math.ceil(n / 8))
  return (
    <div className="lines">
      <div style={{ position: 'relative' }}>
        <svg viewBox={`0 0 ${W} ${H}`} preserveAspectRatio="none" role="img" aria-label={label} style={{ width: '100%', height: 200, display: 'block' }}
          onMouseLeave={() => setHover(null)}
          onMouseMove={(e) => {
            const r = (e.currentTarget as SVGSVGElement).getBoundingClientRect()
            setHover(Math.max(0, Math.min(n - 1, Math.round(((e.clientX - r.left) / r.width) * (n - 1)))))
          }}>
          {[0.25, 0.5, 0.75, 1].map((f) => <line key={f} x1={0} x2={W} y1={y(max * f)} y2={y(max * f)} stroke="var(--line)" strokeWidth={1} vectorEffect="non-scaling-stroke" />)}
          {series.map((s, si) => (
            <g key={s.name}>
              {si === 0 && <path d={`M${x(0)},${H - P} ` + s.values.map((v, i) => `L${x(i)},${y(v)}`).join(' ') + ` L${x(n - 1)},${H - P} Z`} fill={s.color} opacity={0.12} />}
              <polyline fill="none" stroke={s.color} strokeWidth={2.5} vectorEffect="non-scaling-stroke" strokeLinejoin="round" points={s.values.map((v, i) => `${x(i)},${y(v)}`).join(' ')} />
            </g>
          ))}
          {hover !== null && <line x1={x(hover)} x2={x(hover)} y1={0} y2={H} stroke="var(--muted)" strokeDasharray="3 3" vectorEffect="non-scaling-stroke" />}
        </svg>
        {hover !== null && (
          <div className="tip" style={{ left: `${(x(hover) / W) * 100}%`, bottom: 'auto', top: 0, transform: `translateX(${hover > n / 2 ? '-105%' : '5%'})`, whiteSpace: 'normal', minWidth: 140 }}>
            <div>{dates[hover].full}</div>
            {series.map((s) => <div key={s.name}><i style={{ display: 'inline-block', width: 8, height: 8, borderRadius: 4, background: s.color, marginRight: 6 }} />{s.name}: {fmtNum(s.values[hover])}</div>)}
          </div>
        )}
      </div>
      <div className="collabels" aria-hidden style={{ display: 'flex', justifyContent: 'space-between' }}>
        {dates.map((d, i) => (i % step === 0 || i === n - 1 ? <span key={d.full}>{d.short}</span> : null))}
      </div>
      <div className="legend" style={{ marginTop: 8 }}>
        {series.map((s) => <span key={s.name}><i style={{ background: s.color }} />{s.name} <b>{fmtNum(s.values.reduce((a, b) => a + b, 0))}</b></span>)}
      </div>
    </div>
  )
}

/** Weekday × time-of-day grid; darker = more. */
export function Heatmap({ grid, rows, cols, unit }: { grid: number[][]; rows: string[]; cols: string[]; unit: string }) {
  const max = Math.max(1, ...grid.flat())
  return (
    <div className="heat" style={{ display: 'grid', gridTemplateColumns: `44px repeat(${cols.length}, 1fr)`, gap: 4, fontSize: 12 }}>
      <span />
      {cols.map((c) => <span key={c} className="muted" style={{ textAlign: 'center' }}>{c}</span>)}
      {grid.map((r, i) => (
        <div key={rows[i]} style={{ display: 'contents' }}>
          <span className="muted" style={{ alignSelf: 'center' }}>{rows[i]}</span>
          {r.map((v, j) => (
            <span key={j} title={`${rows[i]} ${cols[j]}: ${fmtNum(v)} ${unit}`}
              style={{ height: 26, borderRadius: 6, background: v ? `color-mix(in srgb, var(--saffron) ${Math.round(15 + (v / max) * 85)}%, transparent)` : 'var(--line)' }} />
          ))}
        </div>
      ))}
    </div>
  )
}

/** Stacked columns per date (e.g. photos / videos / text posts each day), with hover readout. */
export function StackedColumns({ dates, series, label }: {
  dates: { short: string; full: string }[]
  series: { name: string; color: string; values: number[] }[]
  label: string
}) {
  const [hover, setHover] = useState<number | null>(null)
  const totals = dates.map((_, i) => series.reduce((a, s) => a + (s.values[i] ?? 0), 0))
  const max = Math.max(1, ...totals)
  const step = Math.max(1, Math.ceil(dates.length / 8))
  return (
    <div>
      <div className="stack-cols" role="img" aria-label={label} onMouseLeave={() => setHover(null)}>
        {dates.map((d, i) => (
          <div className="c" key={d.full} onMouseEnter={() => setHover(i)} style={{ opacity: hover === null || hover === i ? 1 : 0.55 }}>
            {series.map((s) => (s.values[i] ? <i key={s.name} style={{ height: `${(s.values[i] / max) * 100}%`, background: s.color }} /> : null))}
          </div>
        ))}
        {hover !== null && (
          <div className="tip" style={{ left: `${((hover + 0.5) / dates.length) * 100}%`, top: 0, bottom: 'auto', transform: `translateX(${hover > dates.length / 2 ? '-105%' : '5%'})`, whiteSpace: 'normal', minWidth: 140 }}>
            <div>{dates[hover].full}</div>
            {series.map((s) => <div key={s.name}><i style={{ display: 'inline-block', width: 8, height: 8, borderRadius: 2, background: s.color, marginRight: 6 }} />{s.name}: {fmtNum(s.values[hover] ?? 0)}</div>)}
          </div>
        )}
      </div>
      <div className="collabels" aria-hidden style={{ display: 'flex', justifyContent: 'space-between' }}>
        {dates.map((d, i) => (i % step === 0 || i === dates.length - 1 ? <span key={d.full}>{d.short}</span> : null))}
      </div>
      <div className="legend" style={{ marginTop: 8 }}>
        {series.map((s) => <span key={s.name}><i style={{ background: s.color }} />{s.name} <b>{fmtNum(s.values.reduce((a, b) => a + b, 0))}</b></span>)}
      </div>
    </div>
  )
}

/** Ring chart for parts of a whole; the total sits in the middle. */
export function Donut({ parts, center, size = 150 }: { parts: { label: string; value: number; color: string }[]; center: string; size?: number }) {
  const total = parts.reduce((a, p) => a + p.value, 0)
  const r = 54, c = 2 * Math.PI * r
  let off = 0
  return (
    <div className="donut-wrap">
      <svg width={size} height={size} viewBox="0 0 140 140" role="img" aria-label={parts.map((p) => `${p.label} ${p.value}`).join(', ')}>
        <circle cx={70} cy={70} r={r} fill="none" stroke="var(--line)" strokeWidth={18} />
        {total > 0 && parts.filter((p) => p.value).map((p) => {
          const len = (p.value / total) * c
          const el = <circle key={p.label} cx={70} cy={70} r={r} fill="none" stroke={p.color} strokeWidth={18} strokeDasharray={`${len} ${c - len}`} strokeDashoffset={-off} transform="rotate(-90 70 70)"><title>{`${p.label}: ${fmtNum(p.value)}`}</title></circle>
          off += len
          return el
        })}
        <text x={70} y={68} textAnchor="middle" style={{ font: '700 22px var(--f-display)', fill: 'currentColor' }}>{fmtNum(total)}</text>
        <text x={70} y={88} textAnchor="middle" style={{ font: '500 11px var(--f-body, sans-serif)', fill: 'var(--muted)' }}>{center}</text>
      </svg>
      <div className="donut-legend">
        {parts.map((p) => <div key={p.label}><i style={{ background: p.color }} />{p.label} <b>{fmtNum(p.value)}</b> <span className="muted">{total ? Math.round((p.value / total) * 100) : 0}%</span></div>)}
      </div>
    </div>
  )
}
