import Foundation

struct UploadError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Transfers over the system `ssh` binary, so everything in ~/.ssh/config
/// (ProxyJump, ProxyCommand, Tailscale names, agents, ControlMaster) just works.
enum Uploader {
    private static var controlCache: [String: [String]] = [:]
    private static let lock = NSLock()

    static func validate(host: String) throws {
        if host.isEmpty { throw UploadError(message: L("No host selected", "호스트가 설정되지 않았어요")) }
        if host.hasPrefix("-") || host.contains(where: \.isWhitespace) {
            throw UploadError(message: L("Invalid host name", "잘못된 호스트 이름"))
        }
    }

    /// Uploads a file or folder; returns its absolute path on the remote.
    static func upload(local: URL, index: Int, host: String, dir: String, cleanDays: Int) throws -> String {
        try validate(host: host)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: local.path, isDirectory: &isDir) else {
            throw UploadError(message: L("File not found", "파일을 찾을 수 없어요"))
        }
        let name = remoteName(for: local, index: index)
        var cmd = "umask 077; d=\(dirExpr(dir)); mkdir -p \"$d\" && cd \"$d\" && { "
        if cleanDays > 0 {
            // Only ever touches our own `ct-` entries, whatever folder the user picked.
            cmd += "find . -mindepth 1 -maxdepth 1 -name 'ct-*' -mtime +\(cleanDays - 1) -exec rm -rf {} + 2>/dev/null; "
        }
        if isDir.boolValue {
            cmd += "mkdir -p '\(name)' && tar -xf - -C '\(name)' --strip-components=1"
        } else {
            cmd += "cat > '\(name)'"
        }
        cmd += " && printf %s \"$PWD/\(name)\"; }"

        let ssh = Process()
        ssh.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        ssh.arguments = baseOptions(host: host) + ["--", host, cmd]
        ssh.environment = environment()

        var tar: Process?
        if isDir.boolValue {
            let pipe = Pipe()
            let t = Process()
            t.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            t.arguments = ["-cf", "-", "-C", local.deletingLastPathComponent().path, local.lastPathComponent]
            var env = environment()
            env["COPYFILE_DISABLE"] = "1"
            t.environment = env
            t.standardOutput = pipe
            t.standardError = FileHandle.nullDevice
            ssh.standardInput = pipe
            try t.run()
            pipe.fileHandleForWriting.closeFile()
            tar = t
        } else {
            ssh.standardInput = try FileHandle(forReadingFrom: local)
        }

        let (status, out, err) = try runCollecting(ssh)
        tar?.waitUntilExit()
        guard status == 0, out.hasPrefix("/") else { throw UploadError(message: friendly(err, status)) }
        return out
    }

    static func test(host: String) -> Result<String, UploadError> {
        do {
            try validate(host: host)
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
            p.arguments = baseOptions(host: host) + ["--", host, "printf '%s@%s (%s)' \"$(id -un)\" \"$(hostname)\" \"$(uname -s)\""]
            p.environment = environment()
            p.standardInput = FileHandle.nullDevice
            let (status, out, err) = try runCollecting(p)
            return status == 0 ? .success(out) : .failure(UploadError(message: friendly(err, status)))
        } catch {
            return .failure(UploadError(message: error.localizedDescription))
        }
    }

    // MARK: - Helpers

    private static func runCollecting(_ p: Process) throws -> (Int32, String, String) {
        let outPipe = Pipe(), errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        try p.run()
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        p.waitUntilExit()
        let s = { (d: Data) in (String(data: d, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        return (p.terminationStatus, s(outData), s(errData))
    }

    private static func friendly(_ stderr: String, _ status: Int32) -> String {
        let line = stderr.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
        if line.contains("Permission denied") {
            return L("Auth failed — key or agent auth is required (no password prompts)", "인증 실패 — 키/에이전트 인증이 필요해요 (비밀번호 입력 불가)")
        }
        return line.isEmpty ? L("ssh failed (exit \(status))", "ssh 실패 (exit \(status))") : line
    }

    private static func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        // GUI apps get a minimal PATH; ProxyCommands (cloudflared, tailscale…) often live in Homebrew.
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
        return env
    }

    private static func baseOptions(host: String) -> [String] {
        var o = ["-o", "BatchMode=yes", "-o", "ConnectTimeout=10",
                 "-o", "ServerAliveInterval=5", "-o", "ServerAliveCountMax=3"]
        o += controlOptions(host: host)
        return o
    }

    /// If the user has no connection sharing for this host, add our own so repeat uploads are instant.
    private static func controlOptions(host: String) -> [String] {
        lock.lock(); defer { lock.unlock() }
        if let c = controlCache[host] { return c }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        p.arguments = ["-G", "--", host]
        p.standardInput = FileHandle.nullDevice
        var opts: [String] = []
        if let (status, out, _) = try? runCollecting(p), status == 0 {
            let has = out.split(whereSeparator: \.isNewline).contains {
                let l = $0.lowercased()
                return l.hasPrefix("controlpath ") && !l.hasSuffix(" none")
            }
            if !has {
                opts = ["-o", "ControlMaster=auto", "-o", "ControlPath=~/.ssh/captoss-%C", "-o", "ControlPersist=10m"]
            }
        }
        controlCache[host] = opts
        return opts
    }

    /// Double-quoted shell expression for the remote dir; `~` expands remotely.
    private static func dirExpr(_ dir: String) -> String {
        var d = dir.trimmingCharacters(in: .whitespaces)
        if d.isEmpty { d = "/tmp/captoss" }
        var prefix = ""
        if d == "~" { prefix = "$HOME"; d = "" }
        else if d.hasPrefix("~/") { prefix = "$HOME"; d = String(d.dropFirst(1)) }
        var esc = ""
        for ch in d {
            if "\\\"$`".contains(ch) { esc.append("\\") }
            esc.append(ch)
        }
        return "\"\(prefix)\(esc)\""
    }

    /// ASCII-only, shell-safe remote name: ct-MMdd-HHmmss-<name>
    static func remoteName(for url: URL, index: Int) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        var s = ""
        for u in url.lastPathComponent.unicodeScalars {
            if allowed.contains(u) { s.unicodeScalars.append(u) }
            else if !s.hasSuffix("_") { s.append("_") }
        }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: "_.-"))
        s = s.replacingOccurrences(of: "_.", with: ".")
        if s.isEmpty || s.hasPrefix(".") { s = "file" + s }
        if s.count > 80 { s = String(s.suffix(80)) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMdd-HHmmss"
        return "ct-\(f.string(from: Date()))\(index > 0 ? "-\(index)" : "")-\(s)"
    }
}
