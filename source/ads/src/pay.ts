import { api } from './api'

declare global {
  interface Window { Cashfree?: (o: { mode: string }) => { checkout: (o: { paymentSessionId: string; redirectTarget?: string }) => Promise<unknown> } }
}

function loadSdk(): Promise<void> {
  if (window.Cashfree) return Promise.resolve()
  return new Promise((resolve, reject) => {
    const s = document.createElement('script')
    s.src = 'https://sdk.cashfree.com/js/v3/cashfree.js'
    s.onload = () => resolve()
    s.onerror = () => reject(new Error('Could not open the payment page. Check your connection and try again.'))
    document.head.appendChild(s)
  })
}

/** Starts Cashfree checkout for a promotion; the page leaves and comes back to /promotions/:id. */
export async function payFor(id: number) {
  const r = await api.post<{ payment_session_id: string; mode: string }>(`/promotions/${id}/pay`)
  await loadSdk()
  await window.Cashfree!({ mode: r.mode }).checkout({ paymentSessionId: r.payment_session_id, redirectTarget: '_self' })
}
