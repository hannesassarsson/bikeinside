import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { supabase, type Message, type PedlyEvent, type Profile } from "../lib/supabase";
import { ROUTES, fmtDateTime, relative, routeById } from "../lib/data";
import RouteArt from "./RouteArt";

type Signup = { event_id: string; user_id: string };

export default function EventsView({ me }: { me: Profile }) {
  const [events, setEvents] = useState<PedlyEvent[]>([]);
  const [signups, setSignups] = useState<Signup[]>([]);
  const [names, setNames] = useState<Record<string, string>>({});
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
      const { data: pr } = await supabase.from("pedly_profiles").select("id,display_name").in("id", ids);
      setNames(Object.fromEntries((pr ?? []).map((p) => [p.id, p.display_name])));
    }
    setLoading(false);
  }, []);

  useEffect(() => { load(); }, [load]);
  useEffect(() => {
    const ch = supabase.channel("signups").on("postgres_changes", { event: "*", schema: "public", table: "pedly_event_signups" }, () => load()).subscribe();
    return () => { supabase.removeChannel(ch); };
  }, [load]);

  const mine = (e: PedlyEvent) => e.created_by === me.id || signups.some((s) => s.event_id === e.id && s.user_id === me.id);
  const shown = useMemo(() => events.filter((e) => filter === "all" || mine(e)), [events, filter, signups]);
  const current = events.find((e) => e.id === open);

  async function toggleSignup(e: PedlyEvent) {
    if (signups.some((s) => s.event_id === e.id && s.user_id === me.id)) {
      await supabase.from("pedly_event_signups").delete().eq("event_id", e.id).eq("user_id", me.id);
    } else {
      await supabase.from("pedly_event_signups").insert({ event_id: e.id, user_id: me.id });
    }
    load();
  }

  return (
    <section>
      <div className="page-head">
        <div>
          <h2>Lopp och gruppturer</h2>
          <p className="muted">Anmäl dig, så startar loppet samtidigt för alla i Pedly på Macen.</p>
        </div>
        <button className="primary" onClick={() => setCreating(true)}>+ Skapa lopp</button>
      </div>
      <div className="segmented small">
        <button className={filter === "all" ? "on" : ""} onClick={() => setFilter("all")}>Kommande</button>
        <button className={filter === "mine" ? "on" : ""} onClick={() => setFilter("mine")}>Mina</button>
      </div>

      {loading ? <p className="muted">Hämtar lopp…</p> : shown.length === 0 ? (
        <div className="card empty">
          <p><b>Inga lopp ännu.</b></p>
          <p className="muted">Skapa det första och bjud in dina kompisar!</p>
        </div>
      ) : (
        <div className="grid">
          {shown.map((e) => {
            const r = routeById(e.route_id);
            const count = signups.filter((s) => s.event_id === e.id).length;
            const joined = signups.some((s) => s.event_id === e.id && s.user_id === me.id);
            const live = new Date(e.starts_at).getTime() < Date.now();
            return (
              <article key={e.id} className="card event" onClick={() => setOpen(e.id)}>
                <RouteArt route={r} height={110} />
                <div className="event-body">
                  <div className="row between">
                    <span className={e.kind === "race" ? "pill orange" : "pill blue"}>{e.kind === "race" ? "Lopp" : "Grupptur"}</span>
                    {live ? <span className="pill live">Pågår</span> : <span className="muted small">{relative(e.starts_at)}</span>}
                  </div>
                  <h3>{e.title}</h3>
                  <p className="muted small">{fmtDateTime(e.starts_at)} · {r?.name ?? e.route_id}{e.reverse ? " (baklänges)" : ""}{e.distance_m ? ` · ${(e.distance_m / 1000).toFixed(0)} km` : ""}</p>
                  <div className="row between">
                    <span className="small">👥 {count} anmälda{e.visibility === "friends" ? " · bara vänner" : ""}</span>
                    <button className={joined ? "ghost" : "primary small"} onClick={(ev) => { ev.stopPropagation(); toggleSignup(e); }}>
                      {joined ? "Anmäld ✓" : "Anmäl mig"}
                    </button>
                  </div>
                </div>
              </article>
            );
          })}
        </div>
      )}

      {current && (
        <EventDetail event={current} me={me} names={names}
          participants={signups.filter((s) => s.event_id === current.id).map((s) => s.user_id)}
          joined={signups.some((s) => s.event_id === current.id && s.user_id === me.id)}
          onToggle={() => toggleSignup(current)} onClose={() => setOpen(null)}
          onDeleted={() => { setOpen(null); load(); }} />
      )}
      {creating && <CreateEvent me={me} onClose={() => setCreating(false)} onCreated={() => { setCreating(false); load(); }} />}
    </section>
  );
}

