import Foundation

// MARK: - Pfade

enum Paths {
    static let support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Lampe")
    static var configFile: URL { support.appendingPathComponent("config.json") }
    static var conf: URL { support.appendingPathComponent("conf") }
    static var run: URL { support.appendingPathComponent("run") }
    static var logs: URL { support.appendingPathComponent("logs") }

    static func ensure() {
        for dir in [support, conf, run, logs] {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
}

// MARK: - Homebrew

enum Brew {
    /// /opt/homebrew (Apple Silicon) oder /usr/local (Intel)
    static let prefix: String = FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/brew")
        ? "/opt/homebrew" : "/usr/local"
    static var brew: String { prefix + "/bin/brew" }
    static var available: Bool { FileManager.default.isExecutableFile(atPath: brew) }

    static var httpd: String { prefix + "/opt/httpd/bin/httpd" }
    static var httpdModules: String { prefix + "/opt/httpd/lib/httpd/modules" }
    static var httpdInstalled: Bool { FileManager.default.isExecutableFile(atPath: httpd) }
    static var mimeTypes: String { prefix + "/etc/httpd/mime.types" }
}

// MARK: - PHP-Versionen

struct PHPVersion: Identifiable, Hashable, Comparable {
    let id: String   // z. B. "8.4"

    /// Alle Versionen, die das Tap shivammathur/php anbietet (neueste zuerst)
    static let known: [PHPVersion] = ["8.5", "8.4", "8.3", "8.2", "8.1", "8.0",
                                      "7.4", "7.3", "7.2", "7.1", "7.0", "5.6"].map(PHPVersion.init)

    var formula: String { "shivammathur/php/php@\(id)" }

    /// Fester FastCGI-Port je Version: 8.4 → 9084, 7.3 → 9073
    var port: Int {
        let p = id.split(separator: ".").compactMap { Int($0) }
        return 9000 + p[0] * 10 + (p.count > 1 ? p[1] : 0)
    }

    /// Installationsort, falls installiert (php@X.Y oder das unversionierte „php“ in passender Version)
    var prefix: String? {
        let fm = FileManager.default
        let versioned = "\(Brew.prefix)/opt/php@\(id)"
        if fm.isExecutableFile(atPath: versioned + "/sbin/php-fpm") { return versioned }
        let plain = "\(Brew.prefix)/opt/php"
        if fm.isExecutableFile(atPath: plain + "/sbin/php-fpm"),
           let dest = try? fm.destinationOfSymbolicLink(atPath: plain),
           (dest as NSString).lastPathComponent.hasPrefix(id + ".") {
            return plain
        }
        return nil
    }
    var installed: Bool { prefix != nil }
    var fpm: String? { prefix.map { $0 + "/sbin/php-fpm" } }
    var phpIni: String { "\(Brew.prefix)/etc/php/\(id)/php.ini" }

    static func < (a: PHPVersion, b: PHPVersion) -> Bool { a.port < b.port }
}

// MARK: - Einstellungen

struct Config: Codable, Equatable {
    var webroot: String = NSHomeDirectory() + "/Sites"
    var port: Int = 8888
    var defaultPHP: String = "8.4"
    /// Unterordner → PHP-Version (fehlt ein Eintrag, gilt defaultPHP)
    var sites: [String: String] = [:]
    var lanAccess: Bool = false
    var startOnLaunch: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config()
        webroot = try c.decodeIfPresent(String.self, forKey: .webroot) ?? d.webroot
        port = try c.decodeIfPresent(Int.self, forKey: .port) ?? d.port
        defaultPHP = try c.decodeIfPresent(String.self, forKey: .defaultPHP) ?? d.defaultPHP
        sites = try c.decodeIfPresent([String: String].self, forKey: .sites) ?? d.sites
        lanAccess = try c.decodeIfPresent(Bool.self, forKey: .lanAccess) ?? d.lanAccess
        startOnLaunch = try c.decodeIfPresent(Bool.self, forKey: .startOnLaunch) ?? d.startOnLaunch
    }

    static func load() -> Config? {
        guard let data = try? Data(contentsOf: Paths.configFile) else { return nil }
        return try? JSONDecoder().decode(Config.self, from: data)
    }

    func save() {
        Paths.ensure()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(self).write(to: Paths.configFile, options: .atomic)
    }

    var baseURL: String { port == 80 ? "http://localhost" : "http://localhost:\(port)" }

    func url(for folder: String) -> URL? {
        let enc = folder.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? folder
        return URL(string: "\(baseURL)/\(enc)/")
    }
}

// MARK: - Unterordner

struct Site: Identifiable, Equatable {
    let name: String
    /// Im Fenster gewählte Version (nil = automatisch)
    let manual: String?
    /// Aus der .htaccess erkannte Version des Hosters (z. B. Hetzner: php82-fcgi-starter → 8.2)
    let detected: String?
    /// Gewünschte Version
    let wanted: String
    /// Tatsächlich genutzte Version (gewünschte, falls installiert, sonst Standard)
    let effective: String

    var id: String { name }
    var fallback: Bool { wanted != effective }
}

func loadSites(config: Config, installed: Set<String>) -> [Site] {
    let url = URL(fileURLWithPath: config.webroot)
    let items = (try? FileManager.default.contentsOfDirectory(
        at: url, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
    return items
        .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        .map { dir in
            let name = dir.lastPathComponent
            let manual = config.sites[name]
            let detected = hosterPHPVersion(in: dir)
            let wanted = manual ?? detected ?? config.defaultPHP
            let effective = installed.contains(wanted) ? wanted : config.defaultPHP
            return Site(name: name, manual: manual, detected: detected, wanted: wanted, effective: effective)
        }
}

/// Sucht in der .htaccess eine aktive Zeile wie
///   FcgidWrapper "/home/httpd/cgi-bin/php82-fcgi-starter.fcgi" .php
/// und liefert daraus „8.2“.
func hosterPHPVersion(in dir: URL) -> String? {
    guard let text = try? String(contentsOf: dir.appendingPathComponent(".htaccess"), encoding: .utf8) else { return nil }
    let re = #/^\s*FcgidWrapper\s+"?[^"\s]*php(\d)(\d)-fcgi/#
    for line in text.split(whereSeparator: \.isNewline) {
        if let m = line.firstMatch(of: re) { return "\(m.1).\(m.2)" }
    }
    return nil
}
