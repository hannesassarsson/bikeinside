import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { supabase, type Message, type PedlyEvent, type Profile } from "../lib/supabase";
import { ROUTES, relative, routeById } from "../lib/data";
import { Avatar } from "./FriendsView";
import { Check, Clock, Plus, Route, X } from "./Icons";

type Signup = { event_id: string; user_id: string };
type Person = { id: string; display_name: string; username: string };

const timeOf = (iso: string) => new Date(iso).toLocaleTimeString("sv-SE", { hour: "2-digit", minute: "2-digit" });
function dayLabel(iso: string) {
  const d = new Date(iso), t = new Date();
  const days = Math.round((new Date(d.toDateString()).getTime() - new Date(t.toDateString()).getTime()) / 86400000);
  if (days === 0) return "Idag";
  if (days === 1) return "Imorgon";
  return d.toLocaleDateString("sv-SE", { weekday: "long", day: "numeric", month: "long" });
}

export default function EventsView({ me }: { me: Profile }) {
  const [events, setEvents] = useState<PedlyEvent[]>([]);
  const [signups, setSignups] = useState<Signup[]>([]);
  const [people, setPeople] = useState<Record<string, Person>>({});
  const [filter, setFilter] = useState<"all" | "mine">("all");
  const [open, setOpen] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const [loading, setLoading] = useState(true);

  const load = useCallback(async () => {
    const since = new Date(Date.now() - 3 * 3600_000).toISOString();
    const { data: ev } = await supabase.from("pedly_events").select("*").gte("starts_at", since).order("starts_at").limit(100);
    const list = (ev ?? []) as PedlyEvent[];
    setEvents(list);
    if (list.length) {
      const { data: su } = await supabase.from("pedly_event_signups").select("event_id,user_id").in("event_id", list.map((e) => e.id));
      setSignups((su ?? []) as Signup[]);
      const ids = [...new Set([...(su ?? []).map((s) => s.user_id), ...list.map((e) => e.created_by)])];
      const { data: pr } = await supabase.from("pedly_profiles").select("id,display_name,username").in("id", ids);
      setPeople(Object.fromEntries((pr ?? []).map((p) => [p.id, p as Person])));
    } else setSignups([]);
    setLoading(false);
  }, []);

  useEffect(() => { load(); }, [load]);
  useEffect(() => {
    const ch = supabase.channel("signups").on("postgres_changes", { event: "*", schema: "public", table: "pedly_event_signups" }, () => load()).subscribe();
    return () => { supabase.removeChannel(ch); };
  }, [load]);

  const joined = (e: PedlyEvent) => signups.some((s) => s.event_id === e.id && s.user_id === me.id);
  const mine = (e: PedlyEvent) => e.created_by === me.id || joined(e);
  const shown = useMemo(() => events.filter((e) => filter === "all" || mine(e)), [events, filter, signups]);
  const next = events.find((e) => joined(e) && new Date(e.starts_at).getTime() > Date.now() - 2 * 3600_000);
  const groups = useMemo(() => {
    const g: { label: string; items: PedlyEvent[] }[] = [];
    for (const e of shown) {
      const label = dayLabel(e.starts_at);
      const last = g[g.length - 1];
      if (last && last.label === label) last.items.push(e); else g.push({ label, items: [e] });
    }
    return g;
  }, [shown]);

  async function toggle(e: PedlyEvent) {
    if (joined(e)) await supabase.from("pedly_event_signups").delete().eq("event_id", e.id).eq("user_id", me.id);
    else await supabase.from("pedly_event_signups").insert({ event_id: e.id, user_id: me.id });
    load();
  }
  const participants = (e: PedlyEvent) => signups.filter((s) => s.event_id === e.id).map((s) => s.user_id);
  const current = events.find((e) => e.id === open);

  return (
    <section>
      <div className="page-head">
        <h1>Lopp</h1>
        <button className="btn primary" onClick={() => setCreating(true)}><Plus />Skapa lopp</button>
      </div>

      {next && (
        <button className="next" onClick={() => setOpen(next.id)}>
          <div className="next-when"><span className="eyebrow">Ditt nästa lopp</span><b>{relative(next.starts_at)}</b></div>
          <div className="next-what">
            <b>{next.title}</b>
            <span className="muted">{dayLabel(next.starts_at)} {timeOf(next.starts_at)} · {routeById(next.route_id)?.name}</span>
          </div>
          <span className="next-go">Öppna</span>
        </button>
      )}

      <div className="tabs-inline">
        <button className={filter === "all" ? "on" : ""} onClick={() => setFilter("all")}>Alla</button>
        <button className={filter === "mine" ? "on" : ""} onClick={() => setFilter("mine")}>Mina</button>
      </div>

      {loading ? <p className="muted">Hämtar…</p> : groups.length === 0 ? (
        <div className="empty">
          <Route size={28} />
          <p><b>{filter === "mine" ? "Du är inte anmäld till något lopp." : "Inga lopp planerade."}</b></p>
          <p className="muted">Skapa ett och bjud in dina vänner.</p>
        </div>
      ) : groups.map((g) => (
        <div key={g.label} className="group">
          <h3 className="group-label">{g.label}</h3>
          <div className="list">
            {g.items.map((e) => {
              const r = routeById(e.route_id);
              const ps = participants(e);
              const live = new Date(e.starts_at).getTime() < Date.now();
              return (
                <div key={e.id} className="row-item" onClick={() => setOpen(e.id)}>
                  <div className="time"><b>{timeOf(e.starts_at)}</b>{live && <span className="live-dot">Live</span>}</div>
                  <div className="grow">
                    <div className="title-line">
                      <span className="swatch" style={{ background: r?.colors[1] }} />
                      <b>{e.title}</b>
                      {e.kind === "ride" && <span className="tag">Grupptur</span>}
                      {e.visibility === "friends" && <span className="tag">Vänner</span>}
                    </div>
                    <span className="meta">{r?.name}{e.reverse ? " · baklänges" : ""}{e.distance_m ? ` · ${(e.distance_m / 1000).toFixed(0)} km` : ""}</span>
                  </div>
                  <Stack ids={ps} people={people} />
                  <button className={joined(e) ? "btn subtle on" : "btn subtle"} onClick={(ev) => { ev.stopPropagation(); toggle(e); }}>
                    {joined(e) ? <><Check />Anmäld</> : "Anmäl"}
                  </button>
                </div>
              );
            })}
          </div>
        </div>
      ))}

      {current && <EventDetail event={current} me={me} people={people} participants={participants(current)} joined={joined(current)}
        onToggle={() => toggle(current)} onClose={() => setOpen(null)} onDeleted={() => { setOpen(null); load(); }} />}
      {creating && <CreateEvent me={me} onClose={() => setCreating(false)} onCreated={() => { setCreating(false); load(); }} />}
    </section>
  );
}