function EventDetail({ event, me, names, participants, joined, onToggle, onClose, onDeleted }: {
  event: PedlyEvent; me: Profile; names: Record<string, string>; participants: string[]; joined: boolean;
  onToggle: () => void; onClose: () => void; onDeleted: () => void;
}) {
  const r = routeById(event.route_id);
  const isOwner = event.created_by === me.id;
  return (
    <div className="sheet-backdrop" onClick={onClose}>
      <div className="sheet" onClick={(e) => e.stopPropagation()}>
        <RouteArt route={r} height={150} />
        <button className="close" onClick={onClose} aria-label="Stäng">×</button>
        <div className="sheet-body">
          <span className={event.kind === "race" ? "pill orange" : "pill blue"}>{event.kind === "race" ? "Lopp" : "Grupptur"}</span>
          <h2>{event.title}</h2>
          <p className="muted">{fmtDateTime(event.starts_at)} ({relative(event.starts_at)}) · {r?.name}{event.reverse ? " baklänges" : ""} · {r ? `${r.km} km/varv, ${r.climb} hm` : ""}
            {event.distance_m ? ` · loppet är ${(event.distance_m / 1000).toFixed(0)} km` : ""}</p>
          {event.description && <p>{event.description}</p>}
          <p className="small muted">Arrangör: {names[event.created_by] ?? "–"}</p>
          <div className="row gap">
            <button className={joined ? "ghost" : "primary"} onClick={onToggle}>{joined ? "Avanmäl mig" : "Anmäl mig"}</button>
            {isOwner && <button className="ghost danger" onClick={async () => {
              if (confirm("Ta bort loppet för alla?")) { await supabase.from("pedly_events").delete().eq("id", event.id); onDeleted(); }
            }}>Ta bort</button>}
          </div>
          <h4>Anmälda ({participants.length})</h4>
          <div className="chips">{participants.length ? participants.map((p) => <span key={p} className="chip">{names[p] ?? "Cyklist"}{p === me.id ? " (du)" : ""}</span>) : <span className="muted small">Ingen än – bli först!</span>}</div>
          <p className="small muted">I Pedly: logga in med samma konto under Profil, så dyker loppet upp på startsidan och startar för alla samtidigt.</p>
          {(joined || isOwner) ? <Chat event={event} me={me} names={names} /> : <p className="muted small">Anmäl dig för att se och skriva i loppchatten.</p>}
        </div>
      </div>
    </div>
  );
}

function Chat({ event, me, names }: { event: PedlyEvent; me: Profile; names: Record<string, string> }) {
  const [messages, setMessages] = useState<Message[]>([]);
  const [text, setText] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const [extraNames, setExtraNames] = useState<Record<string, string>>({});
  const end = useRef<HTMLDivElement>(null);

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
    end.current?.scrollIntoView({ behavior: "smooth", block: "nearest" });
    const unknown = [...new Set(messages.map((m) => m.user_id))].filter((id) => !names[id] && !extraNames[id]);
    if (unknown.length) supabase.from("pedly_profiles").select("id,display_name").in("id", unknown)
      .then(({ data }) => setExtraNames((n) => ({ ...n, ...Object.fromEntries((data ?? []).map((p) => [p.id, p.display_name])) })));
  }, [messages]);

  async function send(e: React.FormEvent) {
    e.preventDefault();
    const body = text.trim();
    if (!body) return;
    setText("");
    const { data, error } = await supabase.from("pedly_event_messages").insert({ event_id: event.id, user_id: me.id, body }).select().single();
    if (error) { setErr(error.message); setText(body); } else { setErr(null); setMessages((m) => m.some((x) => x.id === data.id) ? m : [...m, data as Message]); }
  }

  return (
    <div className="chat">
      <h4>Loppchatt</h4>
      <div className="chat-log">
        {messages.length === 0 && <p className="muted small">Säg hej! Chatten syns även i Pedly under loppet.</p>}
        {messages.map((m) => (
          <div key={m.id} className={m.user_id === me.id ? "bubble me" : "bubble"}>
            <span className="who">{m.user_id === me.id ? "Du" : names[m.user_id] ?? extraNames[m.user_id] ?? "Cyklist"}</span>
            <span>{m.body}</span>
            <span className="when">{new Date(m.created_at).toLocaleTimeString("sv-SE", { hour: "2-digit", minute: "2-digit" })}</span>
          </div>
        ))}
        <div ref={end} />
      </div>
      {err && <p className="note err">{err}</p>}
      <form className="chat-input" onSubmit={send}>
        <input value={text} onChange={(e) => setText(e.target.value)} maxLength={300} placeholder="Skriv ett meddelande…" />
        <button className="primary small">Skicka</button>
      </form>
    </div>
  );
}

