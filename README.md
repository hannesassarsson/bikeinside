# Pedly

Ett virtuellt cykelspel för Mac. Du cyklar på din smarta trainer genom svenska landskap med skog, sjöar och fjäll. Trainern känner av backarna, och du kan köra strukturerade pass i ERG-läge eller cykla i klunga med datorstyrda medcyklister. Allt kan exporteras till Strava och Garmin.

## Kom igång

1. Öppna `Bikeinside.xcodeproj` i Xcode 16 eller senare.
2. Välj schemat **Bikeinside** och tryck **⌘R**.
3. Godkänn Bluetooth-frågan första gången appen startar.
4. Gå till **Enheter**, tryck **Sök efter enheter** och anslut din trainer, ditt pulsband och så vidare.

Har du ingen trainer inkopplad kan du cykla med piltangenterna (↑/↓ ändrar den simulerade effekten).

## Funktioner

- **3D-grafik med RealityKit** och en egen Metal-shader för färg och dis, mjuka skuggor och himmel med moln.
- **Tre världar** som genereras i kod: *Skogsslingan* (kuperad skog), *Sjörundan* (platt runda runt en insjö) och *Fjällvägen* (lång klättring upp mot kalfjället). Där finns granar, tallar, björkar, röda stugor med vita knutar och flaggstänger.
- **Realistisk fysik**: lutning, rullmotstånd, luftmotstånd (CdA räknas från längd och vikt), luftens densitet på höjd, rotationströghet och drafting.
- **Smart trainer via Bluetooth FTMS** med backsimulering (justerbar "trainerkänsla") och ERG-läge. Wattmätare (CPS), pulsband (HRS) och kadenssensorer (CSC) stöds också. Enheterna återansluts automatiskt.
- **12 träningspass**: återhämtning, distans, tempo, sweet spot, över–under, tröskel, VO2max, 30/30, sprinter, pyramid, **FTP-ramptest** och **20-minuterstest**. Det går också att importera `.erg`- och `.mrc`-filer.
- **Medcyklister** i fem tempogrupper som trycker på i backarna och som du kan ligga i draften bakom.
- **Segment**: klättringar och spurter tas med tid, och personbästa sparas.
- **Statistik**: NP, IF, TSS, tid i zoner och bästa effekt (5 s, 1 min, 5 min, 20 min).
- **Export** till `.fit`, som fungerar i Strava, Garmin Connect, TrainingPeaks och intervals.icu.
- Fem kameravinklar och en HUD med effektzoner, höjdprofil, minikarta och ledartavla.
- Detaljerade cyklar (kedja, kassett, flaska, höga fälgar) och cyklister vars ben följer pedalerna efter din kadens.

### Kortkommandon under åkning

| Tangent | Funktion |
|---|---|
| ↑ / ↓ | Simulerad effekt ±10 W (shift: ±50 W) |
| Mellanslag | Pausa / fortsätt |
| C, 1–5 | Kameravinklar |
| E | ERG på/av (i fri cykling: håll valt wattal) |
| L | Lås / släpp wattalet du håller just nu |
| + / − | Passintensitet ±5 % |
| N | Hoppa till nästa steg i passet |
| Esc | Avsluta åkningen |
| H | Visa kortkommandon |

## Arkitektur

```
BikeinsideCore/     Swift-paket utan UI (byggs och testas även på Linux)
  Physics/          kraftbalans, steady state, drafting
  Route/            banor: spline, höjdprofil, lutning, automatisk klättringsdetektering
  World/            terräng (avståndsfält, sjöar, fjäll), meshar, träd/hus, väg, ben-IK
  Sensors/          FTMS/CPS/HRS/CSC-parsers, sensorfusion, trainerstyrning (tillståndsmaskin)
  Workouts/         pass, passbibliotek, .erg/.mrc-import
  Ride/             åkmotor (fysik, bottar, segment, varv, inspelning), statistik
  Export/           FIT-kodare
Bikeinside/         macOS-appen (SwiftUI + RealityKit + CoreBluetooth)
  World/            RealityKit-scen, Metal-shader (vertexfärg + dis), animerade cyklister
```

All logik som går att testa ligger i `BikeinsideCore` och täcks av enhetstester:

```sh
cd BikeinsideCore && swift test
```

CI (GitHub Actions) kör testerna på Linux och macOS och bygger appen i både Debug och Release för varje push.

## Integritet

All data sparas lokalt i `~/Library/Application Support/Pedly`. Det enda som skickas är din position när du cyklar online (inget sparas) och, om du själv kopplar det, uppladdning till intervals.icu.

> Projektet hette tidigare Bikeinside – kodmappar och Xcode-projekt behåller det interna namnet.

## Grafik och licenser

Djurgården runt, Österlen runt och Ystad och Ales stenar bygger på kartdata © OpenStreetMaps bidragsgivare
([ODbL](https://www.openstreetmap.org/copyright)) och höjddata från EU-DEM, framtagen med
Copernicus-data och information finansierad av Europeiska unionen. Bearbetas av `scripts/make_place.py`.

3D-modellerna för träd, buskar, stenar, blommor, stubbar, stockar och staket kommer från
[Kenney Nature Kit](https://kenney.nl/assets/nature-kit) (CC0, se `docs/KENNEY_LICENSE.txt`).
De konverteras med `scripts/convert_models.py` till `BikeinsideCore/Sources/BikeinsideCore/Resources/models.bin`
och färgas om till Pedlys palett i `ModelLibrary.swift`.

Cykeln och cyklisten byggs i Blender med skripten i `scripts/blender/` (`build_bike.py`, `build_rider.py`).
Cyklistens kropp bygger på [MakeHumans](https://github.com/makehumancommunity/makehuman) grundmodell, former och
skelett. De delarna är släppta som CC0 1.0. Ingen programkod från MakeHuman används i Pedly.
Kläder, hjälm, glasögon, skor och cykel är egna.
