import Foundation
import Darwin

struct ServerError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

/// Erzeugt die Konfiguration und steuert Apache und die PHP-FPM-Prozesse.
/// Alle Methoden werden auf dem Main-Thread aufgerufen.
final class ServerManager {
    private(set) var httpd: Process?
    private(set) var fpm: [String: Process] = [:]
    /// Meldet ein unerwartetes Ende eines Prozesses
    var onCrash: ((String) -> Void)?

    var isRunning: Bool { httpd?.isRunning == true }

    private var httpdConfFile: URL { Paths.conf.appendingPathComponent("httpd.conf") }
    private func fpmConfFile(_ v: String) -> URL { Paths.conf.appendingPathComponent("php-\(v)-fpm.conf") }
    private func fpmPidFile(_ v: String) -> URL { Paths.run.appendingPathComponent("php-\(v).pid") }
    private var httpdPidFile: URL { Paths.run.appendingPathComponent("httpd.pid") }
    static var apacheErrorLog: URL { Paths.logs.appendingPathComponent("apache-error.log") }
    static var apacheAccessLog: URL { Paths.logs.appendingPathComponent("apache-access.log") }
    static func phpErrorLog(_ v: String) -> URL { Paths.logs.appendingPathComponent("php-\(v)-error.log") }
    static func fpmLog(_ v: String) -> URL { Paths.logs.appendingPathComponent("php-\(v)-fpm.log") }

    // MARK: Start / Neu laden / Stopp

    func start(config: Config, sites: [Site]) throws {
        Paths.ensure()
        guard Brew.httpdInstalled else { throw ServerError("Apache (httpd) ist nicht installiert.") }
        guard FileManager.default.fileExists(atPath: config.webroot) else {
            throw ServerError("Der Webroot \(config.webroot) existiert nicht.")
        }
        let versions = try checkedVersions(config: config, sites: sites)

        killStale()
        if portInUse(config.port) {
            throw ServerError("Port \(config.port) ist belegt. Läuft noch MAMP oder ein anderer Server?")
        }
        for v in versions where portInUse(PHPVersion(id: v).port) {
            throw ServerError("Port \(PHPVersion(id: v).port) für PHP \(v) ist belegt (läuft z. B. „brew services“ für PHP?).")
        }

        try writeHttpdConf(config: config, sites: sites)
        try testHttpdConf()
        do {
            for v in versions.sorted() { try startFPM(v) }
            try launchHttpd()
        } catch {
            stop()
            throw error
        }

        // kurz warten, ob Apache stehen bleibt
        Thread.sleep(forTimeInterval: 0.4)
        if httpd?.isRunning != true {
            let msg = Self.tail(Self.apacheErrorLog)
            stop()
            throw ServerError("Apache startet nicht.\n" + msg)
        }
    }

    private func launchHttpd() throws {
        httpd = try launch(Brew.httpd, ["-f", httpdConfFile.path, "-DFOREGROUND"],
                           log: Self.apacheErrorLog) { [weak self] p in
            guard let self, self.httpd === p else { return }
            self.httpd = nil
            self.stopAllFPM()
            self.onCrash?("Apache wurde unerwartet beendet.\n" + Self.tail(Self.apacheErrorLog))
        }
    }

    /// Konfiguration neu schreiben, fehlende PHP-Versionen starten, unbenutzte beenden, Apache sanft neu starten
    func reload(config: Config, sites: [Site]) throws {
        guard let httpd, httpd.isRunning else { return }
        let versions = try checkedVersions(config: config, sites: sites)
        try writeHttpdConf(config: config, sites: sites)
        try testHttpdConf()
        for v in versions where fpm[v]?.isRunning != true {
            if portInUse(PHPVersion(id: v).port) {
                throw ServerError("Port \(PHPVersion(id: v).port) für PHP \(v) ist belegt.")
            }
            try startFPM(v)
        }
        for (v, p) in fpm where !versions.contains(v) {
            fpm[v] = nil
            p.terminate()
        }
        kill(httpd.processIdentifier, SIGUSR1)   // graceful restart
    }

