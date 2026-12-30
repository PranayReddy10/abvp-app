import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import { BrowserRouter, Navigate, Route, Routes, useParams } from 'react-router-dom'
import { AuthProvider, useAuth } from './auth'
import Layout from './components/Layout'
import { ForgotPassword, Login, Signup } from './pages/Auth'
import Community from './pages/Community'
import Delegate from './pages/Delegate'
import ReturnTravel from './pages/ReturnTravel'
import { GuideHub, GuideSection } from './pages/Guide'
import CampusMapPage from './pages/CampusMap'
import Home from './pages/Home'
import Me from './pages/Me'
import Blocked from './pages/Blocked'
import Sangathan from './pages/Sangathan'
import DayitvaRequests from './pages/DayitvaRequests'
import Profile from './pages/Profile'
import Journey from './pages/Journey'
import { EventPage, Events } from './pages/Events'
import Team from './pages/Team'
import Support from './pages/Support'
import Search from './pages/Search'
import Person from './pages/Person'
import TeamDelegates from './pages/TeamDelegates'
import Complete from './pages/Complete'
import Promote from './pages/Promote'
import GetApp from './pages/GetApp'
import { ChildSafety, DeleteAccount, Privacy, Terms } from './pages/Legal'
import { initSite } from './analytics'
import { initI18n } from './i18n'
import './styles.css'

/** The public website is for visitors; signed-in members land on their own home (/me). */
/** abvpconnect.org/@username opens that member's profile; any other unknown address shows Home. */
function AtProfile() {
  const { handle = '' } = useParams()
  return handle.startsWith('@') ? <Person /> : <Home />
}

function HomeOrMe() {
  const { me } = useAuth()
  return me ? <Navigate to="/me" replace /> : <Home />
}

initSite()
initI18n()

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <AuthProvider>
      <BrowserRouter>
        <Routes>
          <Route element={<Layout />}>
            <Route index element={<HomeOrMe />} />
            <Route path="guide/:id" element={<GuideHub />} />
            <Route path="guide/:id/map" element={<CampusMapPage />} />
            <Route path="guide/:id/return" element={<ReturnTravel />} />
            <Route path="guide/:id/:kind" element={<GuideSection />} />
            <Route path="conference/:id/register" element={<Delegate />} />
            <Route path="support/:id" element={<Support />} />
            <Route path="community" element={<Community />} />
            <Route path="community/post/:id" element={<Community />} />
            <Route path="events" element={<Events />} />
            <Route path="conference/team" element={<Team />} />
            <Route path="conference/team/:teamId/delegates" element={<TeamDelegates />} />
            <Route path="events/:id" element={<EventPage />} />
            <Route path="me" element={<Me />} />
            <Route path="me/edit" element={<Profile />} />
            <Route path="me/journey" element={<Journey />} />
            <Route path="me/blocked" element={<Blocked />} />
            <Route path="sangathan/requests" element={<DayitvaRequests />} />
            <Route path="sangathan" element={<Sangathan />} />
            <Route path="sangathan/:unitId" element={<Sangathan />} />
            <Route path="search" element={<Search />} />
            <Route path="people/:memberId" element={<Person />} />
            <Route path=":handle" element={<AtProfile />} />
            <Route path="welcome" element={<Complete />} />
            <Route path="promote" element={<Promote />} />
            <Route path="privacy" element={<Privacy />} />
            <Route path="terms" element={<Terms />} />
            <Route path="delete-account" element={<DeleteAccount />} />
            <Route path="child-safety" element={<ChildSafety />} />
            <Route path="app" element={<GetApp />} />
            <Route path="login" element={<Login />} />
            <Route path="forgot-password" element={<ForgotPassword />} />
            <Route path="signup" element={<Signup />} />
            <Route path="*" element={<Home />} />
          </Route>
        </Routes>
      </BrowserRouter>
    </AuthProvider>
  </StrictMode>,
)
