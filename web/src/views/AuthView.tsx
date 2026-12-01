import { useState } from "react";
import { supabase } from "../lib/supabase";
import { Logo } from "../App";

export default function AuthView() {
  const [mode, setMode] = useState<"in" | "up">("in");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [name, setName] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState<{ text: string; ok?: boolean } | null>(null);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setMsg(null);
    if (mode === "in") {
      const { error } = await supabase.auth.signInWithPassword({ email, password });
      if (error) setMsg({ text: error.message === "Invalid login credentials" ? "Fel e-post eller lösenord." : error.message });
    } else {
      if (name.trim().length < 2) { setMsg({ text: "Skriv ett namn (minst 2 tecken)." }); setBusy(false); return; }
      const { data, error } = await supabase.auth.signUp({
        email, password, options: { data: { display_name: name.trim() }, emailRedirectTo: window.location.origin },
      });
      if (error) setMsg({ text: error.message.includes("Password") ? "Lösenordet måste vara minst 6 tecken." : error.message });
      else if (!data.session) setMsg({ text: "Kolla din mejl och klicka på länken för att bekräfta kontot.", ok: true });
    }
    setBusy(false);
  }

  return (
    <div className="auth">
      <div className="auth-hero">
        <Logo big />
        <h1>Cykla tillsammans.</h1>
        <p className="muted">Anmäl dig till lopp, planera dina rundor, lägg till kompisar och snacka i loppchatten – och kör allt i Pedly på din Mac.</p>
      </div>
      <form className="card auth-card" onSubmit={submit}>
        <div className="segmented">
          <button type="button" className={mode === "in" ? "on" : ""} onClick={() => setMode("in")}>Logga in</button>
          <button type="button" className={mode === "up" ? "on" : ""} onClick={() => setMode("up")}>Skapa konto</button>
        </div>
        {mode === "up" && (
          <label>Namn<input value={name} onChange={(e) => setName(e.target.value)} maxLength={32} placeholder="Det andra ser" autoComplete="nickname" /></label>
        )}
        <label>E-post<input type="email" required value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="email" /></label>
        <label>Lösenord<input type="password" required minLength={6} value={password} onChange={(e) => setPassword(e.target.value)} autoComplete={mode === "in" ? "current-password" : "new-password"} /></label>
        {msg && <p className={msg.ok ? "note ok" : "note err"}>{msg.text}</p>}
        <button className="primary" disabled={busy}>{busy ? "Ett ögonblick…" : mode === "in" ? "Logga in" : "Skapa konto"}</button>
      </form>
    </div>
  );
}
