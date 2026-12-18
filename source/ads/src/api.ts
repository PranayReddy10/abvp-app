// ABVP Connect API client for the ads portal. Same server and envelope as the app and website.
const BASE = (import.meta.env.VITE_API_URL ?? 'http://localhost:8000/api/v1').replace(/\/$/, '')
export const WEB = (import.meta.env.VITE_WEB_URL ?? 'http://localhost:5175').replace(/\/$/, '')
const TOKEN_KEY = 'abvp.ads.token'

export class ApiError extends Error {
  code: string
  status: number
  constructor(status: number, code: string, message: string) {
    super(message)
    this.status = status
    this.code = code
  }
}

export const token = {
  get: (): string | null => { try { return localStorage.getItem(TOKEN_KEY) } catch { return null } },
  set: (t: string) => { try { localStorage.setItem(TOKEN_KEY, t) } catch { /* private mode */ } },
  clear: () => { try { localStorage.removeItem(TOKEN_KEY) } catch { /* private mode */ } },
}

async function request<T>(method: string, path: string, body?: unknown): Promise<T> {
  const headers: Record<string, string> = { Accept: 'application/json' }
  const t = token.get()
  if (t) headers.Authorization = `Bearer ${t}`
  const isForm = body instanceof FormData
  if (body !== undefined && !isForm) headers['Content-Type'] = 'application/json'
  let res: Response
  try {
    res = await fetch(BASE + path, { method, headers, body: body === undefined ? undefined : isForm ? body : JSON.stringify(body) })
  } catch {
    throw new ApiError(0, 'NETWORK', 'Cannot reach the server. Check your connection and try again.')
  }
  const json = await res.json().catch(() => null)
  if (!res.ok || !json?.success) {
    if (res.status === 401 && path !== '/auth/handoff/exchange') {
      token.clear()
      window.dispatchEvent(new Event('abvp-ads:signed-out'))
    }
    const err = json?.error ?? {}
    throw new ApiError(res.status, err.code ?? `HTTP_${res.status}`, err.message ?? 'Something went wrong.')
  }
  return json.data as T
}

export const api = {
  get: <T>(p: string) => request<T>('GET', p),
  post: <T>(p: string, b: unknown = {}) => request<T>('POST', p, b),
  del: <T>(p: string) => request<T>('DELETE', p),
}

/** Opens the main website's sign-in, which sends the person straight back here signed in. */
export const signInUrl = () => `${WEB}/promote`

export interface Kind { key: string; label: string; about: string; cpm: number; min_per_day: number }
export interface MyPost { id: number; body: string; thumb: string | null; is_video: boolean; at: string }
export interface Options {
  enabled: boolean; payments_ready: boolean; mode: 'sandbox' | 'production'; max_days: number
  kinds: Kind[]; ctas: string[]; states: string[]; posts: MyPost[]
  me: { name: string; username: string | null; member_id: string | null; photo_url: string | null; has_mobile: boolean }
}
export interface Preview {
  id: number; kind: string; advertiser: string; body: string | null; media_type: string; media_url: string | null
  link_url: string | null; cta_label: string | null
}
export interface Promotion {
  id: number; kind: string; kind_label: string; status: string; review_status: string | null; review_note: string | null
  payment_status: string | null; preview: Preview; tag_text: string | null; per_day: number; days: number | null
  amount_rupees: number; audience_states: string[] | null; views_total: number | null; impressions: number; clicks: number
  spent_rupees: number | null; starts_at: string | null; ends_at: string | null; paid_at: string | null; refunded_at: string | null; created_at: string
}
