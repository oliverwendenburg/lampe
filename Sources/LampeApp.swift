import SwiftUI
import AppKit

@main
struct LampeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @ObservedObject private var state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent().environmentObject(state)
        } label: {
            Image(systemName: state.status.isRunning ? "lamp.desk.fill" : "lamp.desk")
        }

        Window("Lampe", id: "main") {
            MainView().environmentObject(state)
        }
        .defaultLaunchBehavior(state.needsSetup || state.firstRun ? .presented : .suppressed)
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ n: Notification) {
        MainActor.assumeIsolated {
            let s = AppState.shared
            if s.config.startOnLaunch && !s.needsSetup { s.start() }
        }
    }

    func applicationWillTerminate(_ n: Notification) {
        MainActor.assumeIsolated { AppState.shared.server.stop(wait: true) }
    }
}

// MARK: - Menü in der Menüleiste

struct MenuContent: View {
    @EnvironmentObject var state: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        switch state.status {
        case .running: Text("Läuft auf \(state.config.baseURL.replacingOccurrences(of: "http://", with: ""))")
        case .stopped: Text("Gestoppt")
        case .failed: Text("Fehler – Details im Fenster")
        }
        Button(state.status.isRunning ? "Server stoppen" : "Server starten") { state.toggle() }
            .keyboardShortcut("s")
            .disabled(state.needsSetup)
        if state.status.isRunning {
            Button("Server neu laden") { state.reload() }
                .keyboardShortcut("r")
        }

        Divider()
        Button("Webroot im Browser öffnen") { state.open(folder: nil) }
            .disabled(!state.status.isRunning)
        if !state.sites.isEmpty {
            Section("Seiten") {
                ForEach(state.sites) { site in
                    Button("\(site.name)   ·   PHP \(site.effective)\(site.fallback ? " ⚠︎" : "")") { state.open(folder: site.name) }
                        .disabled(!state.status.isRunning)
                }
            }
        }

        Divider()
        Button("Webroot im Finder zeigen") {
            NSWorkspace.shared.open(URL(fileURLWithPath: state.config.webroot))
        }
        Button("Einstellungen …") {
            openWindow(id: "main")
            NSApp.activate()
        }
        .keyboardShortcut(",")
        Divider()
        Button("Lampe beenden") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}

// MARK: - Fenster

struct MainView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        Form {
            if state.needsSetup { setupSection }
            serverSection
            foldersSection
            componentsSection
            logsSection
        }
        .formStyle(.grouped)
        .frame(width: 600)
        .frame(minHeight: 500, idealHeight: 760)
        .onAppear {
            state.refreshComponents()
            state.refreshFolders()
        }
    }

    // MARK: Ersteinrichtung

    private var setupSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ersteinrichtung").font(.headline)
                Text(setupText).fixedSize(horizontal: false, vertical: true)
                if Brew.available {
                    Button(state.installing == nil ? "Jetzt per Homebrew installieren" : "Installiere …") {
                        state.installSetup()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(state.installing != nil)
                } else {
                    Text("Homebrew fehlt. Installation siehe [brew.sh](https://brew.sh), danach Lampe neu öffnen.")
                        .foregroundStyle(.red)
                }
            }
            .padding(.vertical, 4)
            if !state.installLog.isEmpty { installLogView }
        }
    }

    private var setupText: String {
        var missing: [String] = []
        if !state.httpdInstalled { missing.append("Apache (httpd)") }
        if !state.installedPHP.contains(PHPVersion(id: state.config.defaultPHP)) {
            missing.append("PHP \(state.config.defaultPHP)")
        }
        return "Es fehlen noch: \(missing.joined(separator: " und ")). Lampe installiert sie mit Homebrew (das kann einige Minuten dauern). Weitere PHP-Versionen lassen sich unten jederzeit nachinstallieren."
    }

    // MARK: Server

    private var serverSection: some View {
        Section("Server") {
            HStack {
                Circle()
                    .fill(statusColor)
                    .frame(width: 10, height: 10)
                Text(statusTitle)
                Spacer()
                if state.status.isRunning {
                    Button("Im Browser öffnen") { state.open(folder: nil) }
                }
                Button(state.status.isRunning ? "Stoppen" : "Starten") { state.toggle() }
                    .buttonStyle(.borderedProminent)
                    .disabled(state.needsSetup)
            }
            if case .failed(let msg) = state.status {
                Text(msg)
                    .font(.callout.monospaced())
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            LabeledContent("Webroot") {
                HStack {
                    Text(state.config.webroot.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Ändern …") { state.chooseWebroot() }
                }
            }
            TextField("Port", value: $state.config.port, format: .number.grouping(.never))
            Picker("Standard-PHP", selection: $state.config.defaultPHP) {
                ForEach(state.installedPHP) { v in Text("PHP \(v.id)").tag(v.id) }
                if !state.installedPHP.contains(PHPVersion(id: state.config.defaultPHP)) {
                    Text("PHP \(state.config.defaultPHP) (nicht installiert)").tag(state.config.defaultPHP)
                }
            }
            Toggle("Im lokalen Netzwerk erreichbar", isOn: $state.config.lanAccess)
            Toggle("Server beim Öffnen der App starten", isOn: $state.config.startOnLaunch)
            Toggle("Lampe beim Anmelden öffnen", isOn: Binding(
                get: { state.openAtLogin }, set: { state.openAtLogin = $0 }))
        }
    }

    private var statusColor: Color {
        switch state.status {
        case .running: .green
        case .stopped: .secondary
        case .failed: .red
        }
    }

    private var statusTitle: String {
        switch state.status {
        case .running: "Läuft auf \(state.config.baseURL)"
        case .stopped: "Gestoppt"
        case .failed: "Fehler"
        }
    }

    // MARK: Unterordner

    private var foldersSection: some View {
        Section {
            if state.sites.isEmpty {
                Text("Keine Unterordner im Webroot.").foregroundStyle(.secondary)
            }
            ForEach(state.sites) { site in
                SiteRow(site: site)
            }
        } header: {
            HStack {
                Text("PHP-Version je Unterordner")
                Spacer()
                Button {
                    state.refreshFolders()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Ordner neu einlesen")
            }
        } footer: {
            Text("„Automatisch“ übernimmt die Version aus einer Hetzner-Zeile (FcgidWrapper …php82…) in der .htaccess, sonst die Standard-Version. Änderungen gelten sofort, auch bei laufendem Server.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Komponenten

    private var componentsSection: some View {
        Section("Komponenten (Homebrew)") {
            componentRow("Apache", installed: state.httpdInstalled, detail: nil) { state.installApache() }
            ForEach(PHPVersion.known) { v in
                let isInstalled = state.installedPHP.contains(v)
                componentRow("PHP \(v.id)", installed: isInstalled,
                             detail: isInstalled ? "Port \(v.port)" : nil) {
                    state.install(php: v)
                } extra: {
                    if isInstalled {
                        Button("php.ini") {
                            NSWorkspace.shared.open(URL(fileURLWithPath: v.phpIni))
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            if !state.installLog.isEmpty && !state.needsSetup { installLogView }
        }
    }

    private func componentRow<Extra: View>(_ title: String, installed: Bool, detail: String?,
                                           install: @escaping () -> Void,
                                           @ViewBuilder extra: () -> Extra = { EmptyView() }) -> some View {
        HStack {
            Text(title)
            if let detail { Text(detail).foregroundStyle(.secondary).font(.callout) }
            Spacer()
            extra()
            if installed {
                Label("installiert", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .labelStyle(.titleAndIcon)
                    .font(.callout)
            } else if state.installing == title {
                ProgressView().controlSize(.small)
            } else {
                Button("Installieren", action: install)
                    .disabled(state.installing != nil || !Brew.available)
            }
        }
    }

    private var installLogView: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(state.installing.map { "Installiere \($0) …" } ?? "Homebrew-Ausgabe")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                if state.installing == nil {
                    Button("Ausblenden") { state.installLog = "" }
                        .buttonStyle(.borderless).font(.caption)
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    Text(state.installLog)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(height: 1).id("end")
                }
                .frame(height: 160)
                .onChange(of: state.installLog) { proxy.scrollTo("end") }
            }
        }
    }

    // MARK: Protokolle

    private var logsSection: some View {
        Section("Protokolle") {
            HStack {
                Button("Apache-Fehler") { state.openLog(ServerManager.apacheErrorLog) }
                Button("Zugriffe") { state.openLog(ServerManager.apacheAccessLog) }
                Menu("PHP-Fehler") {
                    ForEach(state.installedPHP) { v in
                        Button("PHP \(v.id)") { state.openLog(ServerManager.phpErrorLog(v.id)) }
                    }
                }
                .fixedSize()
                Spacer()
                Button("Ordner") { NSWorkspace.shared.open(Paths.support) }
            }
        }
    }
}

struct SiteRow: View {
    @EnvironmentObject var state: AppState
    let site: Site

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(site.name).lineLimit(1).truncationMode(.middle)
                if site.fallback {
                    HStack(spacing: 6) {
                        Text("PHP \(site.wanted) fehlt – nutzt vorerst \(site.effective)")
                            .foregroundStyle(.orange)
                        if state.installing == nil {
                            Button("Installieren") { state.install(php: PHPVersion(id: site.wanted)) }
                                .buttonStyle(.link)
                        } else if state.installing == "PHP \(site.wanted)" {
                            ProgressView().controlSize(.mini)
                        }
                    }
                    .font(.caption)
                } else if site.manual == nil, let d = site.detected {
                    Text("PHP \(d) laut .htaccess (Hetzner)")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Picker("", selection: Binding(
                get: { site.manual ?? "" },
                set: { state.setVersion($0, for: site.name) })) {
                Text(autoLabel).tag("")
                Divider()
                ForEach(state.installedPHP) { v in Text("PHP \(v.id)").tag(v.id) }
                if let v = site.manual, !state.installedPHP.contains(PHPVersion(id: v)) {
                    Text("PHP \(v) (nicht installiert)").tag(v)
                }
            }
            .labelsHidden()
            .frame(width: 190)
            Button {
                state.open(folder: site.name)
            } label: {
                Image(systemName: "safari")
            }
            .buttonStyle(.borderless)
            .help("Im Browser öffnen")
            .disabled(!state.status.isRunning)
        }
    }

    private var autoLabel: String {
        "Automatisch (\(site.detected ?? state.config.defaultPHP))"
    }
}
