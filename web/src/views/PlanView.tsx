import { useCallback, useEffect, useMemo, useState } from "react";
import { supabase, type PlannedRide, type Profile } from "../lib/supabase";
import { ROUTES, SEASONS, WEATHER, WORKOUTS, routeById } from "../lib/data";
import RouteArt from "./RouteArt";

const iso = (d: Date) => new Date(d.getTime() - d.getTimezoneOffset() * 60000).toISOString().slice(0, 10);
const mondayOf = (d: Date) => { const x = new Date(d); x.setHours(0, 0, 0, 0); x.setDate(x.getDate() - ((x.getDay() + 6) % 7)); return x; };

export default function PlanView({ me }: { me: Profile }) {
  const [week, setWeek] = useState(() => mondayOf(new Date()));
  const [rides, setRides] = useState<PlannedRide[]>([]);
  const [adding, setAdding] = useState<string | null>(null);

  const days = useMemo(() => Array.from({ length: 7 }, (_, i) => { const d = new Date(week); d.setDate(d.getDate() + i); return d; }), [week]);

  const load = useCallback(async () => {
    const { data } = await supabase.from("pedly_planned_rides").select("*")
      .gte("planned_for", iso(days[0])).lte("planned_for", iso(days[6])).order("planned_for").order("start_time");
    setRides((data ?? []) as PlannedRide[]);
  }, [days]);
  useEffect(() => { load(); }, [load]);

  const today = iso(new Date());
  return (
    <section>
      <div className="page-head">
        <div>
          <h2>Planera dina rundor</h2>
          <p className="muted">Lägg in vilken värld och vilket pass du ska köra. Pedly visar dagens plan när du öppnar appen.</p>
        </div>
      </div>
      <div className="row between week-nav">
        <button className="ghost" onClick={() => { const w = new Date(week); w.setDate(w.getDate() - 7); setWeek(w); }}>‹ Förra</button>
        <b>Vecka {weekNumber(week)} · {days[0].toLocaleDateString("sv-SE", { day: "numeric", month: "short" })} – {days[6].toLocaleDateString("sv-SE", { day: "numeric", month: "short" })}</b>
        <button className="ghost" onClick={() => { const w = new Date(week); w.setDate(w.getDate() + 7); setWeek(w); }}>Nästa ›</button>
      </div>
      <div className="week">
        {days.map((d) => {
          const key = iso(d);
          const list = rides.filter((r) => r.planned_for === key);
          return (
            <div key={key} className={key === today ? "day today" : "day"}>
              <div className="day-head">
                <span>{d.toLocaleDateString("sv-SE", { weekday: "short" })}</span>
                <b>{d.getDate()}</b>
              </div>
              {list.map((r) => {
                const route = routeById(r.route_id);
                const w = WORKOUTS.find((x) => x.id === r.workout_id);
                return (
                  <div key={r.id} className="plan-item">
                    <RouteArt route={route} height={40} />
                    <div className="plan-text">
                      <b>{route?.name ?? r.route_id}{r.reverse ? " ↺" : ""}</b>
                      <span className="small muted">{r.start_time ? r.start_time.slice(0, 5) + " · " : ""}{w ? w.name : "Fri cykling"}</span>
                      {r.note && <span className="small">{r.note}</span>}
                    </div>
                    <button className="icon" aria-label="Ta bort" onClick={async () => { await supabase.from("pedly_planned_rides").delete().eq("id", r.id); load(); }}>×</button>
                  </div>
                );
              })}
              <button className="add" onClick={() => setAdding(key)}>+ Planera</button>
            </div>
          );
        })}
      </div>
      {adding && <AddPlan me={me} date={adding} onClose={() => setAdding(null)} onSaved={() => { setAdding(null); load(); }} />}
    </section>
  );
}

function AddPlan({ me, date, onClose, onSaved }: { me: Profile; date: string; onClose: () => void; onSaved: () => void }) {
  const [routeId, setRouteId] = useState(ROUTES[0].id);
  const [time, setTime] = useState("18:00");
  const [reverse, setReverse] = useState(false);
  const [workout, setWorkout] = useState("");
  const [weather, setWeather] = useState("auto");
  const [season, setSeason] = useState("auto");
  const [note, setNote] = useState("");
  const [err, setErr] = useState<string | null>(null);

  async function save(e: React.FormEvent) {
    e.preventDefault();
    const { error } = await supabase.from("pedly_planned_rides").insert({
      user_id: me.id, route_id: routeId, reverse, planned_for: date, start_time: time || null,
      workout_id: workout || null, weather, season, note: note.trim() || null,
    });
    if (error) setErr(error.message); else onSaved();
  }

  return (
    <div className="sheet-backdrop" onClick={onClose}>
      <form className="sheet form" onClick={(e) => e.stopPropagation()} onSubmit={save}>
        <button type="button" className="close" onClick={onClose} aria-label="Stäng">×</button>
        <div className="sheet-body">
          <h2>Planera {new Date(date).toLocaleDateString("sv-SE", { weekday: "long", day: "numeric", month: "long" })}</h2>
          <div className="route-pick">
            {ROUTES.map((x) => (
              <button type="button" key={x.id} className={x.id === routeId ? "route on" : "route"} onClick={() => setRouteId(x.id)}>
                <RouteArt route={x} height={54} />
                <span>{x.name}</span><span className="muted small">{x.km} km · {x.climb} hm</span>
              </button>
            ))}
          </div>
          <div className="row gap wrap">
            <label>Tid<input type="time" value={time} onChange={(e) => setTime(e.target.value)} /></label>
            <label className="grow">Pass<select value={workout} onChange={(e) => setWorkout(e.target.value)}>
              <option value="">Fri cykling</option>
              {WORKOUTS.map((w) => <option key={w.id} value={w.id}>{w.name} ({w.minutes} min)</option>)}
            </select></label>
          </div>
          <div className="row gap wrap">
            <label className="grow">Väder<select value={weather} onChange={(e) => setWeather(e.target.value)}>{WEATHER.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
            <label className="grow">Årstid<select value={season} onChange={(e) => setSeason(e.target.value)}>{SEASONS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
          </div>
          <label className="check"><input type="checkbox" checked={reverse} onChange={(e) => setReverse(e.target.checked)} /> Kör baklänges</label>
          <label>Anteckning<input value={note} onChange={(e) => setNote(e.target.value)} maxLength={200} placeholder="T.ex. lugnt, testa nya växlarna" /></label>
          {err && <p className="note err">{err}</p>}
          <button className="primary">Spara</button>
        </div>
      </form>
    </div>
  );
}

function weekNumber(d: Date) {
  const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()));
  const day = t.getUTCDay() || 7;
  t.setUTCDate(t.getUTCDate() + 4 - day);
  const y = new Date(Date.UTC(t.getUTCFullYear(), 0, 1));
  return Math.ceil(((t.getTime() - y.getTime()) / 86400000 + 1) / 7);
}
