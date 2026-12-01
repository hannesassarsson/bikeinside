import type { RouteInfo } from "../lib/data";

/** Small painted landscape for a world, in the same spirit as the Mac app. */
export default function RouteArt({ route, height = 100 }: { route?: RouteInfo; height?: number }) {
  const [sky, ground] = route?.colors ?? ["#3f73bf", "#235a33"];
  const mountain = route?.theme === "Fjäll";
  const water = route?.theme === "Sjö" || route?.theme === "Skärgård";
  return (
    <svg className="route-art" viewBox="0 0 300 100" preserveAspectRatio="none" style={{ height }}>
      <defs>
        <linearGradient id={`s-${route?.id}`} x1="0" y1="0" x2="0" y2="1"><stop offset="0" stopColor={sky} /><stop offset="1" stopColor="#dfe8f0" /></linearGradient>
      </defs>
      <rect width="300" height="100" fill={`url(#s-${route?.id})`} />
      <circle cx="235" cy="26" r="9" fill="#fff6d8" opacity="0.95" />
      <path d={mountain ? "M0 62 L40 30 L70 50 L110 18 L150 52 L190 26 L230 55 L270 34 L300 50 V100 H0Z" : "M0 64 Q50 48 100 60 T200 56 T300 60 V100 H0Z"}
        fill={mountain ? "#7d8796" : "#6f8f6a"} opacity="0.75" />
      {mountain && <path d="M100 26 L110 18 L120 28 Z M182 33 L190 26 L198 35 Z" fill="#fff" />}
      {water && <rect y="62" width="300" height="10" fill="#2e6b93" opacity="0.8" />}
      <path d="M0 72 Q80 64 150 72 T300 70 V100 H0Z" fill={ground} />
      {Array.from({ length: 14 }).map((_, i) => (
        <path key={i} d={`M${12 + i * 21} 74 l6 -16 l6 16 z`} fill="#1d3b26" opacity={0.85} />
      ))}
      <path d="M120 100 Q150 80 170 72 L176 72 Q160 82 150 100 Z" fill="#3a3d44" />
    </svg>
  );
}
