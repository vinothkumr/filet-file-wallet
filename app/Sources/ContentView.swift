import SwiftUI
import UIKit

// ContentView — the phone owner's server-control screen, styled to the wallet design
// (design/native/01–05). A warm paper canvas with surface cards, NOT the default grouped
// Form, so the native app reads as the same product as the browser UI.
struct ContentView: View {
    @EnvironmentObject var controller: ServerController
    @State private var summary: (files: Int, bytes: Int64)?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    header
                    browseCard
                    statusCard
                    if controller.isRunning {
                        if controller.addresses.isEmpty {
                            noNetworkBlock
                        } else {
                            connectCard
                            pinSection
                        }
                        keepAwakeCard
                    }
                    primaryButton
                        .padding(.top, 2)
                }
                .padding(16)
            }
            .background(Color.paper.ignoresSafeArea())
            .navigationBarHidden(true)
            .navigationDestination(for: BrowserLocation.self) { FileBrowserView(location: $0) }
        }
        .preferredColorScheme(.light)
        .tint(.leather)
        // Poll the container summary so "N files · X stored" reflects uploads that arrive
        // (via the browser) while this screen stays foregrounded — a one-shot load went stale.
        .task {
            while !Task.isCancelled {
                summary = await Self.containerSummary()
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
        .sheet(isPresented: .constant(!controller.pendingDevices.isEmpty)) {
            if let device = controller.pendingDevices.first {
                ApprovalSheet(device: device)
                    .presentationDetents([.height(280)])
                    .presentationDragIndicator(.visible)
                    .interactiveDismissDisabled(true)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            FiletMark(size: 30)
            Text("Filet").font(.titleXL).foregroundColor(.ink)
            Spacer()
        }
        .padding(.top, 8)
    }

    // MARK: - Browse files

    private var browseCard: some View {
        NavigationLink(value: BrowserLocation.root) {
            HStack(spacing: 12) {
                PocketFolder(width: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Browse files")
                        .font(.system(size: 15, weight: .semibold)).foregroundColor(.ink)
                    Text(browseSubtitle)
                        .font(.system(size: 12)).foregroundColor(.faint)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold)).foregroundColor(.faint)
            }
            .padding(14)
            .card()
        }
        .buttonStyle(.plain)
    }

    private var browseSubtitle: String {
        guard let s = summary else { return "The files stored in Filet" }
        let size = ByteCountFormatter.string(fromByteCount: s.bytes, countStyle: .file)
        return "\(s.files) file\(s.files == 1 ? "" : "s") · \(size) stored"
    }

    // MARK: - Status card

    private var statusCard: some View {
        let s = statusStyle
        return HStack(alignment: .top, spacing: 10) {
            StatusDot(color: s.dot).padding(.top, 5)
            VStack(alignment: .leading, spacing: 3) {
                Text(s.title).font(.system(size: 15, weight: .bold)).foregroundColor(.ink)
                Text(s.detail).font(.system(size: 13)).foregroundColor(.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(fill: s.bg, stroke: s.dot.opacity(0.25))
    }

    private var statusStyle: (dot: Color, bg: Color, title: String, detail: String) {
        if let err = controller.lastError {
            return (.bad, Color.bad.opacity(0.10), "Couldn’t start", err)
        }
        if controller.isStarting {
            return (.amber, Color.amber.opacity(0.14), "Starting…", "Bringing the local server up.")
        }
        if controller.isRunning {
            if controller.addresses.isEmpty {
                return (.bad, Color.bad.opacity(0.10), "No Wi-Fi network",
                        "Filet needs a Wi-Fi connection to share over the network.")
            }
            return (.good, Color.good.opacity(0.14), "Running",
                    "Other devices on this Wi-Fi can connect now.")
        }
        return (.muted, .tree, "Server stopped", "Tap start to share files over Wi-Fi.")
    }

    // MARK: - Connect (IP + QR)

    private var connectCard: some View {
        VStack(spacing: 12) {
            ForEach(controller.addresses) { addr in
                HStack(spacing: 8) {
                    Text("\(addr.ip):\(String(controller.boundPort ?? 8080))")
                        .font(.mono(13)).foregroundColor(.ink)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    Button {
                        UIPasteboard.general.string = "http://\(addr.ip):\(String(controller.boundPort ?? 8080))"
                    } label: {
                        Text("Copy").font(.system(size: 13, weight: .bold)).foregroundColor(.leather)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .card(fill: .tree, stroke: .line, radius: 10)
            }
            if let primary = controller.addresses.first(where: { $0.kind == .wifi }) ?? controller.addresses.first {
                QRView(url: "http://\(primary.ip):\(String(controller.boundPort ?? 8080))")
                Text("Scan to open Filet on another device")
                    .font(.system(size: 12)).foregroundColor(.faint)
            }
        }
        .padding(14)
        .card()
    }

    // MARK: - Pairing PIN

    private var pinSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PAIRING PIN").font(.mono(11)).foregroundColor(.faint).tracking(1.5)
            HStack(spacing: 8) {
                ForEach(Array((controller.pin ?? "").enumerated()), id: \.offset) { _, ch in
                    Text(String(ch))
                        .font(.mono(22))
                        .foregroundColor(.ink)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .card(fill: .surface, stroke: .line, radius: 10)
                }
            }
            if controller.isLocked {
                HStack {
                    Text("Too many wrong attempts — locked.")
                        .font(.system(size: 12)).foregroundColor(.bad)
                    Spacer()
                    Button("Regenerate") { Task { await controller.regeneratePin() } }
                        .font(.system(size: 13, weight: .bold)).foregroundColor(.leather)
                }
            }
        }
    }

    // MARK: - Keep awake

    private var keepAwakeCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Keep screen awake").font(.system(size: 15, weight: .semibold)).foregroundColor(.ink)
                Text("Stops the server sleeping mid-transfer.").font(.system(size: 12)).foregroundColor(.faint)
            }
            Spacer()
            Toggle("", isOn: $controller.keepAwake).labelsHidden().tint(.leather)
        }
        .padding(14)
        .card()
    }

    // MARK: - No-network helper button

    private var noNetworkBlock: some View {
        Button {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        } label: {
            Text("Open Settings").font(.system(size: 16, weight: .bold)).foregroundColor(.ink)
                .frame(maxWidth: .infinity).padding(.vertical, 14).card()
        }
    }

    // MARK: - Primary action

    @ViewBuilder private var primaryButton: some View {
        if controller.isStarting {
            HStack(spacing: 8) { ProgressView().tint(.surface); Text("Starting…") }
                .font(.system(size: 16, weight: .bold)).foregroundColor(.surface)
                .frame(maxWidth: .infinity).padding(.vertical, 15)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.tan))
        } else if controller.isRunning {
            Button { Task { await controller.stop() } } label: {
                Text("Stop server").font(.system(size: 16, weight: .bold)).foregroundColor(.bad)
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.surface))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.bad, lineWidth: 1.5))
            }
        } else {
            Button { Task { await controller.start() } } label: {
                Label("Start server", systemImage: "play.fill")
                    .font(.system(size: 16, weight: .bold)).foregroundColor(.surface)
                    .frame(maxWidth: .infinity).padding(.vertical, 15)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.leather))
            }
        }
    }

    // Lightweight container summary (recursive file count + total bytes), for the Browse card.
    private nonisolated static func containerSummary() async -> (files: Int, bytes: Int64) {
        let root = FileStore.documents().root
        let fm = FileManager.default
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                     options: [.skipsHiddenFiles]) else { return (0, 0) }
        var files = 0; var bytes: Int64 = 0
        for case let url as URL in en {
            let v = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if v?.isRegularFile == true { files += 1; bytes += Int64(v?.fileSize ?? 0) }
        }
        return (files, bytes)
    }
}

