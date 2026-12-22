// Worlds and workouts that exist in the Pedly Mac app (ids must match).
export type RouteInfo = { id: string; name: string; theme: string; km: number; climb: number; summary: string; colors: [string, string] };

export const ROUTES: RouteInfo[] = [
  { id: "skogsslingan", name: "Skogsslingan", theme: "Skog", km: 8.0, climb: 123, summary: "Kuperad runda genom granskog och björkhagar.", colors: ["#3f73bf", "#235a33"] },
  { id: "sjorundan", name: "Sjörundan", theme: "Sjö", km: 12.4, climb: 38, summary: "Platt och snabb runt en stor insjö. Perfekt för klunga.", colors: ["#f29e66", "#1f527a"] },
  { id: "fjallvagen", name: "Fjällvägen", theme: "Fjäll", km: 9.5, climb: 255, summary: "Lång stigning upp mot kalfjället och snabb utför.", colors: ["#598cd9", "#666b7a"] },
  { id: "serpentinen", name: "Serpentinen", theme: "Fjäll", km: 9.0, climb: 213, summary: "Sju hårnålskurvor, klippväggar och vägräcken, sedan lång utför.", colors: ["#6fa0e0", "#7a7468"] },
  { id: "langbacken", name: "Långbacken", theme: "Skog", km: 12.2, climb: 275, summary: "3,2 km snörrak stigning med utsiktstornet i toppen.", colors: ["#5d8fd6", "#2d5a2f"] },
  { id: "mastberget", name: "Mastberget", theme: "Fjäll", km: 12.4, climb: 347, summary: "Tre breda serpentiner upp till tv-masten. Den stora klättringen.", colors: ["#8a7ad0", "#5b5f6e"] },
  { id: "skargardsvagen", name: "Skärgårdsvägen", theme: "Skärgård", km: 10.8, climb: 109, summary: "Granithällar, tallar och havet hela vägen.", colors: ["#73b3f2", "#1a618c"] },
  { id: "hogakusten", name: "Höga kusten", theme: "Skärgård", km: 13.3, climb: 234, summary: "Klippö med branter över havet och tre riktiga backar.", colors: ["#68a8e8", "#2b5f7d"] },
  { id: "grusvagen", name: "Grusvägen", theme: "Grus", km: 7.6, climb: 117, summary: "Grus genom djup barrskog. Tungt och vackert.", colors: ["#4d7a59", "#5c4a33"] },
  { id: "fabodvagen", name: "Fäbodvägen", theme: "Grus", km: 9.2, climb: 159, summary: "Grusväg upp till fäboden på åsen. Hitta rytmen.", colors: ["#7a9a5a", "#6b5236"] },
  { id: "milrundan", name: "Milrundan", theme: "Sjö", km: 22.1, climb: 157, summary: "Drygt två mil med byar, backar och raksträckor.", colors: ["#f2a066", "#1f4f73"] },
  { id: "storsjoleden", name: "Storsjöleden", theme: "Sjö", km: 30.3, climb: 239, summary: "Tre mil runt en stor sjö – och Väggen.", colors: ["#e8906a", "#244a6a"] },
];

export const routeById = (id: string) => ROUTES.find((r) => r.id === id.replace(/-rev$/, ""));

export const WORKOUTS: { id: string; name: string; minutes: number }[] = [
  { id: "recovery-30", name: "Lätt återhämtning", minutes: 30 },
  { id: "endurance-60", name: "Distanstimmen", minutes: 60 },
  { id: "tempo-3x12", name: "Tempo 3×12", minutes: 64 },
  { id: "sweetspot-3x10", name: "Sweet spot 3×10", minutes: 67 },
  { id: "over-under", name: "Över–under", minutes: 60 },
  { id: "threshold-2x20", name: "Tröskel 2×20", minutes: 70 },
  { id: "vo2-5x3", name: "VO2max 5×3", minutes: 55 },
  { id: "bursts-30-30", name: "30/30 bursts", minutes: 50 },
  { id: "sprints-8x15", name: "Sprintträning", minutes: 45 },
  { id: "pyramid", name: "Pyramiden", minutes: 60 },
  { id: "ftp-ramp", name: "FTP-ramptest", minutes: 30 },
  { id: "ftp-20", name: "20-minuterstest", minutes: 50 },
];

export const WEATHER = [
  ["auto", "Efter klockan"], ["day", "Sol"], ["sunset", "Solnedgång"], ["evening", "Kväll"],
  ["overcast", "Mulet"], ["rain", "Regn"], ["fog", "Dimma"],
] as const;
export const SEASONS = [["auto", "Efter datum"], ["spring", "Vår"], ["summer", "Sommar"], ["autumn", "Höst"], ["winter", "Vinter"]] as const;

export const fmtDateTime = (iso: string) =>
  new Date(iso).toLocaleString("sv-SE", { weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit" });

export const relative = (iso: string) => {
  const ms = new Date(iso).getTime() - Date.now();
  const abs = Math.abs(ms), m = Math.round(abs / 60000), h = Math.round(abs / 3600000), d = Math.round(abs / 86400000);
  const s = m < 60 ? `${m} min` : h < 36 ? `${h} h` : `${d} dagar`;
  return ms >= 0 ? `om ${s}` : `för ${s} sedan`;
};
