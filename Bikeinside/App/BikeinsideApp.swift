import SwiftUI

@main
struct BikeinsideApp: App {
    @State private var model: AppModel

    init() {
        Self.migrateDefaultsFromBikeinside()
        _model = State(initialValue: AppModel())
    }

    /// Copies settings from the old bundle id (se.bikeinside.app) the first time Pedly starts.
    private static func migrateDefaultsFromBikeinside() {
        let d = UserDefaults.standard
        guard !d.bool(forKey: "migratedFromBikeinside") else { return }
        if let old = UserDefaults(suiteName: "se.bikeinside.app")?.dictionaryRepresentation() {
            for key in ["onboarded", "savedDevices", "multiplayerId", "planId", "planStart", "checkIn"] {
                if d.object(forKey: key) == nil, let v = old[key] { d.set(v, forKey: key) }
            }
        }
        d.set(true, forKey: "migratedFromBikeinside")
    }

    var body: some Scene {
        WindowGroup("Pedly") {
            RootView()
                .environment(model)
                .frame(minWidth: 1100, minHeight: 700)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Cykling") {
                Button("Starta åkning") { model.startRide() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(model.isRiding)
                Button("Pausa / fortsätt") {
                    if case .ride(let c) = model.screen { c.togglePause() }
                }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(!model.isRiding)
                Button("Avsluta åkning") {
                    if case .ride(let c) = model.screen { c.requestEnd() }
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!model.isRiding)
                Divider()
                Button("Sök efter enheter") { model.bluetooth.startScan() }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch model.screen {
            case .home:
                HomeView()
                    .transition(.opacity)
            case .ride(let controller):
                RideView(controller: controller)
                    .transition(.opacity)
            case .summary(let record, let isNew, let update):
                SummaryView(record: record, isNew: isNew, update: update)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: screenKey)
        .task {
            model.refreshHealth()
            model.checkForUpdate()
            ScreenshotDirector.startIfRequested(model: model)
        }
        .alert("Återställ åkning?", isPresented: Binding(
            get: { model.recoverableRide != nil && model.hasCompletedOnboarding && !model.isRiding },
            set: { if !$0 && model.recoverableRide != nil { model.recoverRide(save: false) } })
        ) {
            Button("Spara i historiken") { model.recoverRide(save: true) }
            Button("Släng", role: .destructive) { model.recoverRide(save: false) }
        } message: {
            if let r = model.recoverableRide {
                Text("Appen avslutades mitt i en åkning på \(r.routeName) (\(Format.duration(Double(r.stats.duration))), \(Format.km(r.stats.distance)) km). Vill du spara den?")
            }
        }
        .sheet(isPresented: Binding(
            get: { !model.hasCompletedOnboarding },
            set: { if !$0 { model.hasCompletedOnboarding = true } })
        ) {
            OnboardingView()
        }
    }

    private var screenKey: Int {
        switch model.screen {
        case .home: return 0
        case .ride: return 1
        case .summary: return 2
        }
    }
}