    func stop(wait: Bool = false) {
        let procs = [httpd].compactMap { $0 } + Array(fpm.values)
        httpd = nil
        fpm = [:]
        for p in procs where p.isRunning { p.terminate() }
        if wait {
            let deadline = Date().addingTimeInterval(4)
            while procs.contains(where: { $0.isRunning }) && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
        }
    }

    private func stopAllFPM() {
        let procs = Array(fpm.values)
        fpm = [:]
        procs.forEach { $0.terminate() }
    }

    private func checkedVersions(config: Config, sites: [Site]) throws -> Set<String> {
        guard PHPVersion(id: config.defaultPHP).installed else {
            throw ServerError("Die Standard-Version PHP \(config.defaultPHP) ist nicht installiert.")
        }
        return Set(sites.map(\.effective)).union([config.defaultPHP])
    }

    private func startFPM(_ v: String) throws {
        let version = PHPVersion(id: v)
        guard let bin = version.fpm else { throw ServerError("PHP \(v) ist nicht installiert.") }
        try writeFPMConf(version)
        fpm[v] = try launch(bin, ["-F", "-y", fpmConfFile(v).path], log: Self.fpmLog(v)) { [weak self] p in
            guard let self, self.fpm[v] === p else { return }
            self.fpm[v] = nil
            self.onCrash?("PHP \(v) (FPM) wurde unerwartet beendet.\n" + Self.tail(Self.fpmLog(v)))
        }
    }

    // MARK: Konfiguration

    private func writeHttpdConf(config: Config, sites: [Site]) throws {
        let root = config.webroot.hasSuffix("/") ? String(config.webroot.dropLast()) : config.webroot
        let modules = ["mpm_event", "unixd", "authn_core", "authn_file", "authz_core", "authz_host",
                       "authz_user", "auth_basic", "access_compat", "dir", "mime", "log_config",
                       "rewrite", "proxy", "proxy_fcgi", "alias", "setenvif", "headers", "expires",
                       "filter", "deflate", "autoindex", "env", "negotiation", "include"]
        let listen = config.lanAccess
            ? "Listen \(config.port)"
            : "Listen 127.0.0.1:\(config.port)\nListen [::1]:\(config.port)"

        // ignoriert Hoster-Befehle wie FcgidWrapper (Hetzner) in .htaccess-Dateien
        let compat = Bundle.main.path(forResource: "mod_lampe_compat", ofType: "so")
            .map { "LoadModule lampe_compat_module \"\($0)\"" } ?? ""

        func handler(_ v: String) -> String {
            """
              <FilesMatch "\\.(php|phtml)$">
                <If "-f %{REQUEST_FILENAME}">
                  SetHandler "proxy:fcgi://127.0.0.1:\(PHPVersion(id: v).port)"
                </If>
              </FilesMatch>
            """
        }

        var s = """
        # Von Lampe erzeugt – Änderungen werden überschrieben.
        ServerRoot "\(Brew.prefix)/opt/httpd"
        \(listen)
        ServerName localhost
        PidFile "\(httpdPidFile.path)"

        \(modules.map { "LoadModule \($0)_module \"\(Brew.httpdModules)/mod_\($0).so\"" }.joined(separator: "\n"))
        \(compat)

        StartServers 1
        ServerLimit 4
        ThreadsPerChild 25
        MinSpareThreads 5
        MaxSpareThreads 50
        MaxRequestWorkers 100
        Timeout 300
        ProxyTimeout 300

        TypesConfig "\(Brew.mimeTypes)"
        AddType application/javascript .mjs
        ErrorLog "\(Self.apacheErrorLog.path)"
        LogLevel warn
        LogFormat "%h %t \\"%r\\" %>s %b %D" lampe
        CustomLog "\(Self.apacheAccessLog.path)" lampe
        ServerSignature Off

        DocumentRoot "\(root)"
        DirectoryIndex index.php index.html index.htm

        <Directory />
          AllowOverride None
          Require all denied
        </Directory>

        <Files ".ht*">
          Require all denied
        </Files>

        # Standard: PHP \(config.defaultPHP)
        <Directory "\(root)">
          Options Indexes FollowSymLinks
          AllowOverride All
          Require all granted
          CGIPassAuth On
        \(handler(config.defaultPHP))
        </Directory>

        """
        for site in sites where site.effective != config.defaultPHP {
            let v = site.effective
            s += """

            # \(site.name): PHP \(v)
            <Directory "\(root)/\(site.name.replacingOccurrences(of: "\"", with: "\\\""))">
            \(handler(v))
            </Directory>

            """
        }
        try s.write(to: httpdConfFile, atomically: true, encoding: .utf8)
    }

