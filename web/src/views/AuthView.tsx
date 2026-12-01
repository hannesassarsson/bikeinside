import { useState } from "react";
import { supabase } from "../lib/supabase";
import { Logo } from "../App";

export const USERNAME_RE = /^[a-z0-9_]{3,20}$/;

export default function AuthView() {
  const [mode, setMode] = useState<"in" | "up">("in");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [username, setUsername] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ text: string; ok?: boolean } | null>(null);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setMsg(null);
    if (mode === "in") {
      const { error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) setMsg({ text: error.message === "Invalid login credentials" ? "Fel e-post eller lösenord." : error.message === "Email not confirmed" ? "Bekräfta din e-post via länken i mejlet först." : error.message });
    } else {
      const u = username.trim().toLowerCase();
      if (!USERNAME_RE.test(u)) { setMsg({ text: "Användarnamn: 3–20 tecken, a–z, 0–9 eller _." }); setBusy(false); return; }
      const { data: taken } = await supabase.rpc("pedly_username_available", { p_username: u });
      if (taken === false) { setMsg({ text: `@${u} är redan taget.` }); setBusy(false); return; }
      const { data, error } = await supabase.auth.signUp({
        email, password, options: { data: { username: u, display_name: u }, emailRedirectTo: window.location.origin + import.meta.env.BASE_URL },
      });
      if (error) setMsg({ text: error.message.includes("Password") ? "Lösenordet måste vara minst 6 tecken." : error.message });
      else if (!data.session) setMsg({ text: "Klart! Kolla din mejl och klicka på länken för att bekräfta kontot.", ok: true });
    }
    setBusy(false);
  }

  return (
    <div className="auth">
      <div className="auth-box">
        <Logo big />
        <p className="muted center">Lopp, planering och vänner för Pedly.</p>
        <form className="panel auth-form" onSubmit={submit}>
          <div className="switch">
            <button type="button" className={mode === "in" ? "on" : ""} onClick={() => { setMode("in"); setMsg(null); }}>Logga in</button>
            <button type="button" className={mode === "up" ? "on" : ""} onClick={() => { setMode("up"); setMsg(null); }}>Skapa konto</button>
          </div>
          {mode === "up" && (
            <label>Användarnamn
              <div className="at-input"><span>@</span><input value={username} onChange={(e) => setUsername(e.target.value.toLowerCase().replace(/[^a-z0-9_]/g, ""))} maxLength={20} placeholder="hannes" autoComplete="username" /></div>
            </label>
          )}
          <label>E-post<input type="email" required value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="email" /></label>
          <label>Lösenord<input type="password" required minLength={6} value={password} onChange={(e) => setPassword(e.target.value)} autoComplete={mode === "in" ? "current-password" : "new-password"} /></label>
          {msg && <p className={msg.ok ? "note ok" : "note err"}>{msg.text}</p>}
          <button className="btn primary block" disabled={busy}>{busy ? "Ett ögonblick…" : mode === "in" ? "Logga in" : "Skapa konto"}</button>
        </form>
      </div>
    </div>
  );
}
