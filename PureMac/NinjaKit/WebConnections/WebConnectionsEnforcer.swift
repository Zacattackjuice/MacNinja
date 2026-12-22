import AppKit
import Foundation
import PureFenceCore

// MARK: - Administrator-authorised enforcement for Web Connections
//
// Unsigned MacNinja has no privileged helper, so host-wide changes happen in
// one explicit, user-authorised `osascript` step. The scripts are generated
// locally, written into MacNinja's own Application Support directory and run
// as root; no rule text is ever interpolated into shell/AppleScript source.

struct WebApplyOutcome: Equatable, Sendable {
    var hostsApplied: Bool
    var pfApplied: Bool
    var pfDetail: String?
}

struct WebDisableOutcome: Equatable, Sendable {
    var hostsCleared: Bool
    var pfCleared: Bool
}

enum WebEnforcementError: LocalizedError, Equatable {
    case administratorCancelled
    case hostsUpdateFailed(String)
    case scriptFailed(String)

    var errorDescription: String? {
        switch self {
        case .administratorCancelled:
            return "Administrator authorisation was cancelled. Protection was not changed."
        case .hostsUpdateFailed(let detail):
            return "macOS could not update /etc/hosts. \(detail)"
        case .scriptFailed(let detail):
            return detail
        }
    }
}

/// Runs generated shell scripts with administrator privileges. Tests inject a
/// fake runner; production uses `osascript ... with administrator privileges`.
typealias WebAdminRunner = @Sendable (_ scriptPath: String, _ prompt: String) async throws -> String

struct WebConnectionsEnforcer: Sendable {
    let supportDirectory: URL
    private let runner: WebAdminRunner

    init(supportDirectory: URL, runner: WebAdminRunner? = nil) {
        self.supportDirectory = supportDirectory
        self.runner = runner ?? Self.osascriptRunner
    }

    private var pendingDirectory: URL {
        supportDirectory.appendingPathComponent("Pending", isDirectory: true)
    }

    // MARK: Apply

    func apply(hostsContent: String, pfAnchor: String, applyPF: Bool = true) async throws -> WebApplyOutcome {
        let directory = pendingDirectory
        let hostsURL = directory.appendingPathComponent("hosts.pending")
        let pfURL = directory.appendingPathComponent("pf-anchor.pending")
        let scriptURL = directory.appendingPathComponent("apply.sh")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(hostsContent.utf8).write(to: hostsURL, options: .atomic)
            try Data(pfAnchor.utf8).write(to: pfURL, options: .atomic)
            try Data(Self.applyScript(hostsPath: hostsURL.path, pfPath: pfURL.path).utf8)
                .write(to: scriptURL, options: .atomic)
            for url in [hostsURL, pfURL, scriptURL] {
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            }
        } catch {
            cleanup(directory)
            throw WebEnforcementError.scriptFailed("Could not stage enforcement files: \(error.localizedDescription)")
        }
        defer { cleanup(directory) }

