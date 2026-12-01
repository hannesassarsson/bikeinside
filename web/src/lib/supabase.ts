import { createClient } from "@supabase/supabase-js";

// Public project URL and publishable key (safe in the browser; access is enforced by RLS).
export const SUPABASE_URL = "https://vqimjctsfgncertfzqtp.supabase.co";
export const SUPABASE_KEY = "sb_publishable_96sOYIhhPFIIBxeGLgJRdg_TqvNUwiy";

export const supabase = createClient(SUPABASE_URL, SUPABASE_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, storageKey: "pedly-auth" },
});

export type Profile = { id: string; display_name: string; username: string; ftp: number | null };
export type PedlyEvent = {
  id: string;
  created_by: string;
  title: string;
  description: string | null;
  route_id: string;
  reverse: boolean;
  kind: "race" | "ride";
  distance_m: number | null;
  starts_at: string;
  visibility: "public" | "friends";
  room_code: string;
  workout_id: string | null;
  workout: EventWorkout | null;
};
export type EventWorkout = { name: string; steps: { kind: string; seconds: number; start: number; end: number; label: string }[] };
export type Message = { id: number; event_id: string; user_id: string; body: string; created_at: string };
export type PlannedRide = {
  id: string;
  user_id: string;
  route_id: string;
  reverse: boolean;
  planned_for: string;
  start_time: string | null;
  workout_id: string | null;
  weather: string | null;
  season: string | null;
  note: string | null;
};
export type Friendship = { requester: string; addressee: string; status: "pending" | "accepted" };
