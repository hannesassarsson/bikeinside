# Pedly i garmin-bridge (Supabase)

Migreringarna är redan applicerade på projektet `vqimjctsfgncertfzqtp` (garmin-bridge) via Supabase MCP:

- `pedly_social` – tabellerna `pedly_profiles`, `pedly_friendships`, `pedly_events`,
  `pedly_event_signups`, `pedly_event_messages`, `pedly_planned_rides` med RLS och realtid för chatt/anmälningar.
- `pedly_social_private_helpers` – hjälpfunktionerna (`pedly_are_friends`, `pedly_can_see_event`,
  `pedly_in_event`, chattens hastighetsgräns) flyttade till schemat `pedly_private` som inte exponeras i API:t.

Policyerna testades med två simulerade användare i en återställd transaktion: publika lopp syns för alla,
vänlopp bara för vänner, chatten bara för anmälda/arrangör, planerade rundor bara för ägaren.
- `pedly_usernames`, `pedly_username_default(_fix)` – unika användarnamn (`^[a-z0-9_]{3,20}$`) i stället för vänkoder;
  en trigger skapar ett ledigt namn från visningsnamnet om klienten inte skickar något.
- `pedly_username_available` – ja/nej-kontroll för registreringsformuläret (kan anropas utan inloggning).
- `pedly_event_workouts_invites` – event kan bära ett pass (`workout_id` från appens bibliotek eller egna steg i
  `workout` jsonb) och man kan bjuda in vänner (`pedly_event_invites`); inbjudna ser även bara-vänner-event.
