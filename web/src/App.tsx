import { useEffect, useState } from "react";
import type { Session } from "@supabase/supabase-js";
import { supabase, type Profile } from "./lib/supabase";
import AuthView from "./views/AuthView";
import EventsView from "./views/EventsView";
import PlanView from "./views/PlanView";
import FriendsView from "./views/FriendsView";
import ProfileView from "./views/ProfileView";

type Tab = "events" | "plan" | "friends" | "profile";
const TABS: { id: Tab; label: string; icon: string }[] = [
  { id: "events", label: "Lopp", icon: "🏁" },
  { id: "plan", label: "Planera", icon: "🗓️" },
  { id: "friends", label: "Vänner", icon: "👥" },
  { id: "profile", label: "Profil", icon: "👤" },
];

export default function App() {
  const [session, setSession] = useState<Session | null | undefined>(undefined);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [tab, setTab] = useState<Tab>(() => (localStorage.getItem("pedly-tab") as Tab) || "events");

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => setSession(data.session));
    const { data } = supabase.auth.onAuthStateChange((_e, s) => setSession(s));
    return () => data.subscription.unsubscribe();
  }, []);

  useEffect(() => {
    if (!session) { setProfile(null); return; }
    supabase.from("pedly_profiles").select("*").eq("id", session.user.id).maybeSingle().then(async ({ data }) => {
      if (data) { setProfile(data as Profile); return; }
      // first sign-in: create the profile from the name given at sign-up
      const name = (session.user.user_metadata?.display_name as string) || session.user.email?.split("@")[0] || "Cyklist";
      const { data: created } = await supabase.from("pedly_profiles")
        .insert({ id: session.user.id, display_name: name.slice(0, 32).padEnd(2, "_") }).select().single();
      if (created) setProfile(created as Profile);
    });
  }, [session]);

  useEffect(() => { try { localStorage.setItem("pedly-tab", tab); } catch { /* private mode */ } }, [tab]);

  if (session === undefined) return <div className="splash"><Logo big /></div>;
  if (!session) return <AuthView />;
  if (!profile) return <div className="splash"><Logo big /><p className="muted">Laddar din profil…</p></div>;

  return (
    <div className="shell">
      <header className="topbar">
        <Logo />
        <nav className="tabs">
          {TABS.map((t) => (
            <button key={t.id} className={tab === t.id ? "tab active" : "tab"} onClick={() => setTab(t.id)}>
              <span className="tab-icon" aria-hidden>{t.icon}</span>
              <span>{t.label}</span>
            </button>
          ))}
        </nav>
      </header>
      <main className="content" key={tab}>
        {tab === "events" && <EventsView me={profile} />}
        {tab === "plan" && <PlanView me={profile} />}
        {tab === "friends" && <FriendsView me={profile} />}
        {tab === "profile" && <ProfileView me={profile} onChange={setProfile} />}
      </main>
    </div>
  );
}

export function Logo({ big }: { big?: boolean }) {
  return (
    <div className={big ? "logo big" : "logo"}>
      <span className="logo-tile" aria-hidden>
        <svg viewBox="0 0 24 24" width="60%" height="60%"><circle cx="6" cy="16" r="4" fill="none" stroke="#111" strokeWidth="2.2" /><circle cx="18" cy="16" r="4" fill="none" stroke="#111" strokeWidth="2.2" /><path d="M6 16l4-8h5l3 8M10 8l4 8M13 5h3" fill="none" stroke="#111" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" /></svg>
      </span>
      <span className="logo-text">Pedly</span>
    </div>
  );
}
