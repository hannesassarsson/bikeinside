import BikeinsideCore
import SwiftUI

struct ProfileView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 22) {
            Text("Profil & inställningar").font(.system(size: 30, weight: .heavy, design: .rounded))
            AccountCard()
            UpdatesCard()

            Card {
                VStack(alignment: .leading, spacing: 14) {
                    SectionTitle("Utrustning")
                    ScrollView(.horizontal, showsIndicators: false) { KitEditor() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(alignment: .top, spacing: 16) {
                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle("Cyklist")
                        LabeledField("Namn") {
                            TextField("Namn", text: $model.profile.name).textFieldStyle(.roundedBorder).frame(width: 200)
                        }
                        NumberField(label: "Vikt", value: $model.profile.weightKg, unit: "kg", range: 30...200, step: 0.5)
                        NumberField(label: "Längd", value: $model.profile.heightCm, unit: "cm", range: 120...230, step: 1)
                        NumberField(label: "FTP", value: $model.profile.ftp, unit: "W", range: 50...600, step: 1)
                        NumberField(label: "Cykelns vikt", value: $model.profile.bikeWeightKg, unit: "kg", range: 4...30, step: 0.1)
                        LabeledField("Maxpuls") {
                            TextField("valfritt", value: $model.profile.maxHeartRate, format: .number)
                                .textFieldStyle(.roundedBorder).frame(width: 80)
                            Text("bpm").foregroundStyle(Theme.textSecondary)
                        }
                        Text("Vet du inte din FTP? Kör FTP-ramptestet under Träningspass.")
                            .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Card {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionTitle("Åkning")
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle("ERG-läge i träningspass", isOn: $model.settings.ergEnabled)
                            Text("I fri cykling slår du på ERG med E och låser wattalet du håller med L, eller med knapparna nere till vänster under turen.")
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        }
                        Toggle("ERG-skydd (mjukstart och sänkt effekt vid låg kadens)", isOn: $model.settings.ergProtection)
                        VStack(alignment: .leading, spacing: 4) {
                            Picker("Antal växlar", selection: $model.settings.gearCount) {
                                ForEach(RideEngine.allowedGearCounts, id: \.self) { Text("\($0)").tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 280)
                            Text("Samma spann från lättast till tyngst – färre växlar ger ett större, tydligare steg per växling. Gäller från nästa tur.")
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        }
                        Toggle("Autopaus när du slutar trampa", isOn: $model.settings.autoPause)
                        Toggle("Visa namn ovanför medcyklister", isOn: $model.settings.showRiderNames)
                        Picker("Grafik", selection: $model.settings.graphicsQuality) {
                            Text("Låg (snabbast)").tag(WorldQuality.low)
                            Text("Medel").tag(WorldQuality.medium)
                            Text("Hög").tag(WorldQuality.high)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 320)
                        Toggle("Släpp ERG på spurtsegment i pass (så du kan tävla)", isOn: $model.settings.releaseErgOnSprints)
                            .help("Korta sprintintervall (över 125 % FTP) släpps alltid ur ERG – en trainer hinner inte följa en sprint.")
                        Toggle("Anpassa grafiken automatiskt efter bildfrekvensen", isOn: $model.settings.autoQuality)
                            .help("Sänker grafiken efter en åkning med låg bildfrekvens och höjer den igen när datorn klarar mer.")
                        if let note = model.qualityNote {
                            Label(note, systemImage: "wand.and.stars").font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                        }
                        Toggle("Röstcoach (pausad tills vidare – coachen visas som text)", isOn: CoachAudio.speechPaused ? .constant(false) : $model.settings.voiceCoach)
                            .disabled(CoachAudio.speechPaused)
                        Picker("Coachen pratar", selection: $model.settings.coachChattiness) {
                            ForEach(RideCoach.Chattiness.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .help("Hur ofta coachen kommenterar kadens, växlar, backar, spurter, mål och annat under åkningen.")
                        Toggle("Ljudeffekter och vindljud", isOn: $model.settings.soundEffects)
                        Toggle("Ta bilder automatiskt under åkningen (sparas i Bilder → Pedly)", isOn: $model.settings.ridePhotos)
                        Toggle("Tävla mot spöket (ditt snabbaste varv)", isOn: $model.settings.ghostEnabled)
                        Picker("Standardkamera", selection: $model.settings.cameraMode) {
                            ForEach(CameraMode.allCases) { Text($0.title).tag($0) }
                        }
                        .frame(width: 280)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Trainerkänsla")
                                Slider(value: $model.settings.trainerDifficulty, in: 0...1, step: 0.05)
                                Text("\(Int(model.settings.trainerDifficulty * 100)) %").monospacedDigit().frame(width: 44)
                            }
                            Text("Andel av backens lutning som trainern återger. 100 % = som på riktigt. Påverkar inte farten i spelet.")
                                .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            Card {
                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle("Visning under turen")
                    Text("Välj vilka siffror och paneler som syns medan du cyklar. Går också att ändra under turen med reglage-knappen uppe till höger.")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                    HUDSettingsForm()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Card {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionTitle("Dina zoner")
                        Spacer()
                        Button { model.startFTPTest(WorkoutLibrary.hillTest) } label: { Label("Gör FTP-test", systemImage: "stopwatch") }
                            .buttonStyle(SecondaryButtonStyle())
                    }
                    AutoZonesRow()
                    HStack(spacing: 8) {
                        ForEach(PowerZone.allCases, id: \.self) { z in
                            let bounds = zoneBounds(z)
                            VStack(alignment: .leading, spacing: 4) {
                                Capsule().fill(Theme.zoneColor(z)).frame(height: 6)
                                Text("Z\(z.rawValue) \(z.name)").font(.system(size: 11, weight: .bold))
                                Text(bounds).font(.system(size: 11)).foregroundStyle(Theme.textSecondary).monospacedDigit()
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
            GarminCard()
            IntervalsCard()
            CollectionBook(progression: model.progression)
            AchievementsGrid(progression: model.progression)
        }
    }

    private func zoneBounds(_ z: PowerZone) -> String {
        let b = z.watts(ftp: model.profile.ftp)
        return b.to.map { "\(b.from)–\($0) W" } ?? "\(b.from)+ W"
    }
}

private struct LabeledField<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content
    init(_ label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        HStack {
            Text(label).frame(width: 110, alignment: .leading)
            content
        }
    }
}

private struct NumberField: View {
    let label: String
    @Binding var value: Double
    let unit: String
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        LabeledField(label) {
            TextField(label, value: $value, format: .number.precision(.fractionLength(0...1)))
                .textFieldStyle(.roundedBorder)
                .frame(width: 80)
                .multilineTextAlignment(.trailing)
            Stepper("", value: $value, in: range, step: step).labelsHidden()
            Text(unit).foregroundStyle(Theme.textSecondary)
        }
    }
}

/// Things spotted along the road. What hasn't been found yet shows a hint.
struct CollectionBook: View {
    let progression: Progression

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle("Samlarbok")
                    Spacer()
                    Text("\(Sighting.allCases.filter { progression.sightings[$0.rawValue] != nil }.count) av \(Sighting.allCases.count)")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(Sighting.allCases) { s in
                        let found = progression.sightings[s.rawValue]
                        HStack(spacing: 10) {
                            Image(systemName: found == nil ? "questionmark" : s.symbol)
                                .font(.system(size: 18))
                                .foregroundStyle(found == nil ? Theme.textSecondary : Theme.accent)
                                .frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).font(.system(size: 13, weight: .bold))
                                Text(found.map { "Sågs första gången \($0.formatted(date: .abbreviated, time: .omitted))" } ?? s.hint)
                                    .font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(Color.white.opacity(found == nil ? 0.03 : 0.08), in: RoundedRectangle(cornerRadius: 10))
                        .opacity(found == nil ? 0.6 : 1)
                    }
                }
            }
        }
    }
}

struct AchievementsGrid: View {
    let progression: Progression

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionTitle("Utmärkelser")
                    Spacer()
                    Text("\(progression.achievements.count) av \(Achievement.all.count)")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 10)], spacing: 10) {
                    ForEach(Achievement.all) { a in
                        let earned = progression.achievements.contains(a.id)
                        HStack(spacing: 10) {
                            Image(systemName: a.symbol)
                                .font(.system(size: 18))
                                .foregroundStyle(earned ? Theme.warn : Theme.textSecondary)
                                .frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.title).font(.system(size: 13, weight: .bold))
                                Text(a.detail).font(.system(size: 11)).foregroundStyle(Theme.textSecondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(Color.white.opacity(earned ? 0.08 : 0.03), in: RoundedRectangle(cornerRadius: 10))
                        .opacity(earned ? 1 : 0.55)
                    }
                }
                HStack(spacing: 24) {
                    StatTile(title: "Totalt", value: Format.km(progression.totalDistance, decimals: 0), unit: "km")
                    StatTile(title: "Höjdmeter", value: "\(Int(progression.totalAscent))", unit: "m")
                    StatTile(title: "Pass", value: "\(progression.workouts)")
                    StatTile(title: "Nivå", value: "\(progression.level)", unit: "\(progression.xp) XP")
                }
            }
        }
    }
}

/// Automatic upload to intervals.icu (free); from there it can be sent on to Strava.
struct IntervalsCard: View {
    @Environment(AppModel.self) private var model
    @State private var keyInput = ""

    var body: some View {
        @Bindable var model = model
        Card {
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle("intervals.icu (gratis)")
                Text("Skapa ett gratis konto på intervals.icu, gå till Settings → Developer Settings och kopiera din API-nyckel. Nyckeln sparas i macOS-nyckelringen. Pass du planerar i intervals.icu-kalendern dyker upp som \"Dagens pass\" på startsidan.")
                    .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                if model.intervalsKey == nil {
                    HStack {
                        SecureField("API-nyckel", text: $keyInput).textFieldStyle(.roundedBorder).frame(width: 320)
                        Button("Spara") { model.setIntervalsKey(keyInput); keyInput = "" }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } else {
                    HStack {
                        Label("Kopplad", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.good)
                        Spacer()
                        Button("Ta bort nyckel") { model.setIntervalsKey(nil) }.buttonStyle(SecondaryButtonStyle())
                    }
                    Toggle("Ladda upp automatiskt efter varje åkning", isOn: $model.settings.intervalsAutoUpload)
                }
            }
        }
    }
}