function Stack({ ids, people }: { ids: string[]; people: Record<string, Person> }) {
  if (!ids.length) return <span className="meta stack-empty">Ingen anmäld</span>;
  return (
    <div className="stack" title={ids.map((i) => people[i]?.display_name).join(", ")}>
      {ids.slice(0, 4).map((i) => <Avatar key={i} name={people[i]?.display_name} size={26} />)}
      {ids.length > 4 && <span className="stack-more">+{ids.length - 4}</span>}
    </div>
  );
}

function EventDetail({ event, me, people, participants, joined, onToggle, onClose, onDeleted }: {
  event: PedlyEvent; me: Profile; people: Record<string, Person>; participants: string[]; joined: boolean;
  onToggle: () => void; onClose: () => void; onDeleted: () => void;
}) {
  const r = routeById(event.route_id);
  const isOwner = event.created_by === me.id;
  return (
    <div className="modal-backdrop" onClick={onClose}>
      <div className="modal wide" onClick={(e) => e.stopPropagation()}>
        <button className="close" onClick={onClose} aria-label="Stäng"><X /></button>
        <div className="detail">
          <div className="detail-info">
            <span className="eyebrow">{event.kind === "race" ? "Lopp" : "Grupptur"} · {relative(event.starts_at)}</span>
            <h2>{event.title}</h2>
            <dl className="facts">
              <div><dt><Clock size={16} /></dt><dd>{dayLabel(event.starts_at)} kl {timeOf(event.starts_at)}</dd></div>
              <div><dt><Route size={16} /></dt><dd>{r?.name}{event.reverse ? " baklänges" : ""} · {r?.km} km/varv · {r?.climb} hm{event.distance_m ? ` · totalt ${(event.distance_m / 1000).toFixed(0)} km` : ""}</dd></div>
            </dl>
            {event.description && <p className="desc">{event.description}</p>}
            <div className="actions">
              <button className={joined ? "btn" : "btn primary"} onClick={onToggle}>{joined ? "Avanmäl" : "Anmäl mig"}</button>
              {isOwner && <button className="btn danger" onClick={async () => {
                if (confirm("Ta bort loppet för alla?")) { await supabase.from("pedly_events").delete().eq("id", event.id); onDeleted(); }
              }}>Ta bort</button>}
            </div>
            <h3 className="section-label">Anmälda · {participants.length}</h3>
            <div className="people">
              {participants.length ? participants.map((p) => (
                <div key={p} className="person-row">
                  <Avatar name={people[p]?.display_name} size={28} />
                  <span>{people[p]?.display_name ?? "Cyklist"}{p === me.id ? " (du)" : ""}</span>
                  <span className="meta">@{people[p]?.username}</span>
                </div>
              )) : <p className="muted">Ingen än.</p>}
            </div>
            <p className="hint">Kör i Pedly på Macen: logga in under Profil så dyker loppet upp på startsidan. Alla startar samtidigt.</p>
          </div>
          <div className="detail-chat">
            {joined || isOwner ? <Chat event={event} me={me} people={people} /> : (
              <div className="chat-locked"><p><b>Loppchatt</b></p><p className="muted">Anmäl dig för att läsa och skriva.</p></div>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}

function Chat({ event, me, people }: { event: PedlyEvent; me: Profile; people: Record<string, Person> }) {
  const [messages, setMessages] = useState<Message[]>([]);
  const [text, setText] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [extra, setExtra] = useState<Record<string, string>>({});
  const log = useRef<HTMLDivElement>(null);

  useEffect(() => {
    supabase.from("pedly_event_messages").select("*").eq("event_id", event.id).order("created_at").limit(200)
      .then(({ data }) => setMessages((data ?? []) as Message[]));
    const ch = supabase.channel(`chat-${event.id}`)
      .on("postgres_changes", { event: "INSERT", schema: "public", table: "pedly_event_messages", filter: `event_id=eq.${event.id}` },
        (p) => setMessages((m) => m.some((x) => x.id === (p.new as Message).id) ? m : [...m, p.new as Message]))
      .subscribe();
    return () => { supabase.removeChannel(ch); };
  }, [event.id]);

  useEffect(() => {
    log.current?.scrollTo({ top: log.current.scrollHeight, behavior: "smooth" });
    const unknown = [...new Set(messages.map((m) => m.user_id))].filter((id) => !people[id] && !extra[id]);
    if (unknown.length) supabase.from("pedly_profiles").select("id,display_name").in("id", unknown)
      .then(({ data }) => setExtra((n) => ({ ...n, ...Object.fromEntries((data ?? []).map((p) => [p.id, p.display_name])) })));
  }, [messages]);

  async function send(e: React.FormEvent) {
    e.preventDefault();
    const body = text.trim();
    if (!body) return;
    setText("");
    const { data, error } = await supabase.from("pedly_event_messages").insert({ event_id: event.id, user_id: me.id, body }).select().single();
    if (error) { setErr(error.message); setText(body); }
    else { setErr(null); setMessages((m) => m.some((x) => x.id === data.id) ? m : [...m, data as Message]); }
  }

  const nameOf = (id: string) => id === me.id ? "Du" : people[id]?.display_name ?? extra[id] ?? "Cyklist";
  return (
    <div className="chat">
      <h3 className="section-label">Loppchatt</h3>
      <div className="chat-log" ref={log}>
        {messages.length === 0 && <p className="muted chat-empty">Inga meddelanden än.</p>}
        {messages.map((m, i) => {
          const prev = messages[i - 1];
          const grouped = prev && prev.user_id === m.user_id;
          return (
            <div key={m.id} className={m.user_id === me.id ? "msg me" : "msg"}>
              {!grouped && <span className="who">{nameOf(m.user_id)} <span className="when">{timeOf(m.created_at)}</span></span>}
              <span className="body">{m.body}</span>
            </div>
          );
        })}
      </div>
      {err && <p className="note err">{err}</p>}
      <form className="chat-input" onSubmit={send}>
        <input value={text} onChange={(e) => setText(e.target.value)} maxLength={300} placeholder="Skriv…" />
        <button className="btn primary" disabled={!text.trim()}>Skicka</button>
      </form>
    </div>
  );
}

function CreateEvent({ me, onClose, onCreated }: { me: Profile; onClose: () => void; onCreated: () => void }) {
  const t = new Date(Date.now() + 86400_000);
  t.setHours(18, 0, 0, 0);
  const [title, setTitle] = useState("");
  const [routeId, setRouteId] = useState(ROUTES[0].id);
  const [date, setDate] = useState(t.toLocaleDateString("sv-SE"));
  const [time, setTime] = useState("18:00");
  const [kind, setKind] = useState<"race" | "ride">("race");
  const [laps, setLaps] = useState(2);
  const [reverse, setReverse] = useState(false);
  const [friendsOnly, setFriendsOnly] = useState(false);
  const [description, setDescription] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const r = routeById(routeId)!;

  async function create(e: React.FormEvent) {
    e.preventDefault();
    const starts = new Date(`${date}T${time}`);
    if (isNaN(starts.getTime()) || starts.getTime() < Date.now() + 60_000) { setErr("Välj en tid framåt i tiden."); return; }
    const { data, error } = await supabase.from("pedly_events").insert({
      created_by: me.id, title: title.trim() || `${r.name} ${kind === "race" ? "lopp" : "grupptur"}`, route_id: routeId, reverse, kind,
      starts_at: starts.toISOString(), distance_m: Math.round(r.km * laps * 1000), visibility: friendsOnly ? "friends" : "public",
      description: description.trim() || null,
    }).select().single();
    if (error) { setErr(error.message); return; }
    await supabase.from("pedly_event_signups").insert({ event_id: data.id, user_id: me.id });
    onCreated();
  }

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <form className="modal" onClick={(e) => e.stopPropagation()} onSubmit={create}>
        <button type="button" className="close" onClick={onClose} aria-label="Stäng"><X /></button>
        <h2>Nytt lopp</h2>
        <div className="switch">
          <button type="button" className={kind === "race" ? "on" : ""} onClick={() => setKind("race")}>Lopp</button>
          <button type="button" className={kind === "ride" ? "on" : ""} onClick={() => setKind("ride")}>Grupptur</button>
        </div>
        <label>Namn<input value={title} onChange={(e) => setTitle(e.target.value)} maxLength={60} placeholder={`${r.name} ${kind === "race" ? "lopp" : "grupptur"}`} /></label>
        <label>Värld<select value={routeId} onChange={(e) => setRouteId(e.target.value)}>
          {ROUTES.map((x) => <option key={x.id} value={x.id}>{x.name} — {x.km} km, {x.climb} hm</option>)}
        </select></label>
        <div className="fields">
          <label>Datum<input type="date" value={date} onChange={(e) => setDate(e.target.value)} /></label>
          <label>Tid<input type="time" value={time} onChange={(e) => setTime(e.target.value)} /></label>
          <label>Varv<input type="number" min={1} max={10} value={laps} onChange={(e) => setLaps(Math.max(1, Math.min(10, +e.target.value || 1)))} /></label>
        </div>
        <p className="hint">{(r.km * laps).toFixed(1)} km totalt</p>
        <div className="toggles">
          <label className="toggle"><input type="checkbox" checked={reverse} onChange={(e) => setReverse(e.target.checked)} /><span>Baklänges</span></label>
          <label className="toggle"><input type="checkbox" checked={friendsOnly} onChange={(e) => setFriendsOnly(e.target.checked)} /><span>Bara vänner</span></label>
        </div>
        <label>Beskrivning <span className="optional">valfritt</span><textarea value={description} onChange={(e) => setDescription(e.target.value)} maxLength={500} rows={2} /></label>
        {err && <p className="note err">{err}</p>}
        <button className="btn primary block">Skapa</button>
      </form>
    </div>
  );
}
