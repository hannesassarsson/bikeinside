import { useCallback, useEffect, useState } from "react";
import { supabase, type Friendship, type Profile } from "../lib/supabase";
import { Search, X } from "./Icons";

type Person = Pick<Profile, "id" | "display_name" | "username" | "ftp">;

export default function FriendsView({ me }: { me: Profile }) {
  const [rows, setRows] = useState<Friendship[]>([]);
  const [people, setPeople] = useState<Record<string, Person>>({});
  const [q, setQ] = useState("");
  const [results, setResults] = useState<Person[]>([]);
  const [msg, setMsg] = useState<string | null>(null);

  const load = useCallback(async () => {
    const { data } = await supabase.from("pedly_friendships").select("*");
    const list = (data ?? []) as Friendship[];
    setRows(list);
    const ids = [...new Set(list.flatMap((f) => [f.requester, f.addressee]))].filter((x) => x !== me.id);
    if (ids.length) {
      const { data: pr } = await supabase.from("pedly_profiles").select("id,display_name,username,ftp").in("id", ids);
      setPeople(Object.fromEntries((pr ?? []).map((p) => [p.id, p as Person])));
    }
  }, [me.id]);
  useEffect(() => { load(); }, [load]);

  useEffect(() => {
    const term = q.trim().toLowerCase().replace(/^@/, "");
    if (term.length < 2) { setResults([]); return; }
    const t = setTimeout(async () => {
      const { data } = await supabase.from("pedly_profiles").select("id,display_name,username,ftp")
        .or(`username.ilike.${term}%,display_name.ilike.%${term}%`).neq("id", me.id).limit(8);
      setResults((data ?? []) as Person[]);
    }, 250);
    return () => clearTimeout(t);
  }, [q, me.id]);

  const relation = (id: string) => rows.find((f) => (f.requester === me.id && f.addressee === id) || (f.addressee === me.id && f.requester === id));
  async function request(p: Person) {
    const { error } = await supabase.from("pedly_friendships").insert({ requester: me.id, addressee: p.id });
    setMsg(error ? "Kunde inte skicka förfrågan." : `Förfrågan skickad till @${p.username}.`);
    load();
  }

  const other = (f: Friendship) => people[f.requester === me.id ? f.addressee : f.requester];
  const friends = rows.filter((f) => f.status === "accepted");
  const incoming = rows.filter((f) => f.status === "pending" && f.addressee === me.id);
  const outgoing = rows.filter((f) => f.status === "pending" && f.requester === me.id);

  return (
    <section>
      <div className="page-head"><h1>Vänner</h1></div>
      <div className="search">
        <Search />
        <input value={q} onChange={(e) => { setQ(e.target.value); setMsg(null); }} placeholder="Sök på användarnamn eller namn" autoCapitalize="none" />
      </div>
      {msg && <p className="note ok">{msg}</p>}
      {results.length > 0 && (
        <div className="list results">
          {results.map((p) => {
            const rel = relation(p.id);
            return (
              <div key={p.id} className="row-item static">
                <Avatar name={p.display_name} />
                <div className="grow"><b>{p.display_name}</b><span className="meta">@{p.username}</span></div>
                {rel ? <span className="meta">{rel.status === "accepted" ? "Vän" : "Förfrågan skickad"}</span>
                  : <button className="btn subtle" onClick={() => request(p)}>Lägg till</button>}
              </div>
            );
          })}
        </div>
      )}
      {q.trim().length >= 2 && results.length === 0 && <p className="muted">Ingen hittades.</p>}

      {incoming.length > 0 && <>
        <h3 className="section-label">Förfrågningar</h3>
        <div className="list">
          {incoming.map((f) => (
            <div key={f.requester} className="row-item static">
              <Avatar name={other(f)?.display_name} />
              <div className="grow"><b>{other(f)?.display_name ?? "Cyklist"}</b><span className="meta">@{other(f)?.username}</span></div>
              <button className="btn primary small" onClick={async () => { await supabase.from("pedly_friendships").update({ status: "accepted" }).eq("requester", f.requester).eq("addressee", me.id); load(); }}>Godkänn</button>
              <button className="icon-btn" aria-label="Neka" onClick={async () => { await supabase.from("pedly_friendships").delete().eq("requester", f.requester).eq("addressee", me.id); load(); }}><X /></button>
            </div>
          ))}
        </div>
      </>}

      <h3 className="section-label">Dina vänner · {friends.length}</h3>
      {friends.length === 0 ? <p className="muted">Sök efter dina kompisar ovan. Du heter <b>@{me.username}</b>.</p> : (
        <div className="list">
          {friends.map((f) => {
            const p = other(f);
            return (
              <div key={f.requester + f.addressee} className="row-item static">
                <Avatar name={p?.display_name} />
                <div className="grow"><b>{p?.display_name ?? "Cyklist"}</b><span className="meta">@{p?.username}{p?.ftp ? ` · FTP ${p.ftp} W` : ""}</span></div>
                <button className="icon-btn" title="Ta bort vän" aria-label="Ta bort vän" onClick={async () => {
                  if (confirm(`Ta bort ${p?.display_name} som vän?`)) { await supabase.from("pedly_friendships").delete().eq("requester", f.requester).eq("addressee", f.addressee); load(); }
                }}><X /></button>
              </div>
            );
          })}
        </div>
      )}
      {outgoing.length > 0 && <p className="meta pending">Väntar på svar: {outgoing.map((f) => `@${other(f)?.username ?? "…"}`).join(", ")}</p>}
    </section>
  );
}

export function Avatar({ name, size = 36 }: { name?: string; size?: number }) {
  const n = name ?? "?";
  const hue = [...n].reduce((a, c) => a + c.charCodeAt(0), 0) % 360;
  return <span className="avatar" style={{ background: `hsl(${hue} 45% 42%)`, width: size, height: size, fontSize: size * 0.42 }}>{n.slice(0, 1).toUpperCase()}</span>;
}
