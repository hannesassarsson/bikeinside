import { useState } from "react";
import { supabase, type Profile } from "../lib/supabase";
import { Avatar } from "./FriendsView";

export default function ProfileView({ me, onChange }: { me: Profile; onChange: (p: Profile) => void }) {
  const [name, setName] = useState(me.display_name);
  const [ftp, setFtp] = useState(me.ftp?.toString() ?? "");
  const [msg, setMsg] = useState<{ text: string; ok?: boolean } | null>(null);

  async function save(e: React.FormEvent) {
    e.preventDefault();
    const f = ftp ? Math.round(+ftp) : null;
    const { data, error } = await supabase.from("pedly_profiles").update({ display_name: name.trim(), ftp: f }).eq("id", me.id).select().single();
    if (error) setMsg({ text: error.message.includes("check") ? "Namn 2–32 tecken och FTP 50–600 W." : error.message });
    else { onChange(data as Profile); setMsg({ text: "Sparat!", ok: true }); }
  }

  return (
    <section>
      <div className="page-head"><div><h2>Profil</h2></div></div>
      <div className="grid two">
        <form className="card" onSubmit={save}>
          <div className="person"><Avatar name={me.display_name} /><div><b>{me.display_name}</b><p className="muted small">Vänkod {me.friend_code}</p></div></div>
          <label>Namn<input value={name} onChange={(e) => setName(e.target.value)} maxLength={32} /></label>
          <label>FTP (W)<input type="number" min={50} max={600} value={ftp} onChange={(e) => setFtp(e.target.value)} placeholder="valfritt" /></label>
          {msg && <p className={msg.ok ? "note ok" : "note err"}>{msg.text}</p>}
          <button className="primary">Spara</button>
        </form>
        <div className="card">
          <h4>Koppla Pedly på Macen</h4>
          <ol className="steps">
            <li>Öppna Pedly → <b>Profil &amp; inställningar</b>.</li>
            <li>Logga in med samma e-post och lösenord.</li>
            <li>Dina lopp och dagens plan syns på startsidan, och loppchatten följer med när du cyklar.</li>
          </ol>
          <button className="ghost danger" onClick={() => supabase.auth.signOut()}>Logga ut</button>
        </div>
      </div>
    </section>
  );
}
