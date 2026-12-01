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
                .tint(Theme.accent)
                .toggleStyle(RowToggleStyle())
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
    @State private var showSplash = !Motion.isScreenshotRun

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            Group {
                switch model.screen {
                case .home:
                    HomeView()
                        .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.97)),
                                                removal: .opacity.combined(with: .scale(scale: 1.02))))
                case .ride(let controller):
                    RideView(controller: controller)
                        // a new identity per ride, so a view leaving mid-transition is never
                        // revived with the previous ride's 3D world inside it
                        .id(ObjectIdentifier(controller))
                        .transition(.opacity)
                case .summary(let record, let isNew, let update):
                    SummaryView(record: record, isNew: isNew, update: update)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 40)),
                                                removal: .opacity))
                }
            }
            // The app underneath settles into place as the splash lifts away.
            .scaleEffect(showSplash ? 0.96 : 1)
            .opacity(showSplash ? 0 : 1)

            if showSplash {
                LaunchSplash {
                    withAnimation(Motion.gentle) { showSplash = false }
                }
                .transition(.opacity.combined(with: .scale(scale: 1.08)))
                .zIndex(1)
            }
        }
        .animation(Motion.gentle, value: screenKey)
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
            get: { !model.hasCompletedOnboarding && !showSplash },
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
