import { useCallback, useEffect, useState } from "react";
import { supabase, type Friendship, type Profile } from "../lib/supabase";

export default function FriendsView({ me }: { me: Profile }) {
  const [rows, setRows] = useState<Friendship[]>([]);
  const [people, setPeople] = useState<Record<string, Profile>>({});
  const [code, setCode] = useState("");
  const [msg, setMsg] = useState<{ text: string; ok?: boolean } | null>(null);
  const [copied, setCopied] = useState(false);

  const load = useCallback(async () => {
    const { data } = await supabase.from("pedly_friendships").select("*");
    const list = (data ?? []) as Friendship[];
    setRows(list);
    const ids = [...new Set(list.flatMap((f) => [f.requester, f.addressee]))].filter((x) => x !== me.id);
    if (ids.length) {
      const { data: pr } = await supabase.from("pedly_profiles").select("*").in("id", ids);
      setPeople(Object.fromEntries((pr ?? []).map((p) => [p.id, p as Profile])));
    }
  }, [me.id]);
  useEffect(() => { load(); }, [load]);

  async function add(e: React.FormEvent) {
    e.preventDefault();
    const c = code.trim().toUpperCase();
    if (!c) return;
    if (c === me.friend_code) { setMsg({ text: "Det är din egen kod 🙂" }); return; }
    const { data: p } = await supabase.from("pedly_profiles").select("*").eq("friend_code", c).maybeSingle();
    if (!p) { setMsg({ text: "Hittade ingen med den koden." }); return; }
    const { error } = await supabase.from("pedly_friendships").insert({ requester: me.id, addressee: p.id });
    if (error) setMsg({ text: error.code === "23505" ? "Ni är redan vänner eller har en förfrågan." : error.message });
    else { setMsg({ text: `Förfrågan skickad till ${p.display_name}!`, ok: true }); setCode(""); load(); }
  }

  const other = (f: Friendship) => people[f.requester === me.id ? f.addressee : f.requester];
  const friends = rows.filter((f) => f.status === "accepted");
  const incoming = rows.filter((f) => f.status === "pending" && f.addressee === me.id);
  const outgoing = rows.filter((f) => f.status === "pending" && f.requester === me.id);

  return (
    <section>
      <div className="page-head"><div><h2>Vänner</h2><p className="muted">Vänner ser dina vänlopp och kan anmäla sig till dem.</p></div></div>
      <div className="grid two">
        <div className="card">
          <h4>Din vänkod</h4>
          <div className="code-row">
            <span className="code">{me.friend_code}</span>
            <button className="ghost" onClick={() => { navigator.clipboard?.writeText(me.friend_code); setCopied(true); setTimeout(() => setCopied(false), 1500); }}>{copied ? "Kopierad ✓" : "Kopiera"}</button>
          </div>
          <p className="muted small">Ge koden till en kompis, eller skriv in deras kod nedan.</p>
          <form className="row gap" onSubmit={add}>
            <input className="grow" value={code} onChange={(e) => setCode(e.target.value)} placeholder="Kompisens kod, t.ex. 4F9A2C" maxLength={6} />
            <button className="primary">Lägg till</button>
          </form>
          {msg && <p className={msg.ok ? "note ok" : "note err"}>{msg.text}</p>}
        </div>
        {incoming.length > 0 && (
          <div className="card">
            <h4>Förfrågningar</h4>
            {incoming.map((f) => (
              <div key={f.requester} className="person">
                <Avatar name={other(f)?.display_name} />
                <b className="grow">{other(f)?.display_name ?? "Cyklist"}</b>
                <button className="primary small" onClick={async () => { await supabase.from("pedly_friendships").update({ status: "accepted" }).eq("requester", f.requester).eq("addressee", me.id); load(); }}>Godkänn</button>
                <button className="ghost small" onClick={async () => { await supabase.from("pedly_friendships").delete().eq("requester", f.requester).eq("addressee", me.id); load(); }}>Neka</button>
              </div>
            ))}
          </div>
        )}
      </div>
      <h4>Dina vänner ({friends.length})</h4>
      {friends.length === 0 ? <p className="muted">Inga vänner än. Dela din kod!</p> : (
        <div className="grid">
          {friends.map((f) => {
            const p = other(f);
            return (
              <div key={f.requester + f.addressee} className="card person">
                <Avatar name={p?.display_name} />
                <div className="grow"><b>{p?.display_name ?? "Cyklist"}</b>{p?.ftp && <p className="muted small">FTP {p.ftp} W</p>}</div>
                <button className="icon" aria-label="Ta bort vän" title="Ta bort vän" onClick={async () => {
                  if (confirm(`Ta bort ${p?.display_name} som vän?`)) { await supabase.from("pedly_friendships").delete().eq("requester", f.requester).eq("addressee", f.addressee); load(); }
                }}>×</button>
              </div>
            );
          })}
        </div>
      )}
      {outgoing.length > 0 && <p className="muted small">Väntar på svar från: {outgoing.map((f) => other(f)?.display_name ?? "…").join(", ")}</p>}
    </section>
  );
}

export function Avatar({ name }: { name?: string }) {
  const n = name ?? "?";
  const hue = [...n].reduce((a, c) => a + c.charCodeAt(0), 0) % 360;
  return <span className="avatar" style={{ background: `hsl(${hue} 55% 45%)` }}>{n.slice(0, 1).toUpperCase()}</span>;
}