function CreateEvent({ me, onClose, onCreated }: { me: Profile; onClose: () => void; onCreated: () => void }) {
  const tomorrow = new Date(Date.now() + 86400_000);
  tomorrow.setHours(18, 0, 0, 0);
  const local = (d: Date) => new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 16);
  const [title, setTitle] = useState("");
  const [routeId, setRouteId] = useState(ROUTES[0].id);
  const [reverse, setReverse] = useState(false);
  const [kind, setKind] = useState<"race" | "ride">("race");
  const [when, setWhen] = useState(local(tomorrow));
  const [laps, setLaps] = useState(2);
  const [visibility, setVisibility] = useState<"public" | "friends">("public");
  const [description, setDescription] = useState("");
  const [err, setErr] = useState<string | null>(null);
  const r = routeById(routeId)!;

  async function create(e: React.FormEvent) {
    e.preventDefault();
    const starts = new Date(when);
    if (starts.getTime() < Date.now() + 60_000) { setErr("Välj en tid framåt i tiden."); return; }
    const { data, error } = await supabase.from("pedly_events").insert({
      created_by: me.id, title: title.trim() || `${r.name} ${kind === "race" ? "lopp" : "grupptur"}`, route_id: routeId, reverse,
      kind, starts_at: starts.toISOString(), distance_m: Math.round(r.km * laps * 1000), visibility, description: description.trim() || null,
    }).select().single();
    if (error) { setErr(error.message); return; }
    await supabase.from("pedly_event_signups").insert({ event_id: data.id, user_id: me.id });
    onCreated();
  }

  return (
    <div className="sheet-backdrop" onClick={onClose}>
      <form className="sheet form" onClick={(e) => e.stopPropagation()} onSubmit={create}>
        <button type="button" className="close" onClick={onClose} aria-label="Stäng">×</button>
        <div className="sheet-body">
          <h2>Skapa lopp</h2>
          <div className="segmented small">
            <button type="button" className={kind === "race" ? "on" : ""} onClick={() => setKind("race")}>🏁 Lopp</button>
            <button type="button" className={kind === "ride" ? "on" : ""} onClick={() => setKind("ride")}>🚴 Grupptur</button>
          </div>
          <label>Namn<input value={title} onChange={(e) => setTitle(e.target.value)} maxLength={60} placeholder={`${r.name} ${kind === "race" ? "lopp" : "grupptur"}`} /></label>
          <label>Värld</label>
          <div className="route-pick">
            {ROUTES.map((x) => (
              <button type="button" key={x.id} className={x.id === routeId ? "route on" : "route"} onClick={() => setRouteId(x.id)}>
                <RouteArt route={x} height={54} />
                <span>{x.name}</span><span className="muted small">{x.km} km · {x.climb} hm</span>
              </button>
            ))}
          </div>
          <div className="row gap wrap">
            <label className="grow">Start<input type="datetime-local" value={when} onChange={(e) => setWhen(e.target.value)} /></label>
            <label>Varv<input type="number" min={1} max={10} value={laps} onChange={(e) => setLaps(Math.max(1, Math.min(10, +e.target.value)))} /></label>
          </div>
          <p className="small muted">{(r.km * laps).toFixed(1)} km totalt</p>
          <label className="check"><input type="checkbox" checked={reverse} onChange={(e) => setReverse(e.target.checked)} /> Kör baklänges</label>
          <label className="check"><input type="checkbox" checked={visibility === "friends"} onChange={(e) => setVisibility(e.target.checked ? "friends" : "public")} /> Bara för mina vänner</label>
          <label>Beskrivning<textarea value={description} onChange={(e) => setDescription(e.target.value)} maxLength={500} rows={3} placeholder="Tempo, regler, kaffe efteråt…" /></label>
          {err && <p className="note err">{err}</p>}
          <button className="primary">Skapa och anmäl mig</button>
        </div>
      </form>
    </div>
  );
}
