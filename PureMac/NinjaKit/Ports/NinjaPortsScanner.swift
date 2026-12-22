import Foundation

// MARK: - Open ports (MacNinja My Tools + tray card)
//
// Reads the ports currently in use on this Mac from macOS's built-in `lsof`
// (machine-readable `-F` output). Only sockets that are actually listening
// (TCP) or bound to a local port (UDP) are reported; connected UDP client
// sockets and unbound UDP sockets are ignored so the list stays useful for
// developers running local servers.

enum NinjaPortTransport: String, CaseIterable, Identifiable, Sendable {
    case tcp = "TCP"
    case udp = "UDP"

    var id: String { rawValue }
}

struct NinjaPortBinding: Identifiable, Equatable, Hashable, Sendable {
    let pid: Int32
    let processName: String
    let transport: NinjaPortTransport
    let address: String
    let family: String
    let port: Int

    var id: String {
        "\(pid)-\(transport.rawValue)-\(family)-\(address)-\(port)"
    }
}

enum NinjaPortsParser {
    /// Parses `lsof -nP -iTCP -sTCP:LISTEN -iUDP -FpcPtnT` field output.
    /// One `f` block can exist per socket fd; records with the same bound
    /// endpoint (e.g. duplicated descriptors) are collapsed.
    static func parse(_ output: String) -> [NinjaPortBinding] {
        var bindings: [NinjaPortBinding] = []
        var seen = Set<String>()

        var pid: Int32?
        var command = ""
        var pending: Pending?

        func flushPending() {
            guard let record = pending else { return }
            pending = nil
            guard let transport = record.transport else { return }
            guard let pid = record.pid else { return }
            if transport == .tcp && !record.isListening { return }
            guard let endpoint = parseEndpoint(record.socketName) else { return }
            let binding = NinjaPortBinding(
                pid: pid,
                processName: record.command.isEmpty ? "PID \(pid)" : record.command,
                transport: transport,
                address: endpoint.address,
                family: record.family.isEmpty ? "IPv4" : record.family,
                port: endpoint.port
            )
            if seen.insert(binding.id).inserted {
                bindings.append(binding)
            }
        }

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard let field = line.first else { continue }
            let value = String(line.dropFirst())
            switch field {
            case "p":
                flushPending()
                pid = Int32(value)
                command = ""
            case "c":
                command = value
            case "f":
                flushPending()
                pending = Pending(pid: pid, command: command)
            case "t":
                pending?.family = value
            case "P":
                pending?.transport = NinjaPortTransport(rawValue: value)
            case "n":
                pending?.socketName = value
            case "T":
                if value == "ST=LISTEN" {
                    pending?.isListening = true
                }
            default:
                continue
            }
        }
        flushPending()

        return bindings.sorted { lhs, rhs in
            if lhs.port != rhs.port { return lhs.port < rhs.port }
            if lhs.transport != rhs.transport { return lhs.transport.rawValue < rhs.transport.rawValue }
            let nameOrder = lhs.processName.localizedStandardCompare(rhs.processName)
            if nameOrder != .orderedSame { return nameOrder == .orderedAscending }
            return lhs.pid < rhs.pid
        }
    }

    private struct Pending {
        let pid: Int32?
        let command: String
        var family = ""
        var transport: NinjaPortTransport?
        var socketName = ""
        var isListening = false
    }

    /// Extracts the local address and port from an `lsof` name field. Returns
    /// nil for unbound sockets (`*:*`) and connected sockets (`a:b->c:d`).
    static func parseEndpoint(_ name: String) -> (address: String, port: Int)? {
        guard !name.isEmpty, !name.contains("->") else { return nil }
        let components = name.split(separator: ":", omittingEmptySubsequences: false)
        guard components.count >= 2, let port = Int(components.last!), (1...65535).contains(port) else {
            return nil
        }
        var address = components.dropLast().joined(separator: ":")
        if address.hasPrefix("["), address.hasSuffix("]") {
            address = String(address.dropFirst().dropLast())
        }
        if address.isEmpty { address = "*" }
        return (address, port)
    }
}

enum NinjaPortsScanner {
    static let lsofExecutable = "/usr/sbin/lsof"

    /// Runs `lsof` and returns the current listening/bound endpoints. Returns
    /// an empty list if the tool cannot be launched; it never prompts.
    static func scan() -> [NinjaPortBinding] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: lsofExecutable)
        process.arguments = ["-nP", "-iTCP", "-sTCP:LISTEN", "-iUDP", "-FpcPtnT"]
        var environment = ProcessInfo.processInfo.environment
        environment["LC_ALL"] = "C"
        process.environment = environment

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let output = String(data: data, encoding: .utf8) else { return [] }
        return NinjaPortsParser.parse(output)
    }
}
