// Minimal line icons (24px grid, currentColor).
const base = { width: 18, height: 18, viewBox: "0 0 24 24", fill: "none", stroke: "currentColor", strokeWidth: 2, strokeLinecap: "round" as const, strokeLinejoin: "round" as const };
type P = { size?: number };
const svg = (path: React.ReactNode) => ({ size = 18 }: P) => <svg {...base} width={size} height={size} aria-hidden>{path}</svg>;

export const Flag = svg(<><path d="M5 21V4" /><path d="M5 4h11l-2 4 2 4H5" /></>);
export const Calendar = svg(<><rect x="3" y="5" width="18" height="16" rx="2" /><path d="M3 10h18M8 3v4M16 3v4" /></>);
export const Users = svg(<><circle cx="9" cy="8" r="3.5" /><path d="M2.5 20c.8-3.5 3.4-5.5 6.5-5.5s5.7 2 6.5 5.5" /><path d="M16 4.5a3.5 3.5 0 0 1 0 7M18.5 14.8c1.6.8 2.6 2.6 3 5.2" /></>);
export const User = svg(<><circle cx="12" cy="8" r="4" /><path d="M4 21c1-4 4-6 8-6s7 2 8 6" /></>);
export const Plus = svg(<path d="M12 5v14M5 12h14" />);
export const X = svg(<path d="M6 6l12 12M18 6L6 18" />);
export const Clock = svg(<><circle cx="12" cy="12" r="9" /><path d="M12 7v5l3 2" /></>);
export const Route = svg(<><circle cx="6" cy="18" r="2.5" /><circle cx="18" cy="6" r="2.5" /><path d="M8.5 18H15a3 3 0 0 0 0-6H9a3 3 0 0 1 0-6h6.5" /></>);
export const Chat = svg(<path d="M4 5h16v11H9l-5 4z" />);
export const Check = svg(<path d="M5 12.5l4.5 4.5L19 7.5" />);
export const LogOut = svg(<><path d="M15 4h4v16h-4" /><path d="M10 8l-4 4 4 4M6 12h10" /></>);
export const Search = svg(<><circle cx="11" cy="11" r="6.5" /><path d="M16 16l4.5 4.5" /></>);
export const Chevron = svg(<path d="M9 6l6 6-6 6" />);
export const Mountain = svg(<path d="M3 19l6-10 4 6 2-3 6 7z" />);
