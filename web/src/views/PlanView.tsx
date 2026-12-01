import { useCallback, useEffect, useMemo, useState } from "react";
import { supabase, type PlannedRide, type Profile } from "../lib/supabase";
import { ROUTES, SEASONS, WEATHER, WORKOUTS, routeById } from "../lib/data";
import { Chevron, Plus, X } from "./Icons";

const iso = (d: Date) => d.toLocaleDateString("sv-SE");
const mondayOf = (d: Date) => { const x = new Date(d); x.setHours(0, 0, 0, 0); x.setDate(x.getDate() - ((x.getDay() + 6) % 7)); return x; };

export default function PlanView({ me }: { me: Profile }) {
  const [week, setWeek] = useState(() => mondayOf(new Date()));
  const [rides, setRides] = useState<PlannedRide[]>([]);
  const [adding, setAdding] = useState<string | null>(null);
  const days = useMemo(() => Array.from({ length: 7 }, (_, i) => { const d = new Date(week); d.setDate(d.getDate() + i); return d; }), [week]);

  const load = useCallback(async () => {
    const { data } = await supabase.from("pedly_planned_rides").select("*")
      .gte("planned_for", iso(days[0])).lte("planned_for", iso(days[6])).order("start_time");
    setRides((data ?? []) as PlannedRide[]);
  }, [days]);
  useEffect(() => { load(); }, [load]);

  const shift = (n: number) => { const w = new Date(week); w.setDate(w.getDate() + 7 * n); setWeek(w); };
  const today = iso(new Date());
  const total = rides.length;

  return (
    <section>
      <div className="page-head">
        <h1>Planera</h1>
        <div className="week-nav">
          <button className="icon-btn" onClick={() => shift(-1)} aria-label="Förra veckan"><span className="flip"><Chevron /></span></button>
          <span>Vecka {weekNumber(week)}</span>
          <button className="icon-btn" onClick={() => shift(1)} aria-label="Nästa vecka"><Chevron /></button>
        </div>
      </div>
      <p className="muted lead">{total ? `${total} pass planerade den här veckan.` : "Inget planerat den här veckan."} Dagens plan visas på startsidan i Pedly.</p>
      <div className="list agenda">
        {days.map((d) => {
          const key = iso(d);
          const list = rides.filter((r) => r.planned_for === key);
          return (
            <div key={key} className={key === today ? "agenda-day today" : "agenda-day"}>
              <div className="agenda-date">
                <span>{d.toLocaleDateString("sv-SE", { weekday: "short" })}</span>
                <b>{d.getDate()}</b>
              </div>
              <div className="agenda-items">
                {list.length === 0 && <span className="meta">Vila</span>}
                {list.map((r) => {
                  const route = routeById(r.route_id);
                  const w = WORKOUTS.find((x) => x.id === r.workout_id);
                  return (
                    <span key={r.id} className="plan-chip">
                      <span className="swatch" style={{ background: route?.colors[1] }} />
                      {r.start_time && <b>{r.start_time.slice(0, 5)}</b>}
                      <span>{route?.name}{r.reverse ? " ↺" : ""}</span>
                      <span className="meta">{w ? w.name : "Fri"}</span>
                      <button aria-label="Ta bort" onClick={async () => { await supabase.from("pedly_planned_rides").delete().eq("id", r.id); load(); }}><X size={14} /></button>
                    </span>
                  );
                })}
              </div>
              <button className="icon-btn" onClick={() => setAdding(key)} aria-label="Planera"><Plus /></button>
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
  const [workout, setWorkout] = useState("");
  const [reverse, setReverse] = useState(false);
  const [more, setMore] = useState(false);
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
    <div className="modal-backdrop" onClick={onClose}>
      <form className="modal" onClick={(e) => e.stopPropagation()} onSubmit={save}>
        <button type="button" className="close" onClick={onClose} aria-label="Stäng"><X /></button>
        <h2>{new Date(date).toLocaleDateString("sv-SE", { weekday: "long", day: "numeric", month: "long" })}</h2>
        <label>Värld<select value={routeId} onChange={(e) => setRouteId(e.target.value)}>
          {ROUTES.map((x) => <option key={x.id} value={x.id}>{x.name} — {x.km} km, {x.climb} hm</option>)}
        </select></label>
        <div className="fields">
          <label>Tid<input type="time" value={time} onChange={(e) => setTime(e.target.value)} /></label>
          <label className="wide">Pass<select value={workout} onChange={(e) => setWorkout(e.target.value)}>
            <option value="">Fri cykling</option>
            {WORKOUTS.map((w) => <option key={w.id} value={w.id}>{w.name} ({w.minutes} min)</option>)}
          </select></label>
        </div>
        <label className="toggle"><input type="checkbox" checked={reverse} onChange={(e) => setReverse(e.target.checked)} /><span>Baklänges</span></label>
        {more ? (
          <>
            <div className="fields">
              <label>Väder<select value={weather} onChange={(e) => setWeather(e.target.value)}>{WEATHER.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
              <label>Årstid<select value={season} onChange={(e) => setSeason(e.target.value)}>{SEASONS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select></label>
            </div>
            <label>Anteckning<input value={note} onChange={(e) => setNote(e.target.value)} maxLength={200} /></label>
          </>
        ) : <button type="button" className="link" onClick={() => setMore(true)}>Fler val (väder, årstid, anteckning)</button>}
        {err && <p className="note err">{err}</p>}
        <button className="btn primary block">Spara</button>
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