// Approval bottom sheet (design/native/04): "Allow this device?" with Allow / Deny.
private struct ApprovalSheet: View {
    @EnvironmentObject var controller: ServerController
    let device: AuthService.PendingDevice

    var body: some View {
        VStack(spacing: 14) {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.tint)
                .frame(width: 52, height: 52)
                .overlay(Text("?").font(.system(size: 24, weight: .heavy)).foregroundColor(.leather))
                .padding(.top, 8)
            VStack(spacing: 4) {
                Text("Allow this device?").font(.section).foregroundColor(.ink)
                Text(device.ip).font(.mono(13)).foregroundColor(.muted)
                Text("wants to connect to Filet.").font(.system(size: 13)).foregroundColor(.muted)
            }
            VStack(spacing: 10) {
                Button { Task { await controller.approve(device.id) } } label: {
                    Text("Allow").font(.system(size: 16, weight: .bold)).foregroundColor(.surface)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.leather))
                }
                Button { Task { await controller.deny(device.id) } } label: {
                    Text("Deny").font(.system(size: 16, weight: .bold)).foregroundColor(.ink)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.surface))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.paper)
    }
}

// QR rendered once per URL and cached. The controller's 400ms refresh loop re-publishes
// state ~2.5×/sec, which re-evaluates ContentView's body; without this cache the CoreImage
// render would re-run on the main thread every tick. .task(id:url) recomputes only when the
// address/port actually changes.
private struct QRView: View {
    let url: String
    @State private var image: CGImage?

    var body: some View {
        VStack(spacing: 6) {
            if let image {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)   // crisp modules — never blur a QR
                    .resizable()
                    .frame(width: 180, height: 180)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .task(id: url) { image = QRCoder.cgImage(for: url) }
    }
}
