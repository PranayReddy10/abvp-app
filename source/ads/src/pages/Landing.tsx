import { signInUrl } from '../api'
import { KIND_ICON } from '../lib'

const ITEMS = [
  ['post', 'Boost a post or reel', 'Put your best post in front of thousands of karyakartas.'],
  ['profile', 'Boost your profile', 'Get more followers with a View profile card.'],
  ['tag', 'Profile tag', 'A highlighted tag under your name, like “🎓 State topper 2026”.'],
  ['birthday', 'Birthday wishes', 'Wish a friend or leader happy birthday in front of everyone.'],
  ['business', 'Business promotion', 'Your shop, coaching institute or service.'],
  ['event', 'Event or registration', 'Get students in your prant to register.'],
  ['link', 'Promote a link', 'Your website, YouTube or Instagram page.'],
  ['app', 'App promotion', 'Get people to install your app.'],
]

export default function Landing() {
  return (
    <>
      <section className="hero">
        <span className="eyebrow">ABVP Connect Ads</span>
        <h1>Reach every karyakarta,<br />in every prant.</h1>
        <p className="lead">Promote your post, profile, event or business inside the ABVP Connect app and website. Pick your states, set a daily budget, pay by UPI or card.</p>
        <div className="row gap">
          <a className="btn primary" href={signInUrl()}>Sign in with ABVP Connect</a>
          <span className="muted small">Uses your ABVP Connect account. Already signed in on the website? It opens straight away.</span>
        </div>
      </section>
      <section className="grid kinds">
        {ITEMS.map(([k, t, d]) => (
          <div key={k} className="card kind-card static"><span className="kicon">{KIND_ICON[k]}</span><b>{t}</b><span className="muted small">{d}</span></div>
        ))}
      </section>
      <section className="card steps">
        <div><b>1. Create</b><span className="muted small">Choose what to promote and who should see it.</span></div>
        <div><b>2. Pay</b><span className="muted small">UPI, cards or net banking through Cashfree.</span></div>
        <div><b>3. Checked</b><span className="muted small">The team approves it, usually within a day.</span></div>
        <div><b>4. Live</b><span className="muted small">Watch views and taps grow every day.</span></div>
      </section>
    </>
  )
}
