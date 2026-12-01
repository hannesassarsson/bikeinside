import type { EventWorkout } from "../lib/supabase";
import { durationOf, zoneColor } from "../lib/workouts";

/** Bar chart of a workout: width = time, height = % of FTP, colour = zone. */
export default function WorkoutChart({ workout, height = 64 }: { workout: EventWorkout; height?: number }) {
  const total = Math.max(durationOf(workout), 1);
  const peak = Math.max(1.2, ...workout.steps.map((s) => Math.max(s.start, s.end)));
  let t = 0;
  const W = 600;
  return (
    <svg className="workout-chart" viewBox={`0 0 ${W} ${height}`} preserveAspectRatio="none" style={{ height }}>
      <line x1="0" x2={W} y1={height - height / peak} y2={height - height / peak} stroke="rgba(255,255,255,.18)" strokeDasharray="3 3" />
      {workout.steps.map((s, i) => {
        const x0 = (t / total) * W, x1 = ((t + s.seconds) / total) * W;
        t += s.seconds;
        const y0 = height - (s.start / peak) * height, y1 = height - (s.end / peak) * height;
        const gap = x1 - x0 > 3 ? 0.8 : 0;
        return <path key={i} d={`M${x0 + gap} ${height} L${x0 + gap} ${y0} L${x1} ${y1} L${x1} ${height} Z`} fill={zoneColor((s.start + s.end) / 2)} opacity={0.92} />;
      })}
    </svg>
  );
}
