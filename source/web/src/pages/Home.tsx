import AppBadges from '../components/AppBadges'
import { motion, useScroll, useTransform } from 'framer-motion'
import { useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { QRCodeSVG } from 'qrcode.react'
import { useAuth } from '../auth'
import { useConference } from '../components/Layout'
import { ConferenceNow, useConferenceNow } from '../components/ConferenceNow'
import { useSeo } from '../seo'
import { useFetch } from '../useFetch'
import { Icon, Reveal, fmtDate, useCountdown, type IconName } from '../components/ui'
import { ThemeArt, ThemeLine, themeHeroStyle, useSiteTheme } from '../components/ThemeBanner'
import { t, useLang } from '../i18n'
import './home.css'

type HPost = {
  id: number
  body: string | null
  photo_urls: string[]
  thumb_urls?: string[]
  likes: number
  comments: number
  author: { name: string; place: string | null; verified: boolean; photo_url: string | null }
}
type Highlights = { posts: HPost[]; stats: { members: number; posts: number; prants: number } }

const words = (s: string, delay = 0) => s.split(' ').map((w, i) => (
  <motion.span key={i} style={{ display: 'inline-block', marginRight: '.24em' }}
    initial={{ y: '110%', opacity: 0 }} animate={{ y: 0, opacity: 1 }}
    transition={{ duration: .7, delay: delay + i * .07, ease: [.2, .7, .2, 1] }}>{w}</motion.span>
))

const compact = (n: number) => n >= 100000 ? `${(n / 100000).toFixed(n >= 1000000 ? 0 : 1).replace(/\.0$/, '')}L+`
  : n >= 1000 ? `${(n / 1000).toFixed(n >= 10000 ? 0 : 1).replace(/\.0$/, '')}K+` : String(n)

const initials = (name: string) => name.split(/\s+/).filter(Boolean).slice(0, 2).map((w) => w[0]).join('').toUpperCase()

/** "Starts in" and the timer until the first day; then which day and the session now. */
function Countdown({ id, iso, ends }: { id: number; iso: string; ends: string }) {
  const { phase, data } = useConferenceNow(id, iso, ends)
  const c = useCountdown(iso)
  if (phase !== 'before') return <ConferenceNow eventId={id} data={data} phase={phase} />
  return (
    <div className="countdown" aria-label={`${c.d} days ${c.h} hours to go`}>
      {[[c.d, 'Days'], [c.h, 'Hours'], [c.m, 'Minutes'], [c.s, 'Seconds']].map(([v, l]) => (
        <div key={l}><b>{String(v).padStart(2, '0')}</b><span>{l}</span></div>
      ))}
    </div>
  )
}

const FEATURES: { icon: IconName; title: string; text: string; a: string; b: string }[] = [
  { icon: 'users', title: 'Community', text: 'Share photos and work from your unit. Like, reply, repost and tag fellow karyakartas.', a: '#FF8A3D', b: '#E3620C' },
  { icon: 'camera', title: 'Reels', text: 'Swipe through short videos from campuses across Bharat.', a: '#F5679B', b: '#C2185B' },
  { icon: 'search', title: 'Explore', text: 'Find posts, members and #hashtags in one search.', a: '#4F8DF7', b: '#2557C7' },
  { icon: 'edit', title: 'Chhatra Shakti', text: 'Fresh stories and reports from the organisation, every day.', a: '#E35D5D', b: '#A62B2B' },
  { icon: 'flag', title: 'Sangathan', text: 'From the Kendriya team to your prant and vibhag, all in one tree.', a: '#9B6BFF', b: '#6A3FD9' },
  { icon: 'calendar', title: 'Events', text: 'Upcoming programmes near you, with the full guide for big conferences.', a: '#22B07D', b: '#0E7C55' },
  { icon: 'qr', title: 'Profile & QR', text: 'Your member ID, dayitva and a QR code anyone can scan to follow you.', a: '#F2A93B', b: '#C47A0C' },
  { icon: 'support', title: 'Help desk', text: 'Chat with the help desk or raise a ticket and track its status.', a: '#20A4B5', b: '#11707D' },
]

const SHOWCASE: { img: string; eyebrow: string; title: string; text: string; points: string[] }[] = [
  {
    img: '/img/app2-profile.webp', eyebrow: 'Your profile',
    title: 'Your identity, your dayitva.',
    text: 'Every member gets a member ID and a username. Your Sangathan dayitva shows on your profile, and your phone number stays private unless you choose to share it.',
    points: ['Followers, posts and a photo grid', 'Dayitva tags on your profile', 'QR code to share in one scan'],
  },
  {
    img: '/img/app2-sangathan.webp', eyebrow: 'Sangathan',
    title: 'Know who leads, at every level.',
    text: 'Karyakartas see the whole Sangathan tree – Kendriya team, prant, vibhag and every team – and can request a correction if something is missing.',
    points: ['Kendriya team to your vibhag', 'Teams like Social Media and Think India', 'Request a change, track its status'],
  },
  {
    img: '/img/app2-notifications.webp', eyebrow: 'Notifications',
    title: 'Never miss an update.',
    text: 'New followers, likes, replies, tags, circulars and meeting invites – grouped by day so you can catch up in seconds.',
    points: ['Official circulars from your prant', 'Meeting and event reminders', 'Replies and tags on your posts'],
  },
]

const FAQ: [string, string][] = [
  ['What is ABVP Connect?', 'ABVP Connect is the community app for Akhil Bharatiya Vidyarthi Parishad – for members to share work from their units, follow karyakartas, read Chhatra Shakti, see events and reach the help desk.'],
  ['Who can join?', 'Any student or karyakarta can create an account with a mobile number or email. Everyone who signs up gets a member ID.'],
  ['Is it free?', 'Yes. ABVP Connect is free on Android, iPhone and the website.'],
  ['Which languages are available?', 'English, Hindi and Telugu. You can switch the language at any time.'],
  ['Is my phone number shown to others?', 'No. Your phone number is hidden by default. You choose who can see it in your privacy settings.'],
]

export default function Home() {
  useLang()
  const { conf } = useConference()
  const { me } = useAuth()
  const hl = useFetch<Highlights>('/public/highlights')
  const hero = useRef<HTMLElement>(null)
  const { scrollYProgress } = useScroll({ target: hero, offset: ['start start', 'end start'] })
  const phonesY = useTransform(scrollYProgress, [0, 1], [0, 120])
  const textY = useTransform(scrollYProgress, [0, 1], [0, 50])
  const [open, setOpen] = useState<number | null>(0)
  const theme = useSiteTheme()

  const e = conf?.event
  // The conference card only while it is coming up or running.
  const confOn = !!e && new Date(e.ends_at).getTime() > Date.now() - 86400000
  const stats = hl.data?.stats
  const posts = (hl.data?.posts ?? []).filter((p) => p.photo_urls?.length)

  useSeo({
    title: 'ABVP Connect – the community app for ABVP karyakartas',
    description: 'Share work from your unit, follow karyakartas across Bharat, read Chhatra Shakti, know your Sangathan and see events – in English, Hindi and Telugu. Free on Android, iPhone and the web.',
    path: '/',
    jsonLd: {
      '@type': 'FAQPage',
      mainEntity: FAQ.map(([q, a]) => ({ '@type': 'Question', name: q, acceptedAnswer: { '@type': 'Answer', text: a } })),
    },
  })

  return (
    <div className="nh">
      {/* ── Hero ─────────────────────────────── */}
      <section className={theme ? 'nh-hero themed' : 'nh-hero'} ref={hero} style={themeHeroStyle(theme)}>
        <div className="nh-glow a" /><div className="nh-glow b" />
        {theme && <ThemeArt t={theme} />}
        <div className="wrap nh-hero-in">
          <motion.div style={{ y: textY }} className="nh-hero-text">
            {theme && <div><ThemeLine t={theme} /></div>}
            <motion.span className="nh-tag" initial={{ opacity: 0, y: 10 }} animate={{ opacity: 1, y: 0 }}>
              <span className="live-dot" /> Akhil Bharatiya Vidyarthi Parishad
            </motion.span>
            <h1>
              <span className="hl">{words(t("Bharat's student"), .1)}</span>
              <span className="hl">{words(t('community,'), .3)} <em>{words(t('in one app.'), .45)}</em></span>
            </h1>
            <motion.p className="nh-lead" initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: .7 }}>
              Share what your unit does, follow karyakartas across the country, read Chhatra Shakti and know your Sangathan.
            </motion.p>
            <motion.p className="nh-motto" translate="no" initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: .9 }}>
              ज्ञान · शील · एकता
            </motion.p>
            <motion.div className="nh-actions" initial={{ opacity: 0, y: 14 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: 1 }}>
              {me ? <Link to="/me" className="btn nh-white">Open my profile <Icon name="arrow" size={18} /></Link>
                : <Link to="/signup" className="btn nh-white">Create free account <Icon name="arrow" size={18} /></Link>}
              <Link to="/community" className="btn glass">Explore the community</Link>
            </motion.div>
            <motion.div initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ delay: 1.15 }}>
              <AppBadges where="home" className="on-dark" />
            </motion.div>
            {stats && stats.members > 0 && (
              <motion.div className="nh-stats" initial={{ opacity: 0, y: 10 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: 1.3 }}>
                <div><b>{compact(stats.members)}</b><span>Members</span></div>
                <div><b>{compact(stats.posts)}</b><span>Posts shared</span></div>
                <div><b>{stats.prants}</b><span>Prants</span></div>
              </motion.div>
            )}
          </motion.div>

          <motion.div className="nh-phones" style={{ y: phonesY }} aria-hidden="true">
            <motion.div className="phone p-left" initial={{ opacity: 0, y: 60, rotate: -14 }} animate={{ opacity: 1, y: 0, rotate: -9 }} transition={{ delay: .35, duration: .9 }}>
              <img src="/img/app2-home.webp" alt="" />
            </motion.div>
            <motion.div className="phone p-right" initial={{ opacity: 0, y: 60, rotate: 14 }} animate={{ opacity: 1, y: 0, rotate: 9 }} transition={{ delay: .5, duration: .9 }}>
              <img src="/img/app2-profile.webp" alt="" />
            </motion.div>
            <motion.div className="phone p-mid" initial={{ opacity: 0, y: 90 }} animate={{ opacity: 1, y: [0, -10, 0] }}
              transition={{ opacity: { delay: .2, duration: .8 }, y: { delay: 1.2, duration: 6, repeat: Infinity, ease: 'easeInOut' } }}>
              <img src="/img/app2-community.webp" alt="" />
            </motion.div>
            <motion.div className="nh-float f1" initial={{ opacity: 0, scale: .8 }} animate={{ opacity: 1, scale: 1 }} transition={{ delay: 1.4 }}>
              <span className="ic" style={{ background: '#FFE4E8', color: '#E0245E' }}><Icon name="heart" size={16} /></span>
              <span><b>482</b> likes</span>
            </motion.div>
            <motion.div className="nh-float f2" initial={{ opacity: 0, scale: .8 }} animate={{ opacity: 1, scale: 1 }} transition={{ delay: 1.6 }}>
              <span className="ic" style={{ background: '#E6F0FF', color: '#2557C7' }}><Icon name="user" size={16} /></span>
              <span>New follower</span>
            </motion.div>
            <motion.div className="nh-float f3" initial={{ opacity: 0, scale: .8 }} animate={{ opacity: 1, scale: 1 }} transition={{ delay: 1.8 }}>
              <span className="ic" style={{ background: '#FFF1E6', color: '#E3620C' }}><Icon name="bell" size={16} /></span>
              <span>New circular</span>
            </motion.div>
          </motion.div>
        </div>
      </section>

      {/* ── Ribbon ───────────────────────────── */}
      <div className="nh-ribbon">
        <div className="wrap">
          <span><Icon name="check" size={18} /> Free to use</span>
          <span><Icon name="globe" size={18} /> English · हिन्दी · తెలుగు</span>
          <span><Icon name="download" size={18} /> Android, iPhone and web</span>
          <span><Icon name="eye" size={18} /> Your number stays private</span>
        </div>
      </div>

      {/* ── Conference (only while it is on) ─── */}
      {confOn && e && (
        <section className="block nh-tight">
          <div className="wrap">
            <Reveal>
              <div className="nh-conf">
                <div>
                  <span className="nh-eyebrow light">National conference</span>
                  <h2>{e.title}</h2>
                  <p><Icon name="pin" size={18} /> {e.venue}</p>
                  <p><Icon name="clock" size={18} /> {fmtDate(e.starts_at)} – {fmtDate(e.ends_at)}</p>
                  <div className="nh-actions">
                    {e.delegate_registration_open && <Link to={me ? `/conference/${e.id}/register` : `/signup?next=/conference/${e.id}/register`} className="btn nh-white">Register as delegate</Link>}
                    <Link to={`/guide/${e.id}`} className="btn glass">Open the conference guide</Link>
                  </div>
                </div>
                <Countdown id={e.id} iso={e.starts_at} ends={e.ends_at} />
              </div>
            </Reveal>
          </div>
        </section>
      )}

      {/* ── Features ─────────────────────────── */}
      <section className="block">
        <div className="wrap">
          <div className="nh-head">
            <Reveal><span className="nh-eyebrow">Everything in one place</span></Reveal>
            <Reveal i={1}><h2 className="h2">Made for every karyakarta.</h2></Reveal>
            <Reveal i={2}><p className="sub">From your unit's latest programme to the Kendriya team – ABVP Connect brings the whole Parishad family together.</p></Reveal>
          </div>
          <div className="nh-features">
            {FEATURES.map((f, i) => (
              <Reveal key={f.title} i={i % 4}>
                <div className="nh-feature">
                  <span className="ic" style={{ background: `linear-gradient(135deg, ${f.a}, ${f.b})` }}><Icon name={f.icon} size={24} /></span>
                  <h3>{f.title}</h3>
                  <p>{f.text}</p>
                </div>
              </Reveal>
            ))}
          </div>
        </div>
      </section>

      {/* ── Live from the community ──────────── */}
      {posts.length >= 3 && (
        <section className="block nh-live">
          <div className="wrap">
            <div className="nh-head row">
              <div>
                <Reveal><span className="nh-eyebrow"><span className="live-dot" /> Live from the community</span></Reveal>
                <Reveal i={1}><h2 className="h2">What karyakartas are sharing.</h2></Reveal>
              </div>
              <Reveal i={2}><Link to="/community" className="btn dark">See all posts <Icon name="arrow" size={18} /></Link></Reveal>
            </div>
            <div className="nh-posts">
              {posts.slice(0, 8).map((p, i) => (
                <Reveal key={p.id} i={i % 4}>
                  <Link to={`/community/post/${p.id}`} className="nh-post">
                    <div className="ph"><img src={p.thumb_urls?.[0] || p.photo_urls[0]} alt="" loading="lazy" /></div>
                    <div className="meta" translate="no">
                      <span className="av">{p.author.photo_url ? <img src={p.author.photo_url} alt="" /> : initials(p.author.name)}</span>
                      <div>
                        <b>{p.author.name}{p.author.verified && <span className="tick" aria-label="Verified">✓</span>}</b>
                        {p.author.place && <small>{p.author.place}</small>}
                      </div>
                    </div>
                    {p.body && <p className="body" translate="no">{p.body}</p>}
                    <div className="counts"><span><Icon name="heart" size={15} /> {p.likes}</span><span><Icon name="chat" size={15} /> {p.comments}</span></div>
                  </Link>
                </Reveal>
              ))}
            </div>
          </div>
        </section>
      )}

      {/* ── Showcase ─────────────────────────── */}
      {SHOWCASE.map((s, i) => (
        <section key={s.img} className={`block nh-show ${i % 2 ? 'flip' : ''}`}>
          <div className="wrap nh-show-in">
            <Reveal>
              <div className="nh-show-phone"><div className="phone"><img src={s.img} alt="" loading="lazy" /></div></div>
            </Reveal>
            <div>
              <Reveal><span className="nh-eyebrow">{s.eyebrow}</span></Reveal>
              <Reveal i={1}><h2 className="h2">{s.title}</h2></Reveal>
              <Reveal i={2}><p className="sub">{s.text}</p></Reveal>
              <ul className="nh-points">
                {s.points.map((p, k) => <Reveal key={p} i={3 + k}><li><span><Icon name="check" size={16} /></span>{p}</li></Reveal>)}
              </ul>
            </div>
          </div>
        </section>
      ))}

      {/* ── Chhatra Shakti + languages ────────── */}
      <section className="block">
        <div className="wrap nh-duo">
          <Reveal>
            <div className="nh-duo-card mag">
              <div>
                <span className="nh-eyebrow light">छात्रशक्ति</span>
                <h3>Read Chhatra Shakti</h3>
                <p>Daily stories, reports and highlights from across the organisation – right inside the app.</p>
              </div>
              <div className="phone mini"><img src="/img/app2-magazine.webp" alt="" loading="lazy" /></div>
            </div>
          </Reveal>
          <Reveal i={1}>
            <div className="nh-duo-card lang">
              <div>
                <span className="nh-eyebrow light">Your language</span>
                <h3 translate="no">अपनी भाषा में</h3>
                <p>Use ABVP Connect in English, Hindi or Telugu, and switch at any time.</p>
                <div className="nh-langs" translate="no"><span>English</span><span>हिन्दी</span><span>తెలుగు</span></div>
              </div>
              <div className="phone mini"><img src="/img/app2-home-hi.webp" alt="" loading="lazy" /></div>
            </div>
          </Reveal>
        </div>
      </section>

      {/* ── How to start ─────────────────────── */}
      <section className="block nh-steps-wrap">
        <div className="wrap">
          <div className="nh-head center">
            <Reveal><span className="nh-eyebrow">Get started</span></Reveal>
            <Reveal i={1}><h2 className="h2">Join in three steps.</h2></Reveal>
          </div>
          <div className="nh-steps">
            {[
              ['download', 'Get the app', 'Download from Google Play or the App Store – or use the website.'],
              ['user', 'Create your account', 'Sign up with your mobile number or email and pick your prant and vibhag.'],
              ['users', 'Connect', 'Follow karyakartas, share your unit’s work and stay updated.'],
            ].map(([ic, h, d], i) => (
              <Reveal key={h} i={i}>
                <div className="nh-step">
                  <span className="n">{i + 1}</span>
                  <span className="ic"><Icon name={ic as IconName} size={24} /></span>
                  <h3>{h}</h3>
                  <p>{d}</p>
                </div>
              </Reveal>
            ))}
          </div>
        </div>
      </section>

      {/* ── FAQ ──────────────────────────────── */}
      <section className="block">
        <div className="wrap nh-faq-wrap">
          <div>
            <Reveal><span className="nh-eyebrow">Questions</span></Reveal>
            <Reveal i={1}><h2 className="h2">Frequently asked.</h2></Reveal>
            <Reveal i={2}><p className="sub">Something else? Ask the help desk in the app.</p></Reveal>
            <Reveal i={3}><Link to="/app" className="btn" style={{ marginTop: 20 }}><Icon name="download" size={18} /> Get the app</Link></Reveal>
          </div>
          <div className="nh-faq">
            {FAQ.map(([q, a], i) => (
              <div key={q} className={open === i ? 'qa on' : 'qa'}>
                <button onClick={() => setOpen(open === i ? null : i)} aria-expanded={open === i}>
                  <span>{q}</span><span className="pm" aria-hidden="true">+</span>
                </button>
                <motion.div initial={false} animate={{ height: open === i ? 'auto' : 0, opacity: open === i ? 1 : 0 }} style={{ overflow: 'hidden' }}>
                  <p>{a}</p>
                </motion.div>
              </div>
            ))}
          </div>
        </div>
      </section>

      {/* ── Download ─────────────────────────── */}
      <section className="block nh-tight">
        <div className="wrap">
          <Reveal>
            <div className="nh-cta">
              <div className="nh-glow a" />
              <div className="txt">
                <h2>Get ABVP Connect</h2>
                <p>Free for every student and karyakarta. Scan the code with your phone, or tap your store below.</p>
                <AppBadges where="home" className="on-dark" />
                {!me && <Link to="/signup" className="btn nh-white" style={{ marginTop: 18 }}>Or create an account on the web</Link>}
              </div>
              <div className="qr" translate="no">
                <QRCodeSVG value="https://abvpconnect.org/app" size={150} level="M" bgColor="#ffffff" fgColor="#1b1206" />
                <small>abvpconnect.org/app</small>
              </div>
            </div>
          </Reveal>
        </div>
      </section>
    </div>
  )
}
