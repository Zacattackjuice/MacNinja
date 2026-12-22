import Darwin
import Foundation

// MARK: - Port actions (MacNinja Ports)
//
// Helpers for turning a listening/bound port into a browser URL and for
// politely closing the process that owns a local port from the Ports page.

enum NinjaPortURLBuilder {
    /// Returns an `http://` URL when the binding is on a concrete IP address.
    /// Wildcard binds (`*`) are not IP addresses and return nil. Unspecified
    /// addresses (`0.0.0.0`, `::`) map to loopback, which is what a developer
    /// actually wants to open in a browser.
    static func browserURL(for binding: NinjaPortBinding) -> URL? {
        browserURL(address: binding.address, port: binding.port)
    }

    static func browserURL(address: String, port: Int) -> URL? {
        guard (1...65535).contains(port) else { return nil }
        let host = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty, host != "*" else { return nil }

        var isV4 = false
        var isV6 = false
        if host == "0.0.0.0" {
            return URL(string: "http://127.0.0.1:\(port)")
        }
        if host == "::" {
            return URL(string: "http://[::1]:\(port)")
        }
        // Zone-scoped IPv6 (fe80::1%lo0) is valid on the machine but awkward
        // in browser URLs; keep validation strict for the common cases.
        guard !host.contains("%") else { return nil }
        var v4 = in_addr()
        if inet_pton(AF_INET, host, &v4) == 1 { isV4 = true }
        var v6 = in6_addr()
        if inet_pton(AF_INET6, host, &v6) == 1 { isV6 = true }
        guard isV4 || isV6 else { return nil }

        if isV6 {
            return URL(string: "http://[\(host)]:\(port)")
        }
        return URL(string: "http://\(host):\(port)")
    }
}

enum NinjaPortCloser {
    /// Returns a user-facing error message, or nil when the process was asked
    /// to stop (or had already exited).
    static func validationError(pid: Int32) -> String? {
        if pid <= 1 {
            return "This system process can't be closed from MacNinja."
        }
        if pid == getpid() {
            return "MacNinja can't close its own port."
        }
        return nil
    }

    /// Sends SIGTERM, waits briefly for a graceful exit, then falls back to
    /// SIGKILL for servers that ignore SIGTERM. Never runs on the main thread
    /// for real bindings (the service calls it from a detached task).
    static func terminate(pid: Int32, gracePeriod: TimeInterval = 0.8) -> String? {
        if let error = validationError(pid: pid) { return error }
        if kill(pid, SIGTERM) != 0 {
            if errno == ESRCH { return nil }
            if errno == EPERM {
                return "macOS didn't allow MacNinja to close this port. It may belong to another user or a protected process."
            }
            return String(cString: strerror(errno))
        }
        let deadline = Date().addingTimeInterval(gracePeriod)
        while Date() < deadline {
            if kill(pid, 0) != 0, errno == ESRCH { return nil }
            usleep(40_000)
        }
        if kill(pid, SIGKILL) != 0 {
            if errno == ESRCH { return nil }
            if errno == EPERM {
                return "macOS didn't allow MacNinja to close this port. It may belong to another user or a protected process."
            }
            return String(cString: strerror(errno))
        }
        return nil
    }
}
