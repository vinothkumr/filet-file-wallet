import Foundation
import Darwin

struct NetAddress: Identifiable {
    let id = UUID()
    let interface: String
    let ip: String
    let kind: Kind

    enum Kind { case wifi, hotspot, other }

    var label: String {
        switch kind {
        case .wifi: return "Wi-Fi (\(interface))"
        case .hotspot: return "Personal Hotspot (\(interface))"
        case .other: return interface
        }
    }
}

// NetInfo — hides getifaddrs C-interop behind reachableAddresses().
// Returns the IPv4 address(es) a LAN client can actually reach: Wi-Fi (en0)
// and/or Personal Hotspot (bridge*). Loopback and down interfaces excluded.
enum NetInfo {
    static func reachableAddresses() -> [NetAddress] {
        var out: [NetAddress] = []
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }

        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            guard (flags & IFF_UP) == IFF_UP, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let sa = ptr.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) else { continue }

            let name = String(cString: ptr.pointee.ifa_name)
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(sa, socklen_t(sa.pointee.sa_len),
                              &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)

            let kind: NetAddress.Kind
            if name == "en0" { kind = .wifi }
            else if name.hasPrefix("bridge") { kind = .hotspot }
            else { kind = .other }

            out.append(NetAddress(interface: name, ip: ip, kind: kind))
        }

        // Show Wi-Fi and Hotspot first; keep others only as fallback.
        let primary = out.filter { $0.kind != .other }
        return primary.isEmpty ? out : primary
    }
}
