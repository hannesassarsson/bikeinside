import type { EventWorkout } from "./supabase";
import library from "./workouts.json";

export type LibraryWorkout = { id: string; name: string; summary: string; category: string; workout: EventWorkout };
export const LIBRARY = library as LibraryWorkout[];
export const libraryById = (id: string | null | undefined) => LIBRARY.find((w) => w.id === id);

export const durationOf = (w: EventWorkout) => w.steps.reduce((a, s) => a + s.seconds, 0);
export const fmtMinutes = (sec: number) => {
  const m = Math.round(sec / 60);
  return m >= 60 ? `${Math.floor(m / 60)} h ${m % 60 ? `${m % 60} min` : ""}`.trim() : `${m} min`;
};

/** Power zone colours, same as the Mac app. */
export function zoneColor(f: number) {
  if (f < 0.55) return "#9ea3ad";
  if (f < 0.75) return "#3a8cff";
  if (f < 0.9) return "#40cc66";
  if (f < 1.05) return "#ffd126";
  if (f < 1.2) return "#ff801f";
  if (f < 1.5) return "#f23838";
  return "#ad4df2";
}

// ---- Simple builder: a handful of blocks that expand into steps ----
export type Block =
  | { type: "warmup"; minutes: number }
  | { type: "steady"; minutes: number; percent: number }
  | { type: "intervals"; reps: number; onMinutes: number; onPercent: number; offMinutes: number; offPercent: number }
  | { type: "cooldown"; minutes: number };

export const BLOCK_LABELS: Record<Block["type"], string> = {
  warmup: "Uppvärmning", steady: "Jämnt block", intervals: "Intervaller", cooldown: "Nedvarvning",
};

export const newBlock = (type: Block["type"]): Block => {
  switch (type) {
    case "warmup": return { type, minutes: 10 };
    case "steady": return { type, minutes: 20, percent: 85 };
    case "intervals": return { type, reps: 4, onMinutes: 4, onPercent: 105, offMinutes: 3, offPercent: 50 };
    case "cooldown": return { type, minutes: 8 };
  }
};

export function expand(blocks: Block[], name: string): EventWorkout {
  const steps: EventWorkout["steps"] = [];
  for (const b of blocks) {
    if (b.type === "warmup") steps.push({ kind: "warmup", seconds: b.minutes * 60, start: 0.45, end: 0.75, label: "Uppvärmning" });
    if (b.type === "cooldown") steps.push({ kind: "cooldown", seconds: b.minutes * 60, start: 0.65, end: 0.4, label: "Nedvarvning" });
    if (b.type === "steady") steps.push({ kind: "steady", seconds: b.minutes * 60, start: b.percent / 100, end: b.percent / 100, label: `${b.minutes} min @ ${b.percent} %` });
    if (b.type === "intervals") {
      for (let i = 0; i < b.reps; i++) {
        steps.push({ kind: "work", seconds: b.onMinutes * 60, start: b.onPercent / 100, end: b.onPercent / 100, label: `Intervall ${i + 1}/${b.reps}` });
        if (i < b.reps - 1 || b.offMinutes > 0) steps.push({ kind: "recovery", seconds: b.offMinutes * 60, start: b.offPercent / 100, end: b.offPercent / 100, label: "Vila" });
      }
    }
  }
  return { name: name.trim() || "Eget pass", steps: steps.filter((s) => s.seconds > 0) };
}
