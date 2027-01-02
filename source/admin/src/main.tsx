import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { BrowserRouter, Navigate, Route, Routes } from 'react-router-dom'
import { AuthProvider, useAuth } from './auth'
import Layout from './components/Layout'
import Analytics from './pages/Analytics'
import Approvals from './pages/Approvals'
import Notify from './pages/Notify'
import EmailUpdates from './pages/EmailUpdates'
import WhatsAppMessages from './pages/WhatsAppMessages'
import WhatsAppInbox from './pages/WhatsAppInbox'
import ChatReports from './pages/ChatReports'
import Circulars from './pages/Circulars'
import Thoughts from './pages/Thoughts'
import EventDetail from './pages/EventDetail'
import Events from './pages/Events'
import Meetings from './pages/Meetings'
import Reports from './pages/Reports'
import VibhagUpdates from './pages/VibhagUpdates'
import Dashboard from './pages/Dashboard'
import Login from './pages/Login'
import Members from './pages/Members'
import Person from './pages/Person'
import Moderation from './pages/Moderation'
import Ads from './pages/Ads'
import Promotions from './pages/Promotions'
import HelpDesk from './pages/HelpDesk'
import Roles from './pages/Roles'
import Settings from './pages/Settings'
import Security from './pages/Security'
import Account from './pages/Account'
import Areas from './pages/Areas'
import ConferenceTeam from './pages/ConferenceTeam'
import Sangathan from './pages/Sangathan'
import Vibhags from './pages/Vibhags'
import './styles.css'
import './pages/pages.css'

function App() {
  const { me, loading } = useAuth()
  if (loading) return <div className="login"><p className="muted">Loading…</p></div>
  if (!me) return <Login />

  return (
    <Routes>
      <Route element={<Layout />}>
        <Route index element={<Dashboard />} />
        <Route path="approvals" element={<Approvals />} />
        <Route path="members" element={<Members />} />
        <Route path="member-chat" element={<ChatReports />} />
        <Route path="people/:id" element={<Person />} />
        <Route path="vibhags" element={<Vibhags />} />
        <Route path="roles" element={<Roles />} />
        <Route path="analytics" element={<Analytics />} />
        <Route path="meetings" element={<Meetings />} />
        <Route path="events" element={<Events />} />
        <Route path="events/:id" element={<EventDetail />} />
        <Route path="circulars" element={<Circulars />} />
        <Route path="thoughts" element={<Thoughts />} />
        <Route path="notify" element={<Notify />} />
        <Route path="email-updates" element={<EmailUpdates />} />
        <Route path="whatsapp" element={<WhatsAppMessages />} />
        <Route path="whatsapp-inbox" element={<WhatsAppInbox />} />
        <Route path="reports" element={<Reports />} />
        <Route path="updates" element={<VibhagUpdates />} />
        <Route path="moderation" element={<Moderation />} />
        <Route path="ads" element={<Ads />} />
        <Route path="promotions" element={<Promotions />} />
        <Route path="help-desk" element={<HelpDesk />} />
        <Route path="settings" element={<Settings />} />
        <Route path="security" element={<Security />} />
        <Route path="account" element={<Account />} />
        <Route path="areas" element={<Areas />} />
        <Route path="conference-team" element={<ConferenceTeam />} />
        <Route path="sangathan" element={<Sangathan />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Route>
    </Routes>
  )
}

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <BrowserRouter>
      <AuthProvider>
        <App />
      </AuthProvider>
    </BrowserRouter>
  </StrictMode>,
)
