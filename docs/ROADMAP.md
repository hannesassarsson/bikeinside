# Pedly – förbättringar och idéer

Prioriterad lista över vad som återstår. **Kända brister** först, sedan funktioner.

## 1. Kända brister och risker (åtgärda först)

| Område | Problem | Förslag |
|---|---|---|
| Installation | Appen är inte signerad av Apple – nya användare måste trycka "Öppna ändå". Största tröskeln för spridning. | Apple Developer-konto (99 USD/år) → signera + notarisera i release-flödet. |
| Supabase | Multiplayer och dagsform går via projektet *garmin-bridge*. Gratisprojekt **pausas efter en veckas inaktivitet** – då slutar online-cykling och Garmin-dagsform fungera. | Håll projektet aktivt, eller flytta multiplayer till ett eget projekt / betald nivå. |
| Multiplayer-säkerhet | Kanalerna är publika: vem som helst med appen kan gå med i rummet "alla", sätta valfritt namn och skicka heja-rop. Ingen moderering eller hastighetsbegränsning per användare. | Anonym inloggning (Supabase Auth) + privata kanaler, begränsa meddelanden, möjlighet att blockera. |
| Ej testat på riktigt | intervals.icu-uppladdning (ingen API-nyckel), Garmin-dagsform med riktig token, passbyggaren (ingen skärmdump), regn-partiklarna efter justering. | Testa manuellt och rapportera. |
| GPX | Brusig GPS-höjd kan ge konstiga backar; långa rundor (>40 km) får grövre terräng som kan sticka upp genom vägen. | Finjustera utjämning; terräng bara i en korridor längs vägen istället för hela rutan. |
| Fysik | Ingen bromsning i utförsbackar, ingen virtuell växling, ingen kalibrering (spindown) av trainern. | Lägg till spindown via FTMS, virtuella växlar (piltangenter/knappar). |
| Tester | Kärnan har 100+ tester, men appens gränssnitt testas bara med skärmdumpar. | UI-tester för start, åkning och sammanfattning i CI. |

## 2. Snart (stor nytta, rimlig insats)

- **Engelska + miles/pounds** – nödvändigt för att nå fler än svenskar.
- **Virtuella växlar** – växla med tangentbordet eller en Bluetooth-knapp, trainern ändrar motståndet.
- **Fler kontroller** – Bluetooth-fjärrkontroller/knappar på styret (heja, kamera, växla).
- **Klubbar** – fasta rumskoder med namn, veckolopp och liga med poäng.
- **Topplistor på segment** – globala tider per klättring/spurt (kräver inloggning + databas).
- **Automatisk FTP-uppskattning** – föreslå ny FTP från hårda pass utan att köra test.
- **Fler färdiga pass** – t.ex. 40/20, sweet spot-progression, "inför 30 mil".
- **Bättre spöke** – välj mot vilket varv/vilken dag, eller tävla mot en väns spöke.

## 3. Senare (större satsningar)

- **iPad- och iPhone-version** – RealityKit fungerar där också; telefonen kan även vara fjärrkontroll eller andra skärm.
- **Apple Watch-puls** och export till **Apple Hälsa**.
- **Publik i realtid** – webbsida där familj och vänner följer turen live och skickar heja-rop.
- **Stad och kullersten** – en stadsvärld med hus, broar och kullerstensbacke.
- **Ruttredigerare** – rita en egen runda på kartan direkt i appen.
- **Riktiga 3D-modeller** – cykel och riggad cyklist (USDZ) när/om bra gratis- eller köpta modeller finns.
- **Strava-uppladdning** – om API-åtkomst blir möjlig utan prenumeration.
- **Musik** – Apple Music/Spotify-kontroller i HUD:en.
- **Tillgänglighet** – VoiceOver, högre kontrast, större text i HUD.

## 4. Klart (för referens)

Smart trainer (FTMS) med ERG och backsimulering · wattmätare, puls, kadens · 7 världar + baklänges ·
GPX-import · väder och dygn · RealityKit-grafik med grafikinställningar · medcyklister och drafting ·
multiplayer, grupplopp, heja · spöke · röstcoach och ljud · 12 pass + egna pass + import/export ·
FTP-test · träningsplaner · statistik (CTL/ATL/TSB, effektkurva, FTP-historik) · dagsform från Garmin ·
XP, nivåer, utmärkelser, tröjor · .fit-export, intervals.icu · delningsbild · kraschskydd · DMG och release-flöde.
