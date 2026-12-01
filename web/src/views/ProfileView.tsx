import { useState } from "react";
import { supabase, type Profile } from "../lib/supabase";
import { Avatar } from "./FriendsView";
import { USERNAME_RE } from "./AuthView";

export default function ProfileView({ me, onChange }: { me: Profile; onChange: (p: Profile) => void }) {
  const [name, setName] = useState(me.display_name);
  const [username, setUsername] = useState(me.username);
  const [ftp, setFtp] = useState(me.ftp?.toString() ?? "");
  const [msg, setMsg] = useState<{ text: string; ok?: boolean } | null>(null);

  async function save(e: React.FormEvent) {
    e.preventDefault();
    const u = username.trim().toLowerCase();
    if (!USERNAME_RE.test(u)) { setMsg({ text: "Användarnamn: 3–20 tecken, a–z, 0–9 eller _." }); return; }
    const { data, error } = await supabase.from("pedly_profiles")
      .update({ display_name: name.trim(), username: u, ftp: ftp ? Math.round(+ftp) : null }).eq("id", me.id).select().single();
    if (error) setMsg({ text: error.code === "23505" ? `@${u} är redan taget.` : "Namn 2–32 tecken och FTP 50–600 W." });
    else { onChange(data as Profile); setMsg({ text: "Sparat.", ok: true }); }
  }

  return (
    <section className="narrow">
      <div className="page-head"><h1>Profil</h1></div>
      <div className="profile-head">
        <Avatar name={me.display_name} size={56} />
        <div><b>{me.display_name}</b><span className="meta">@{me.username}</span></div>
      </div>
      <form className="panel" onSubmit={save}>
        <label>Användarnamn
          <div className="at-input"><span>@</span><input value={username} onChange={(e) => setUsername(e.target.value.toLowerCase().replace(/[^a-z0-9_]/g, ""))} maxLength={20} /></div>
        </label>
        <label>Namn<input value={name} onChange={(e) => setName(e.target.value)} maxLength={32} /></label>
        <label>FTP <span className="optional">watt, valfritt</span><input type="number" min={50} max={600} value={ftp} onChange={(e) => setFtp(e.target.value)} /></label>
        {msg && <p className={msg.ok ? "note ok" : "note err"}>{msg.text}</p>}
        <button className="btn primary">Spara</button>
      </form>
      <div className="panel">
        <h3 className="section-label">Pedly på Macen</h3>
        <p className="muted">Logga in med samma e-post och lösenord under <b>Profil &amp; inställningar</b> i appen. Dina lopp och dagens plan syns då på startsidan, och loppchatten följer med när du cyklar.</p>
      </div>
      <button className="btn danger" onClick={() => supabase.auth.signOut()}>Logga ut</button>
    </section>
  );
}
