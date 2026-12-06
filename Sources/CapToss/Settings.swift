import Foundation

enum Settings {
    private static let d = UserDefaults.standard

    static var host: String {
        get { d.string(forKey: "host") ?? "" }
        set { d.set(newValue, forKey: "host") }
    }

    /// Remote folder. `~/…` is expanded on the remote side.
    static var remoteDir: String {
        get { d.string(forKey: "remoteDir") ?? "/tmp/captoss" }
        set { d.set(newValue, forKey: "remoteDir") }
    }

    /// Uploaded items older than this many days are removed on the next upload. 0 = never.
    static var cleanDays: Int {
        get { d.object(forKey: "cleanDays") as? Int ?? 1 }
        set { d.set(newValue, forKey: "cleanDays") }
    }
}

enum SSHConfig {
    /// Concrete (non-wildcard) Host aliases from ~/.ssh/config, following Include.
    static func hosts() -> [String] {
        var seen = Set<String>(), out: [String] = [], visited = Set<String>()
        func parse(_ path: String, depth: Int) {
            guard depth < 5, visited.insert(path).inserted,
                  let text = try? String(contentsOfFile: path, encoding: .utf8) else { return }
            for raw in text.split(whereSeparator: \.isNewline) {
                let parts = raw.trimmingCharacters(in: .whitespaces)
                    .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "=" })
                    .map(String.init)
                guard let key = parts.first?.lowercased(), parts.count > 1 else { continue }
                if key == "host" {
                    for h in parts.dropFirst()
                    where !h.contains(where: { "*?!".contains($0) }) && seen.insert(h).inserted {
                        out.append(h)
                    }
                } else if key == "include" {
                    for p in parts.dropFirst() {
                        var e = (p as NSString).expandingTildeInPath
                        if !e.hasPrefix("/") { e = NSHomeDirectory() + "/.ssh/" + e }
                        var g = glob_t()
                        if glob(e, 0, nil, &g) == 0 {
                            for i in 0..<Int(g.gl_pathc) {
                                if let c = g.gl_pathv[i] { parse(String(cString: c), depth: depth + 1) }
                            }
                        }
                        globfree(&g)
                    }
                }
            }
        }
        parse(NSHomeDirectory() + "/.ssh/config", depth: 0)
        return out
    }
}
