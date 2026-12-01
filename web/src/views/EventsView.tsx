import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { supabase, type Message, type PedlyEvent, type Profile } from "../lib/supabase";
import { ROUTES, relative, routeById } from "../lib/data";
import { BLOCK_LABELS, LIBRARY, durationOf, expand, fmtMinutes, libraryById, newBlock, type Block } from "../lib/workouts";
import type { EventWorkout } from "../lib/supabase";
import { Avatar } from "./FriendsView";
import WorkoutChart from "./WorkoutChart";
import { Check, Clock, Plus, Route, Users, X } from "./Icons";

type Invite = { event_id: string; user_id: string; invited_by: string };

/** The workout an event carries (library id or custom steps), if any. */
export const eventWorkout = (e: PedlyEvent): EventWorkout | null => e.workout ?? libraryById(e.workout_id)?.workout ?? null;

/** Your accepted friends. */
function useFriends(me: Profile) {
  const [friends, setFriends] = useState<Person[]>([]);
  useEffect(() => {
    supabase.from("pedly_friendships").select("requester,addressee").eq("status", "accepted").then(async ({ data }) => {
      const ids = (data ?? []).map((f) => (f.requester === me.id ? f.addressee : f.requester));
      if (!ids.length) return;
      const { data: pr } = await supabase.from("pedly_profiles").select("id,display_name,username").in("id", ids);
      setFriends((pr ?? []) as Person[]);
    });
  }, [me.id]);
  return friends;
}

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
  const [invites, setInvites] = useState<Invite[]>([]);

  const load = useCallback(async () => {
    const { data: inv } = await supabase.from("pedly_event_invites").select("event_id,user_id,invited_by").eq("user_id", me.id);
    setInvites((inv ?? []) as Invite[]);
    const since = new Date(Date.now() - 3 * 3600_000).toISOString();
    const { data: ev } = await supabase.from("pedly_events").select("*").gte("starts_at", since).order("starts_at").limit(100);
    const list = (ev ?? []) as PedlyEvent[];
    setEvents(list);
    if (list.length) {
      const { data: su } = await supabase.from("pedly_event_signups").select("event_id,user_id").in("event_id", list.map((e) => e.id));
      setSignups((su ?? []) as Signup[]);
      const ids = [...new Set([...(su ?? []).map((s) => s.user_id), ...list.map((e) => e.created_by), ...(inv ?? []).map((i) => i.invited_by)])];
      const { data: pr } = await supabase.from("pedly_profiles").select("id,display_name,username").in("id", ids);
      setPeople(Object.fromEntries((pr ?? []).map((p) => [p.id, p as Person])));
    } else setSignups([]);
    setLoading(false);
  }, []);

  useEffect(() => { load(); }, [load]);
  useEffect(() => {
    const ch = supabase.channel("signups")
      .on("postgres_changes", { event: "*", schema: "public", table: "pedly_event_signups" }, () => load())
      .on("postgres_changes", { event: "*", schema: "public", table: "pedly_event_invites" }, () => load())
      .subscribe();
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
        <button className="btn primary" onClick={() => setCreating(true)}><Plus />Nytt event</button>
      </div>

      {invites.filter((i) => events.some((e) => e.id === i.event_id && !joined(e))).map((i) => {
        const e = events.find((x) => x.id === i.event_id)!;
        return (
          <div key={i.event_id} className="invite">
            <Avatar name={people[i.invited_by]?.display_name} size={34} />
            <div className="grow">
              <span><b>{people[i.invited_by]?.display_name ?? "En vän"}</b> bjöd in dig till <b>{e.title}</b></span>
              <span className="meta">{dayLabel(e.starts_at)} {timeOf(e.starts_at)} · {routeById(e.route_id)?.name}{eventWorkout(e) ? ` · ${eventWorkout(e)!.name}` : ""}</span>
            </div>
            <button className="btn primary small" onClick={async () => { await toggle(e); }}>Gå med</button>
            <button className="icon-btn" aria-label="Avböj" onClick={async () => { await supabase.from("pedly_event_invites").delete().eq("event_id", i.event_id).eq("user_id", me.id); load(); }}><X /></button>
          </div>
        );
      })}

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
                      {e.kind === "ride" && <span className="tag">{eventWorkout(e) ? "Gruppass" : "Grupptur"}</span>}
                      {e.visibility === "friends" && <span className="tag">Vänner</span>}
                    </div>
                    <span className="meta">{r?.name}{e.reverse ? " · baklänges" : ""}{eventWorkout(e) ? ` · ${eventWorkout(e)!.name}` : e.kind === "race" && e.distance_m ? ` · ${(e.distance_m / 1000).toFixed(0)} km` : " · fri cykling"}</span>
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
            <span className="eyebrow">{event.kind === "race" ? "Lopp" : eventWorkout(event) ? "Gruppass" : "Grupptur"} · {relative(event.starts_at)}</span>
            <h2>{event.title}</h2>
            <dl className="facts">
              <div><dt><Clock size={16} /></dt><dd>{dayLabel(event.starts_at)} kl {timeOf(event.starts_at)}</dd></div>
              <div><dt><Route size={16} /></dt><dd>{r?.name}{event.reverse ? " baklänges" : ""} · {r?.km} km/varv · {r?.climb} hm{event.distance_m ? ` · totalt ${(event.distance_m / 1000).toFixed(0)} km` : ""}</dd></div>
            </dl>
            {event.description && <p className="desc">{event.description}</p>}
            {eventWorkout(event) && (
              <div className="workout-box">
                <div className="row-between"><b>{eventWorkout(event)!.name}</b><span className="meta">{fmtMinutes(durationOf(eventWorkout(event)!))}</span></div>
                <WorkoutChart workout={eventWorkout(event)!} height={56} />
                <span className="meta">Alla kör passet på sin egen FTP, i ERG om trainern stöder det.</span>
              </div>
            )}
            <div className="actions">
              <button className={joined ? "btn" : "btn primary"} onClick={onToggle}>{joined ? "Avanmäl" : "Anmäl mig"}</button>
              {isOwner && <button className="btn danger" onClick={async () => {
                if (confirm("Ta bort loppet för alla?")) { await supabase.from("pedly_events").delete().eq("id", event.id); onDeleted(); }
              }}>Ta bort</button>}
            </div>
            {(joined || isOwner) && <InviteFriends event={event} me={me} participants={participants} />}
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

function InviteFriends({ event, me, participants }: { event: PedlyEvent; me: Profile; participants: string[] }) {
  const friends = useFriends(me);
  const [invited, setInvited] = useState<string[]>([]);
  const [open, setOpen] = useState(false);
  useEffect(() => {
    supabase.from("pedly_event_invites").select("user_id").eq("event_id", event.id).eq("invited_by", me.id)
      .then(({ data }) => setInvited((data ?? []).map((d) => d.user_id)));
  }, [event.id, me.id]);
  const candidates = friends.filter((f) => !participants.includes(f.id));
  if (!friends.length) return null;
  return (
    <div className="invite-box">
      {!open ? <button className="btn subtle" onClick={() => setOpen(true)}><Users />Bjud in vänner</button> : (
        <div className="chip-picker">
          {candidates.length === 0 && <span className="meta">Alla dina vänner är redan med.</span>}
          {candidates.map((f) => {
            const done = invited.includes(f.id);
            return (
              <button key={f.id} className={done ? "pick on" : "pick"} disabled={done} onClick={async () => {
                const { error } = await supabase.from("pedly_event_invites").insert({ event_id: event.id, user_id: f.id, invited_by: me.id });
                if (!error) setInvited((x) => [...x, f.id]);
              }}>
                <Avatar name={f.display_name} size={22} />{f.display_name}{done && <Check size={14} />}
              </button>
            );
          })}
        </div>
      )}
    </div>
  );
}

function CreateEvent({ me, onClose, onCreated }: { me: Profile; onClose: () => void; onCreated: () => void }) {
  const friends = useFriends(me);
  const t = new Date(Date.now() + 86400_000);
  const [kind, setKind] = useState<"race" | "ride">("ride");
  const [content, setContent] = useState<"free" | "library" | "custom">("free");
  const [libId, setLibId] = useState(LIBRARY[1]?.id ?? "");
  const [blocks, setBlocks] = useState<Block[]>([newBlock("warmup"), newBlock("intervals"), newBlock("cooldown")]);
  const [passName, setPassName] = useState("");
  const [title, setTitle] = useState("");
  const [routeId, setRouteId] = useState(ROUTES[0].id);
  const [date, setDate] = useState(t.toLocaleDateString("sv-SE"));
  const [time, setTime] = useState("18:00");
  const [laps, setLaps] = useState(2);
  const [reverse, setReverse] = useState(false);
  const [friendsOnly, setFriendsOnly] = useState(false);
  const [invite, setInvite] = useState<string[]>([]);
  const [err, setErr] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const r = routeById(routeId)!;

  const custom = useMemo(() => expand(blocks, passName), [blocks, passName]);
  const workout: EventWorkout | null = kind === "race" || content === "free" ? null : content === "library" ? libraryById(libId)?.workout ?? null : custom;
  const defaultTitle = kind === "race" ? `${r.name}-loppet` : workout ? workout.name : `${r.name} grupptur`;

  function setBlock(i: number, patch: Partial<Block>) {
    setBlocks((bs) => bs.map((b, j) => (j === i ? ({ ...b, ...patch } as Block) : b)));
  }

  async function create(e: React.FormEvent) {
    e.preventDefault();
    const starts = new Date(`${date}T${time}`);
    if (isNaN(starts.getTime()) || starts.getTime() < Date.now() + 60_000) { setErr("Välj en tid framåt i tiden."); return; }
    if (content === "custom" && kind === "ride" && custom.steps.length === 0) { setErr("Lägg till minst ett block i passet."); return; }
    setBusy(true);
    const { data, error } = await supabase.from("pedly_events").insert({
      created_by: me.id, title: title.trim() || defaultTitle, route_id: routeId, reverse, kind, starts_at: starts.toISOString(),
      distance_m: kind === "race" ? Math.round(r.km * laps * 1000) : null, visibility: friendsOnly ? "friends" : "public",
      workout_id: kind === "ride" && content === "library" ? libId : null,
      workout: kind === "ride" && content === "custom" ? custom : null,
    }).select().single();
    if (error) { setErr(error.message); setBusy(false); return; }
    await supabase.from("pedly_event_signups").insert({ event_id: data.id, user_id: me.id });
    if (invite.length) await supabase.from("pedly_event_invites").insert(invite.map((u) => ({ event_id: data.id, user_id: u, invited_by: me.id })));
    onCreated();
  }

  return (
    <div className="modal-backdrop" onClick={onClose}>
      <form className="modal create" onClick={(e) => e.stopPropagation()} onSubmit={create}>
        <button type="button" className="close" onClick={onClose} aria-label="Stäng"><X /></button>
        <h2>Nytt event</h2>

        <div className="switch">
          <button type="button" className={kind === "ride" ? "on" : ""} onClick={() => setKind("ride")}>Tur eller pass</button>
          <button type="button" className={kind === "race" ? "on" : ""} onClick={() => setKind("race")}>Lopp</button>
        </div>

        {kind === "ride" && (
          <>
            <div className="choice">
              {([["free", "Fri cykling", "Häng med i egen takt"], ["library", "Färdigt pass", "Från Pedlys bibliotek"], ["custom", "Eget pass", "Bygg på en minut"]] as const).map(([v, l, d]) => (
                <button type="button" key={v} className={content === v ? "opt on" : "opt"} onClick={() => setContent(v)}><b>{l}</b><span>{d}</span></button>
              ))}
            </div>
            {content === "library" && (
              <div className="pass-pick">
                <select value={libId} onChange={(e) => setLibId(e.target.value)}>
                  {LIBRARY.map((w) => <option key={w.id} value={w.id}>{w.name} · {fmtMinutes(durationOf(w.workout))}</option>)}
                </select>
                {workout && <WorkoutChart workout={workout} />}
                <span className="meta">{libraryById(libId)?.summary}</span>
              </div>
            )}
            {content === "custom" && (
              <div className="builder">
                <input value={passName} onChange={(e) => setPassName(e.target.value)} placeholder="Passets namn, t.ex. Tisdagsintervaller" maxLength={60} />
                <WorkoutChart workout={custom} />
                <span className="meta total">{fmtMinutes(durationOf(custom))} totalt</span>
                {blocks.map((b, i) => (
                  <div key={i} className="block">
                    <span className="block-name">{BLOCK_LABELS[b.type]}</span>
                    <div className="block-fields">
                      {b.type === "intervals" ? (
                        <>
                          <Num v={b.reps} set={(v) => setBlock(i, { reps: v })} min={1} max={30} w={44} /> ×
                          <Num v={b.onMinutes} set={(v) => setBlock(i, { onMinutes: v })} min={0.25} max={60} step={0.25} w={52} /> min @
                          <Num v={b.onPercent} set={(v) => setBlock(i, { onPercent: v })} min={40} max={200} step={5} w={56} />%
                          <span className="sep">vila</span>
                          <Num v={b.offMinutes} set={(v) => setBlock(i, { offMinutes: v })} min={0} max={30} step={0.25} w={52} /> min @
                          <Num v={b.offPercent} set={(v) => setBlock(i, { offPercent: v })} min={30} max={80} step={5} w={52} />%
                        </>
                      ) : b.type === "steady" ? (
                        <>
                          <Num v={b.minutes} set={(v) => setBlock(i, { minutes: v })} min={1} max={180} w={52} /> min @
                          <Num v={b.percent} set={(v) => setBlock(i, { percent: v })} min={40} max={150} step={5} w={56} />% av FTP
                        </>
                      ) : (
                        <><Num v={b.minutes} set={(v) => setBlock(i, { minutes: v })} min={1} max={60} w={52} /> min</>
                      )}
                    </div>
                    <button type="button" className="icon-btn" aria-label="Ta bort block" onClick={() => setBlocks((bs) => bs.filter((_, j) => j !== i))}><X size={16} /></button>
                  </div>
                ))}
                <div className="add-blocks">
                  {(Object.keys(BLOCK_LABELS) as Block["type"][]).map((t2) => (
                    <button type="button" key={t2} className="btn subtle" onClick={() => setBlocks((bs) => [...bs, newBlock(t2)])}><Plus size={14} />{BLOCK_LABELS[t2]}</button>
                  ))}
                </div>
              </div>
            )}
          </>
        )}

        <div className="fields">
          <label className="wide">Värld<select value={routeId} onChange={(e) => setRouteId(e.target.value)}>
            {ROUTES.map((x) => <option key={x.id} value={x.id}>{x.name} — {x.km} km, {x.climb} hm</option>)}
          </select></label>
          <label>Datum<input type="date" value={date} onChange={(e) => setDate(e.target.value)} /></label>
          <label>Tid<input type="time" value={time} onChange={(e) => setTime(e.target.value)} /></label>
          {kind === "race" && <label>Varv<input type="number" min={1} max={10} value={laps} onChange={(e) => setLaps(Math.max(1, Math.min(10, +e.target.value || 1)))} /></label>}
        </div>
        {kind === "race" && <p className="hint">{(r.km * laps).toFixed(1)} km · alla startar samtidigt</p>}
        <label>Namn <span className="optional">valfritt</span><input value={title} onChange={(e) => setTitle(e.target.value)} maxLength={60} placeholder={defaultTitle} /></label>
        <div className="toggles">
          <label className="toggle"><input type="checkbox" checked={reverse} onChange={(e) => setReverse(e.target.checked)} /><span>Baklänges</span></label>
          <label className="toggle"><input type="checkbox" checked={friendsOnly} onChange={(e) => setFriendsOnly(e.target.checked)} /><span>Bara vänner och inbjudna</span></label>
        </div>

        {friends.length > 0 && (
          <>
            <span className="field-label">Bjud in</span>
            <div className="chip-picker">
              {friends.map((f) => {
                const on = invite.includes(f.id);
                return (
                  <button type="button" key={f.id} className={on ? "pick on" : "pick"} onClick={() => setInvite((x) => on ? x.filter((y) => y !== f.id) : [...x, f.id])}>
                    <Avatar name={f.display_name} size={22} />{f.display_name}{on && <Check size={14} />}
                  </button>
                );
              })}
            </div>
          </>
        )}

        {err && <p className="note err">{err}</p>}
        <button className="btn primary block" disabled={busy}>{busy ? "Skapar…" : invite.length ? `Skapa och bjud in ${invite.length}` : "Skapa"}</button>
      </form>
    </div>
  );
}

function Num({ v, set, min, max, step = 1, w }: { v: number; set: (v: number) => void; min: number; max: number; step?: number; w: number }) {
  return <input className="num" type="number" value={v} min={min} max={max} step={step} style={{ width: w }}
    onChange={(e) => { const n = +e.target.value; if (!isNaN(n)) set(Math.min(max, Math.max(min, n))); }} />;
}
