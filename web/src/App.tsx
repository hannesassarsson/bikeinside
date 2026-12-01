import { useEffect, useRef, useState } from "react";
import type { Session } from "@supabase/supabase-js";
import { supabase, type Profile } from "./lib/supabase";
import AuthView from "./views/AuthView";
import EventsView from "./views/EventsView";
import PlanView from "./views/PlanView";
import FriendsView, { Avatar } from "./views/FriendsView";
import ProfileView from "./views/ProfileView";
import { Calendar, Flag, LogOut, User, Users } from "./views/Icons";

type Tab = "events" | "plan" | "friends" | "profile";
const TABS = [
  { id: "events" as const, label: "Lopp", Icon: Flag },
  { id: "plan" as const, label: "Planera", Icon: Calendar },
  { id: "friends" as const, label: "Vänner", Icon: Users },
];

export default function App() {
  const [session, setSession] = useState<Session | null | undefined>(undefined);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [tab, setTab] = useState<Tab>(() => (localStorage.getItem("pedly-tab") as Tab) || "events");
  const [menu, setMenu] = useState(false);
  const menuRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => setSession(data.session));
    const { data } = supabase.auth.onAuthStateChange((_e, s) => setSession(s));
    return () => data.subscription.unsubscribe();
  }, []);

  useEffect(() => {
    if (!session) { setProfile(null); return; }
    supabase.from("pedly_profiles").select("*").eq("id", session.user.id).maybeSingle().then(async ({ data }) => {
      if (data) { setProfile(data as Profile); return; }
      const meta = session.user.user_metadata ?? {};
      const name = (meta.display_name as string) || (meta.username as string) || session.user.email?.split("@")[0] || "Cyklist";
      const { data: created } = await supabase.from("pedly_profiles")
        .insert({ id: session.user.id, display_name: name.slice(0, 32).padEnd(2, "_"), username: (meta.username as string) || null })
        .select().single();
      if (created) setProfile(created as Profile);
    });
  }, [session]);

  useEffect(() => { try { localStorage.setItem("pedly-tab", tab); } catch { /* private mode */ } }, [tab]);
  useEffect(() => {
    const close = (e: MouseEvent) => { if (!menuRef.current?.contains(e.target as Node)) setMenu(false); };
    document.addEventListener("mousedown", close);
    return () => document.removeEventListener("mousedown", close);
  }, []);

  if (session === undefined) return <div className="splash"><Logo big /></div>;
  if (!session) return <AuthView />;
  if (!profile) return <div className="splash"><Logo big /><p className="muted">Laddar…</p></div>;

  return (
    <div className="shell">
      <header className="topbar">
        <Logo />
        <nav className="nav">
          {TABS.map(({ id, label, Icon }) => (
            <button key={id} className={tab === id ? "nav-item active" : "nav-item"} onClick={() => setTab(id)}>
              <Icon size={20} /><span>{label}</span>
            </button>
          ))}
          <button className={tab === "profile" ? "nav-item active mobile-only" : "nav-item mobile-only"} onClick={() => setTab("profile")}>
            <User size={20} /><span>Profil</span>
          </button>
        </nav>
        <div className="me desktop-only" ref={menuRef}>
          <button className="me-button" onClick={() => setMenu((m) => !m)} aria-label="Konto">
            <Avatar name={profile.display_name} size={34} />
          </button>
          {menu && (
            <div className="menu">
              <div className="menu-head"><b>{profile.display_name}</b><span className="muted">@{profile.username}</span></div>
              <button onClick={() => { setTab("profile"); setMenu(false); }}><User />Profil</button>
              <button onClick={() => supabase.auth.signOut()}><LogOut />Logga ut</button>
            </div>
          )}
        </div>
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
        <svg viewBox="0 0 24 24" width="62%" height="62%"><circle cx="6" cy="16" r="4" fill="none" stroke="#111" strokeWidth="2.2" /><circle cx="18" cy="16" r="4" fill="none" stroke="#111" strokeWidth="2.2" /><path d="M6 16l4-8h5l3 8M10 8l4 8M13 5h3" fill="none" stroke="#111" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" /></svg>
      </span>
      <span className="logo-text">Pedly</span>
    </div>
  );
}
