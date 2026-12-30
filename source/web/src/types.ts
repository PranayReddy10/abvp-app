export interface Me {
  id: number
  /** Profile strength: percent filled and what to add next. */
  completion?: { percent: number; todo: { key: string; label: string }[] }
  name: string | null
  mobile: string
  email: string | null
  email_updates?: boolean
  prant: string | null
  institution: string | null
  occupation: string | null
  gender: string | null
  is_member: boolean
  /** Holds a dayitva this term (or is an admin): may open Sangathan. */
  sangathan?: boolean
  has_password?: boolean
  mobile_verified?: boolean
  email_verified?: boolean
  verify_contacts?: boolean
  google_linked?: boolean
  apple_linked?: boolean
  missing?: string[]
  permissions?: string[]
  profile: Profile | null
  application: { status: string; submitted_at: string | null; decision_note: string | null; reviewing_office: string | null } | null
}

export interface JourneyRole { title: string; level: string | null; place: string | null; from: number | null; to: number | null }
export interface Journey {
  status: 'active' | 'former' | 'supporter'
  joined_year: number | null; joined_place: string | null
  roles: JourneyRole[]
  now_doing: string | null; now_details: string | null; now_city: string | null
  can_help: string[]; note: string | null
}

export interface Profile {
  journey?: Journey | null
  journey_summary?: string | null
  full_name: string
  member_id: string | null
  username?: string | null
  photo_url: string | null
  verified?: boolean
  gender?: string | null
  date_of_birth?: string | null
  org_unit?: { id: number; name: string; label: string } | null
  institution?: string | null
  course?: string | null
  study_year?: string | null
  bio?: string | null
  membership_status?: string
  vibhags?: { id: number; name: string; code: string }[]
}

export interface OrgUnit { id: number; parent_id: number | null; type: string; name: string; children_count?: number }
export interface Vibhag { id: number; name: string; code: string; description: string | null }

export interface GuideEvent {
  id: number
  title: string
  venue: string
  starts_at: string
  ends_at: string
  cover_url: string | null
  helpline: string | null
  description: string | null
  delegate_registration_open: boolean
}

/** forms: which forms admin switched on. Both off → the whole guide is open without sign-in. */
export interface GuideSummary { event: GuideEvent; open_first: boolean; live: boolean; forms?: { delegate: boolean; return: boolean } }

export interface Contact { id: number; name: string; role: string | null; is_lead: boolean; phone: string | null; verified: boolean }

export interface GuideItem {
  id: number
  kind: string
  /** Exhibition: timeline milestone, martyr or showcase stall. */
  variant?: 'timeline' | 'martyr' | 'showcase' | null
  title: string
  subtitle: string | null
  region: string | null
  regions?: string[]
  meals?: { name: string; starts_at: string; ends_at: string; menu?: string[] }[]
  description: string | null
  location: string | null
  landmark: string | null
  color: string | null
  timings: string | null
  /** Sessions: the time slot (UTC ISO; show in India time) and who is addressing. */
  starts_at?: string | null
  ends_at?: string | null
  speakers?: { name: string; role: string | null }[]
  tags: string[]
  steps: string[]
  map_url: string | null
  lat: number | null
  lng: number | null
  distance_km: number | null
  distance_is_road: boolean
  travel_time: string | null
  directions_url: string | null
  photo_urls: string[]
  videos?: { url: string | null; title: string | null; kind: 'file' | 'youtube' | 'link'; thumb_url: string | null }[]
  contacts: Contact[]
}

export interface Hub extends GuideSummary {
  sections: { kind: string; title: string; hindi: string; count: number }[]
  my_region: string | null
  my_stays: GuideItem[]
  signed_in: boolean
  open_tickets: number
  campus_map?: CampusMap | null
  /** The bed this person was given: hostel, room and its guide page (Pramukh to call). */
  my_room?: { stay: string; room: string; address: string | null; checked_in: boolean; item: GuideItem | null } | null
}

/** A picture of the whole conference place with guide places pinned on it (x, y: % from left and top). */
export interface CampusMap {
  url: string
  width: number | null
  height: number | null
  pins: { id: number; kind: string; title: string; location: string | null; color: string | null; section: string; x: number; y: number }[]
}

export interface Help {
  id: number
  category: string
  category_label: string
  message: string
  status: string
  at: string
  /** HD-0042 – the number the help desk and the person both use. */
  ticket_no?: string
  /** Closed tickets take no new messages; can_reopen says whether this person may reopen it. */
  closed?: boolean
  can_reopen?: boolean
  event: { id: number; title: string }
  replies: { id: number; mine: boolean; by: string | null; from_team: boolean; body: string; at: string }[]
}

export interface Pass {
  registration_id: number
  status: string
  kind: string
  name: string
  token: string | null
  checked_in_at: string | null
  event: { id: number; title: string; venue: string; starts_at: string; ends_at: string }
}

export interface Delegate {
  event: { id: number; title: string; venue: string; starts_at: string; ends_at: string }
  open: boolean
  registration: null | {
    id: number; status: string; kind: string; full_name: string; pass_token: string | null
    details: { first_name?: string; surname?: string; mobile?: string; email?: string | null; responsibility?: string; gender?: string; prant?: string; institution?: string | null; food?: string; emergency_name?: string; emergency_phone?: string }
    travel: null | { mode: string; reference: string | null; arrival_point: string; arriving_at: string; departing_at: string | null; needs_pickup: boolean; needs_stay: boolean; notes: string | null }
  }
  prefill: { full_name: string | null; first_name?: string | null; surname?: string | null; mobile?: string | null; email?: string | null; responsibility?: string | null; gender: string | null; prant: string | null; institution: string | null }
  options: { prants: string[]; arrival_points: string[]; modes: { key: string; label: string }[]; food: { key: string; label: string }[] }
}

export interface MyPickup {
  status: 'waiting' | 'assigned' | 'picked_up'
  arrival_point: string | null; arriving_at: string | null
  vehicle: { name: string; number: string | null; pickup_point: string | null; pickup_item_id: number | null; map_url: string | null; departs_at: string | null; incharge_name: string | null; incharge_phone: string | null } | null
  volunteer: { name: string; phone: string | null } | null
  note: string | null
}
