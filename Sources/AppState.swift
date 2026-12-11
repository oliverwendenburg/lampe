import AppKit
import ServiceManagement

enum ServerStatus: Equatable {
    case stopped
    case running
    case failed(String)

    var isRunning: Bool { self == .running }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var config: Config {
        didSet {
            guard config != oldValue else { return }
            config.save()
            refreshFolders()
            if status.isRunning { reload() }
        }
    }
    @Published private(set) var sites: [Site] = []
    @Published private(set) var status: ServerStatus = .stopped
    @Published private(set) var installedPHP: [PHPVersion] = []
    @Published private(set) var httpdInstalled = false
    @Published private(set) var installing: String?
    @Published var installLog = ""

    let server = ServerManager()
    let firstRun: Bool

    private init() {
        Paths.ensure()
        if let c = Config.load() {
            config = c
            firstRun = false
        } else {
            var c = Config()
            // Standard: die neueste schon installierte Version
            if let newest = PHPVersion.known.first(where: { $0.installed }) { c.defaultPHP = newest.id }
            config = c
            firstRun = true
            c.save()
        }
        refreshComponents()
        refreshFolders()
        server.onCrash = { [weak self] msg in
            self?.status = .failed(msg)
        }
    }

    var needsSetup: Bool {
        !httpdInstalled || !installedPHP.contains(PHPVersion(id: config.defaultPHP))
    }

    func refreshComponents() {
        httpdInstalled = Brew.httpdInstalled
        installedPHP = PHPVersion.known.filter { $0.installed }
    }

    func refreshFolders() {
        let s = loadSites(config: config, installed: Set(installedPHP.map(\.id)))
        if s != sites { sites = s }
    }

    // MARK: Server

    func start() {
        refreshFolders()
        do {
            try server.start(config: config, sites: sites)
            status = .running
        } catch {
            status = .failed(error.localizedDescription)
        }
    }

    func stop() {
        server.stop(wait: true)
        status = .stopped
    }

    func toggle() { status.isRunning ? stop() : start() }

    func reload() {
        refreshFolders()
        do {
            try server.reload(config: config, sites: sites)
        } catch {
            server.stop(wait: true)
            status = .failed(error.localizedDescription)
        }
    }

    // MARK: Ordner

    func setVersion(_ v: String?, for folder: String) {
        config.sites[folder] = (v?.isEmpty ?? true) ? nil : v
    }

    func open(folder: String?) {
        let url = folder.flatMap { config.url(for: $0) } ?? URL(string: config.baseURL + "/")!
        NSWorkspace.shared.open(url)
    }

    func chooseWebroot() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: config.webroot)
        panel.prompt = "Als Webroot wählen"
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url {
            config.webroot = url.path
        }
    }

    // MARK: Installation per Homebrew

    func installSetup() {
        var formulas: [String] = []
        if !httpdInstalled { formulas.append("httpd") }
        let v = PHPVersion(id: config.defaultPHP)
        if !v.installed { formulas.append(v.formula) }
        install(formulas, label: "Ersteinrichtung") { [weak self] ok in
            guard let self, ok, !self.needsSetup, !self.status.isRunning else { return }
            self.start()
        }
    }

    func install(php v: PHPVersion) {
        install([v.formula], label: "PHP \(v.id)") { [weak self] ok in
            // läuft der Server und wartet ein Ordner auf diese Version, gleich übernehmen
            if ok, let self, self.status.isRunning { self.reload() }
        }
    }

    func installApache() {
        install(["httpd"], label: "Apache") { _ in }
    }

    private func install(_ formulas: [String], label: String, done: @escaping (Bool) -> Void) {
        guard installing == nil, !formulas.isEmpty else { return }
        guard Brew.available else {
            installLog = "Homebrew wurde nicht gefunden. Installation siehe https://brew.sh\n"
            return
        }
        installing = label
        installLog = "$ brew install \(formulas.joined(separator: " "))\n"

        let p = Process()
        p.executableURL = URL(fileURLWithPath: Brew.brew)
        p.arguments = ["install"] + formulas
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(Brew.prefix)/bin:\(Brew.prefix)/sbin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["HOMEBREW_NO_COLOR"] = "1"
        env["NONINTERACTIVE"] = "1"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        pipe.fileHandleForReading.readabilityHandler = { h in
            let data = h.availableData
            guard !data.isEmpty else { h.readabilityHandler = nil; return }
            let text = String(decoding: data, as: UTF8.self)
            DispatchQueue.main.async { self.installLog += text }
        }
        p.terminationHandler = { proc in
            DispatchQueue.main.async {
                let ok = proc.terminationStatus == 0
                self.installLog += ok ? "\n✓ Fertig.\n" : "\n✗ Fehlgeschlagen (Status \(proc.terminationStatus)).\n"
                self.installing = nil
                self.refreshComponents()
                self.refreshFolders()
                done(ok)
            }
        }
        do {
            try p.run()
        } catch {
            installing = nil
            installLog += "Konnte brew nicht starten: \(error.localizedDescription)\n"
        }
    }

    // MARK: Anmeldeobjekt

    var openAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                NSSound.beep()
            }
            objectWillChange.send()
        }
    }

    // MARK: Protokolle

    func openLog(_ url: URL) {
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let console = URL(fileURLWithPath: "/System/Applications/Utilities/Console.app")
        NSWorkspace.shared.open([url], withApplicationAt: console, configuration: NSWorkspace.OpenConfiguration())
    }
}