        let output: String
        do {
            output = try await runner(scriptURL.path,
                                      "MacNinja needs administrator access to update Web Connections protection in /etc/hosts and the macOS packet filter (pf).")
        } catch let error as WebEnforcementError {
            if case .scriptFailed(let detail) = error, Self.isCancellation(detail) {
                throw WebEnforcementError.administratorCancelled
            }
            throw error
        } catch {
            let message = Self.describe(runnerError: error)
            if Self.isCancellation(message) { throw WebEnforcementError.administratorCancelled }
            throw WebEnforcementError.scriptFailed(message)
        }
        return Self.parseApplyOutput(output)
    }

    // MARK: Disable

    func disable() async throws -> WebDisableOutcome {
        let directory = pendingDirectory
        let scriptURL = directory.appendingPathComponent("disable.sh")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(Self.disableScript.utf8).write(to: scriptURL, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: scriptURL.path)
        } catch {
            cleanup(directory)
            throw WebEnforcementError.scriptFailed("Could not stage cleanup script: \(error.localizedDescription)")
        }
        defer { cleanup(directory) }

        let output: String
        do {
            output = try await runner(scriptURL.path,
                                      "MacNinja needs administrator access to remove Web Connections protection from /etc/hosts and the macOS packet filter (pf).")
        } catch let error as WebEnforcementError {
            if case .scriptFailed(let detail) = error, Self.isCancellation(detail) {
                throw WebEnforcementError.administratorCancelled
            }
            throw error
        } catch {
            let message = Self.describe(runnerError: error)
            if Self.isCancellation(message) { throw WebEnforcementError.administratorCancelled }
            throw WebEnforcementError.scriptFailed(message)
        }
        let hostsCleared = output.contains("MACNINJA_DISABLE_HOSTS_OK")
        let pfCleared = output.contains("MACNINJA_DISABLE_PF_OK")
        guard hostsCleared else {
            throw WebEnforcementError.scriptFailed("Could not clean /etc/hosts: \(Self.compact(output))")
        }
        return WebDisableOutcome(hostsCleared: hostsCleared, pfCleared: pfCleared)
    }

    // MARK: Output parsing

    static func parseApplyOutput(_ output: String) -> WebApplyOutcome {
        let hostsApplied = output.contains("MACNINJA_HOSTS_OK")
        let pfApplied = output.contains("MACNINJA_PF_OK")
        var detail: String?
        if let range = output.range(of: "MACNINJA_PF_FAILED") {
            let rest = output[range.upperBound...]
            let line = rest.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { detail = trimmed }
            else { detail = "pfctl could not load the MacNinja anchor." }
        }
        if !hostsApplied, let range = output.range(of: "MACNINJA_HOSTS_FAILED") {
            let rest = output[range.upperBound...]
            let line = rest.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { detail = trimmed }
        }
        return WebApplyOutcome(hostsApplied: hostsApplied, pfApplied: pfApplied, pfDetail: detail)
    }

    // MARK: Generated scripts

    static func shellSingleQuoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func applyScript(hostsPath: String, pfPath: String) -> String {
        let hosts = shellSingleQuoted(hostsPath)
        let pf = shellSingleQuoted(pfPath)
        return """
        #!/bin/sh
        # Generated by MacNinja Web Connections. Safe to delete.
        PF=/sbin/pfctl
        ANCHOR='\(WebEnforcementRenderer.pfAnchorName)'
        TOKENFILE=/var/run/macninja-webconnections.pf-token

        if /bin/cp \(hosts) /etc/hosts 2>/tmp/macninja-hosts.err; then
          /usr/sbin/chown root:wheel /etc/hosts 2>/dev/null
          /bin/chmod 644 /etc/hosts 2>/dev/null
          /usr/bin/dscacheutil -flushcache >/dev/null 2>&1
          /usr/bin/killall -HUP mDNSResponder >/dev/null 2>&1
          echo 'MACNINJA_HOSTS_OK'
        else
          echo "MACNINJA_HOSTS_FAILED $(/bin/cat /tmp/macninja-hosts.err 2>/dev/null | /usr/bin/tr '\\n' ' ')"
          /bin/rm -f /tmp/macninja-hosts.err
          exit 1
        fi
        /bin/rm -f /tmp/macninja-hosts.err

        pf_fail() { echo "MACNINJA_PF_FAILED $1"; exit 0; }

        if ! "$PF" -a "$ANCHOR" -nf \(pf) >/dev/null 2>&1; then
          pf_fail 'pfctl rejected the generated anchor'
        fi

        # pfctl -E is reference counted; persist our token so repeated applies
        # and disable only ever touch MacNinja's own reference.
        NEED_TOKEN=1
        if [ -s "$TOKENFILE" ]; then
          OLD=$(/bin/cat "$TOKENFILE" 2>/dev/null | /usr/bin/tr -d '[:space:]')
          if [ -n "$OLD" ] && "$PF" -s References 2>/dev/null | /usr/bin/grep -q "$OLD"; then
            NEED_TOKEN=0
          else
            /bin/rm -f "$TOKENFILE"
          fi
        fi
        if [ "$NEED_TOKEN" = 1 ]; then
          OUT=$("$PF" -E 2>&1) || pf_fail "pfctl -E failed: $(printf '%s' "$OUT" | /usr/bin/tr '\\n' ' ')"
          TOKEN=$(printf '%s\\n' "$OUT" | /usr/bin/sed -n 's/.*Token : \\([0-9][0-9]*\\).*/\\1/p' | /usr/bin/head -1)
          if [ -z "$TOKEN" ]; then
            pf_fail "pfctl -E did not return a releasable token: $(printf '%s' "$OUT" | /usr/bin/tr '\\n' ' ')"
          fi
          printf '%s\\n' "$TOKEN" > "$TOKENFILE"
          /bin/chmod 600 "$TOKENFILE" 2>/dev/null
        fi

        if ! "$PF" -sr 2>/dev/null | /usr/bin/grep -q 'anchor "com.apple/\\*"'; then
          pf_fail 'the active pf ruleset does not expose the com.apple/* parent anchor'
        fi

        if "$PF" -a "$ANCHOR" -f \(pf) >/tmp/macninja-pf.err 2>&1; then
          /bin/rm -f /tmp/macninja-pf.err
          echo 'MACNINJA_PF_OK'
        else
          pf_fail "pfctl could not load the anchor: $(/bin/cat /tmp/macninja-pf.err 2>/dev/null | /usr/bin/tr '\\n' ' ')"
        fi
        exit 0
        """
    }

    static let disableScript = """
    #!/bin/sh
    # Generated by MacNinja Web Connections. Safe to delete.
    PF=/sbin/pfctl
    ANCHOR='\(WebEnforcementRenderer.pfAnchorName)'
    TOKENFILE=/var/run/macninja-webconnections.pf-token

    TMP=$(/usr/bin/mktemp /tmp/macninja-hosts.XXXXXX) || { echo 'MACNINJA_DISABLE_HOSTS_FAILED mktemp'; exit 1; }
    /usr/bin/awk -v s='\(WebEnforcementRenderer.hostsStartMarker)' -v e='\(WebEnforcementRenderer.hostsEndMarker)' '
      $0 == s { skip=1; next }
      skip && $0 == e { skip=0; next }
      !skip { print }
    ' /etc/hosts > "$TMP" || { /bin/rm -f "$TMP"; echo 'MACNINJA_DISABLE_HOSTS_FAILED awk'; exit 1; }
    if /bin/cp "$TMP" /etc/hosts; then
      /bin/rm -f "$TMP"
      /usr/sbin/chown root:wheel /etc/hosts 2>/dev/null
      /bin/chmod 644 /etc/hosts 2>/dev/null
      /usr/bin/dscacheutil -flushcache >/dev/null 2>&1
      /usr/bin/killall -HUP mDNSResponder >/dev/null 2>&1
      echo 'MACNINJA_DISABLE_HOSTS_OK'
    else
      /bin/rm -f "$TMP"
      echo 'MACNINJA_DISABLE_HOSTS_FAILED copy'
      exit 1
    fi

    "$PF" -a "$ANCHOR" -F rules >/dev/null 2>&1
    "$PF" -a "$ANCHOR" -f /dev/null >/dev/null 2>&1
    PF_OK=1
    if [ -s "$TOKENFILE" ]; then
      TOKEN=$(/bin/cat "$TOKENFILE" 2>/dev/null | /usr/bin/tr -d '[:space:]')
      if [ -n "$TOKEN" ] && "$PF" -s References 2>/dev/null | /usr/bin/grep -q "$TOKEN"; then
        "$PF" -X "$TOKEN" >/dev/null 2>&1 || PF_OK=0
      fi
      if [ "$PF_OK" = 1 ]; then /bin/rm -f "$TOKENFILE"; fi
    fi
    if [ "$PF_OK" = 1 ]; then echo 'MACNINJA_DISABLE_PF_OK'; else echo 'MACNINJA_DISABLE_PF_FAILED'; fi
    exit 0
    """

    // MARK: osascript runner

    static let osascriptRunner: WebAdminRunner = { scriptPath, prompt in
        let escapedPath = scriptPath
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let escapedPrompt = prompt
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = "do shell script \"/bin/sh \\\"\(escapedPath)\\\"\" with administrator privileges with prompt \"\(escapedPrompt)\""
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", appleScript]
                let outPipe = Pipe()
                let errPipe = Pipe()
                process.standardOutput = outPipe
                process.standardError = errPipe
                process.standardInput = FileHandle.nullDevice
                do {
                    try process.run()
                } catch {
                    continuation.resume(throwing: error)
                    return
                }
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let out = String(data: outData, encoding: .utf8) ?? ""
                let err = String(data: errData, encoding: .utf8) ?? ""
                if process.terminationStatus == 0 {
                    continuation.resume(returning: out)
                } else {
                    let message = err.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(throwing: WebEnforcementError.scriptFailed(message.isEmpty ? out : message))
                }
            }
        }
    }

    // MARK: Helpers

    private static func describe(runnerError error: Error) -> String {
        if let enforcement = error as? WebEnforcementError {
            return enforcement.errorDescription ?? "Enforcement failed."
        }
        return error.localizedDescription
    }

    private static func isCancellation(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("user canceled") || lower.contains("user cancelled") || message.contains("-128")
    }

    private static func compact(_ output: String) -> String {
        output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func cleanup(_ directory: URL) {
        try? FileManager.default.removeItem(at: directory)
    }
}
