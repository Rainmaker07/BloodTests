import SwiftUI
import WidgetKit

@main
struct VialogApp: App {
    @State private var store = Store()
    @State private var lock = AppLock()

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if Demo.screen != nil {
                Demo.Screen().environment(Demo.store).environment(lock).tint(.brand)
            } else {
                root
            }
            #else
            root
            #endif
        }
    }

    private var root: some View {
        RootView()
            .environment(store)
            .environment(lock)
            .tint(.brand)
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(AppLock.self) private var lock
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let error = store.loadError {
                LoadErrorView(message: error)
            } else if store.data.profiles.isEmpty {
                WelcomeView()
            } else if lock.hasUnlocked {
                MainTabs()
            } else {
                LockedView()
            }
        }
        .onChange(of: phase, initial: true) { _, new in
            switch new {
            case .background: lock.didEnterBackground()
            case .active:
                if store.loadError != nil { store.load() }
                lock.didBecomeActive()
                if store.loadError == nil { sync(store.data) }
            default: break
            }
        }
        .onOpenURL { url in
            do {
                TopWindow.sheet(ReceivePersonView(file: try IncomingFile(url: url)).environment(store))
            } catch {
                TopWindow.alert("The file could not be opened", error.localizedDescription)
            }
        }
        .onChange(of: store.data.intakes) { sync(store.data) }
        .onChange(of: store.data.reminders) { sync(store.data) }
        .onChange(of: store.saveError) { _, error in
            guard let error else { return }
            store.saveError = nil
            TopWindow.alert("Not saved", error)
        }
    }

    /// Keeps the daily notifications and the widget in line with the data.
    private func sync(_ data: AppData) {
        let snapshot = data.widgetSnapshot(on: .now)
        if snapshot != WidgetSnapshot.load() {
            snapshot.save()
            WidgetCenter.shared.reloadAllTimelines()
        }
        Task { await Reminders.syncDaily(data.intakes ?? []) }
    }
}

struct LockedView: View {
    @Environment(AppLock.self) private var lock
    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 20) {
                Image(systemName: "drop.fill").font(.system(size: 64)).foregroundStyle(Color.brand)
                if lock.isLocked {
                    Button("Unlock") { Task { await lock.unlock() } }.buttonStyle(.glassProminent).controlSize(.large)
                }
            }
        }
    }
}

struct LoadErrorView: View {
    @Environment(Store.self) private var store
    let message: String
    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 20) {
                ContentUnavailableView("Your results could not be opened", systemImage: "exclamationmark.triangle",
                                       description: Text("Nothing was changed or deleted. \(message)"))
                Button("Try again") { store.load() }.buttonStyle(.glassProminent)
            }
        }
    }
}

struct WelcomeView: View {
    @State private var isAdding = false
    @State private var receives = false
    @State private var restores = false
    @State private var incoming: IncomingFile?
    var body: some View {
        ZStack {
            AppBackground()
            // Scrolls with large text or on a small phone.
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(systemName: "drop.fill").font(.system(size: 72)).foregroundStyle(Color.brand)
                    Text("Vialog").font(.system(size: 52, weight: .bold))
                    Text("Keep your blood tests in one place, see what is in range, and follow each marker over time.").font(.title3)
                    Text("Vialog explains values. It does not diagnose. Talk to a doctor about results that worry you.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    LockToggle().card()
                    Button { isAdding = true } label: { Text("Create your profile").frame(maxWidth: .infinity) }
                        .buttonStyle(.glassProminent).controlSize(.extraLarge).padding(.top, 12)
                    Button { receives = true } label: { Text("Open a shared person").frame(maxWidth: .infinity) }.buttonStyle(.glass).controlSize(.large)
                    Button { restores = true } label: { Text("Restore a backup").frame(maxWidth: .infinity) }.buttonStyle(.glass).controlSize(.large)
                }
                .padding(24)
            }
            .defaultScrollAnchor(.bottom)
        }
        .sheet(isPresented: $isAdding) { ProfileEditor(profile: nil) }
        .sheet(item: $incoming) { ReceivePersonView(file: $0) }
        .sheet(isPresented: $restores) { NavigationStack { BackupView(canCreate: false) } }
        .fileImporter(isPresented: $receives, allowedContentTypes: [.data]) { result in
            do { incoming = try IncomingFile(url: result.get()) } catch { TopWindow.alert("The file could not be opened", error.localizedDescription) }
        }
    }
}

enum AppTab: Hashable { case home, tests, markers, intakes, add }

struct MainTabs: View {
    @Environment(Store.self) private var store
    @State private var tab: AppTab
    @State private var isAdding = false
    @State private var addsIntake = false

    init(tab: AppTab = .home) { _tab = State(initialValue: tab) }

    var body: some View {
        // Starts every tab afresh for another person, so nobody sees a page of the one before.
        let person = store.profile?.id
        TabView(selection: $tab) {
            Tab("Home", systemImage: "drop.fill", value: AppTab.home) { NavigationStack { HomeView() }.id(person) }
            Tab("Tests", systemImage: "calendar", value: AppTab.tests) { NavigationStack { TestsView() }.id(person) }
            Tab("Markers", systemImage: "chart.xyaxis.line", value: AppTab.markers) { NavigationStack { MarkersView(system: nil) }.id(person) }
            Tab("Supplements", systemImage: "pills.fill", value: AppTab.intakes) { NavigationStack { IntakesView() }.id(person) }
            // The search role gives the separate round button beside the tab bar.
            Tab("Add", systemImage: "plus", value: AppTab.add, role: .search) { AppBackground() }
        }
        .onChange(of: tab) { old, new in
            if new == .add {
                tab = old
                // Adds what the open tab is about.
                if old == .intakes { addsIntake = true } else { isAdding = true }
            }
        }
        .sheet(isPresented: $isAdding) { TestEditor(test: nil) }
        .sheet(isPresented: $addsIntake) { IntakeEditor(intake: nil) }
    }
}
