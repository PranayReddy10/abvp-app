/** "My ABVP journey" that a member filled in the app or website: read-only in admin. */
export interface Journey {
  status: 'active' | 'former' | 'supporter'
  joined_year: number | null; joined_place: string | null
  roles: { title: string; level: string | null; place: string | null; from: number | null; to: number | null }[]
  now_doing: string | null; now_details: string | null; now_city: string | null
  can_help: string[]; note: string | null; updated_at?: string
}

const STATUS: Record<Journey['status'], string> = { active: 'Active karyakarta', former: 'Former karyakarta', supporter: 'Supporter / well-wisher' }
const LEVEL: Record<string, string> = { unit: 'Unit', nagar: 'Nagar', district: 'District', vibhag: 'Vibhag', prant: 'Prant', kshetra: 'Kshetra', national: 'National', other: 'Other' }
const NOW: Record<string, string> = { student: 'Studying', job: 'Job', business: 'Business', profession: 'Professional (doctor, lawyer…)', public_life: 'Public life / politics', farming: 'Farming', teaching: 'Teaching', homemaker: 'Homemaker', retired: 'Retired', other: 'Other' }
const HELP: Record<string, string> = { mentor: '🧭 Guide students', volunteer: '🙌 Volunteer at events', speak: '🎤 Speak at programmes', donate: '💝 Support financially', network: '🤝 Connect people' }

export function JourneyCard({ j }: { j: Journey | null | undefined }) {
  if (!j) return null
  const years = new Date().getFullYear() - (j.joined_year ?? new Date().getFullYear())
  return (
    <section className="card journey-card">
      <div className="toolbar" style={{ justifyContent: 'space-between' }}>
        <h3 style={{ margin: 0 }}>🪔 ABVP journey</h3>
        <span className={`pill ${j.status === 'active' ? 'ok' : j.status === 'former' ? 'info' : ''}`}>{STATUS[j.status]}</span>
      </div>
      <div className="jr-facts">
        {j.joined_year && <div><small>With ABVP since</small><b>{j.joined_year}{years > 0 ? ` · ${years} years` : ''}</b></div>}
        {j.joined_place && <div><small>Joined at</small><b>{j.joined_place}</b></div>}
        {j.now_doing && <div><small>Now</small><b>{NOW[j.now_doing] ?? j.now_doing}{j.now_details ? ` – ${j.now_details}` : ''}</b></div>}
        {j.now_city && <div><small>Lives in</small><b>{j.now_city}</b></div>}
      </div>
      {j.roles.length > 0 && <>
        <h4 className="jr-h">Responsibilities held</h4>
        <ol className="jr-roles">
          {j.roles.map((r, i) => (
            <li key={i}><b>{r.title}</b><span className="muted">{[r.level ? LEVEL[r.level] : null, r.place, r.from ? `${r.from}–${r.to ?? 'now'}` : null].filter(Boolean).join(' · ')}</span></li>
          ))}
        </ol>
      </>}
      {j.can_help.length > 0 && <>
        <h4 className="jr-h">Can help with</h4>
        <div className="toolbar">{j.can_help.map((h) => <span key={h} className="pill">{HELP[h] ?? h}</span>)}</div>
      </>}
      {j.note && <p style={{ margin: '12px 0 0', whiteSpace: 'pre-wrap' }}>{j.note}</p>}
    </section>
  )
}