    private func writeFPMConf(_ v: PHPVersion) throws {
        let s = """
        ; Von Lampe erzeugt – Änderungen werden überschrieben.
        [global]
        pid = "\(fpmPidFile(v.id).path)"
        error_log = "\(Self.fpmLog(v.id).path)"
        daemonize = no

        [www]
        listen = 127.0.0.1:\(v.port)
        listen.allowed_clients = 127.0.0.1
        pm = ondemand
        pm.max_children = 10
        pm.process_idle_timeout = 60s
        catch_workers_output = yes
        php_flag[display_errors] = on
        php_admin_flag[log_errors] = on
        php_admin_value[error_log] = "\(Self.phpErrorLog(v.id).path)"

        """
        try s.write(to: fpmConfFile(v.id), atomically: true, encoding: .utf8)
    }

    private func testHttpdConf() throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: Brew.httpd)
        p.arguments = ["-t", "-f", httpdConfFile.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        try p.run()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            throw ServerError("Fehler in der Apache-Konfiguration:\n" + out)
        }
    }

    // MARK: Prozesse

    private func launch(_ path: String, _ args: [String], log: URL,
                        onExit: @escaping (Process) -> Void) throws -> Process {
        if !FileManager.default.fileExists(atPath: log.path) {
            FileManager.default.createFile(atPath: log.path, contents: nil)
        }
        let h = try FileHandle(forWritingTo: log)
        h.seekToEndOfFile()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = h
        p.standardError = h
        p.terminationHandler = { proc in DispatchQueue.main.async { onExit(proc) } }
        try p.run()
        return p
    }

    /// Beendet Reste eines früheren Laufs (z. B. nach einem Absturz der App)
    func killStale() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Paths.run, includingPropertiesForKeys: nil)) ?? []
        var killed: [pid_t] = []
        for f in files where f.pathExtension == "pid" {
            defer { try? FileManager.default.removeItem(at: f) }
            guard let txt = try? String(contentsOf: f, encoding: .utf8),
                  let pid = pid_t(txt.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 1,
                  kill(pid, 0) == 0 else { continue }
            let name = Self.processName(pid)
            guard name.contains("httpd") || name.contains("php-fpm") else { continue }
            if httpd?.processIdentifier == pid || fpm.values.contains(where: { $0.processIdentifier == pid }) { continue }
            kill(pid, SIGTERM)
            killed.append(pid)
        }
        let deadline = Date().addingTimeInterval(3)
        while killed.contains(where: { kill($0, 0) == 0 }) && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    private static func processName(_ pid: pid_t) -> String {
        var buf = [CChar](repeating: 0, count: 4096)
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        return n > 0 ? String(cString: buf) : ""
    }

    /// true, wenn auf 127.0.0.1:port schon jemand lauscht
    func portInUse(_ port: Int) -> Bool {
        let s = socket(AF_INET, SOCK_STREAM, 0)
        guard s >= 0 else { return false }
        defer { close(s) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(UInt16(port)).bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        let r = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return r == 0
    }

    static func tail(_ url: URL, lines: Int = 8) -> String {
        guard let txt = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return txt.split(separator: "\n", omittingEmptySubsequences: true).suffix(lines).joined(separator: "\n")
    }
}
