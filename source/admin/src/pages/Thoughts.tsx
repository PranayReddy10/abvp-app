import ThoughtSettings from '../components/ThoughtSettings'

/** Thought for today: its own page in the side menu. */
export default function Thoughts() {
  return (
    <main className="content">
      <div className="page-head"><h1>Thought for today</h1></div>
      <div style={{ maxWidth: 760 }}><ThoughtSettings /></div>
    </main>
  )
}
