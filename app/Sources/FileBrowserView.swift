import SwiftUI
import UIKit

// FileBrowserView — native browse of the app container, styled to the wallet design. Folders
// navigate; files can be multi-selected and shared via the iOS share sheet (design/native/06–08).
//
// FileStore stays the boundary: folder/file names come from list() (already-resolved) and go
// back through location.child()/file(), so there is no untrusted path handling here.
struct FileBrowserView: View {
    let location: BrowserLocation

    @EnvironmentObject private var controller: ServerController
    @Environment(\.dismiss) private var dismiss
    private let store = FileStore.documents()
    @State private var listing: FileStore.Listing?
    @State private var loadError: String?

    @State private var selectMode = false
    @State private var selected: Set<String> = []
    @State private var shareItems: [URL] = []
    @State private var showShare = false

    var body: some View {
        VStack(spacing: 0) {
            content
            if selectMode { shareBar } else { statusBar }
        }
        .background(Color.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbarBackground(Color.paper, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar { toolbarContent }
        .task(id: location) { await load() }
        .sheet(isPresented: $showShare) { ShareSheet(items: shareItems) }
    }

    // MARK: - Toolbar (back/title/select  ·  cancel/count/all)

    @ToolbarContentBuilder private var toolbarContent: some ToolbarContent {
        if selectMode {
            ToolbarItem(placement: .topBarLeading) {
                Button("Cancel") { exitSelect() }.foregroundColor(.leather)
            }
            ToolbarItem(placement: .principal) {
                Text("\(selected.count) selected").font(.system(size: 16, weight: .bold)).foregroundColor(.ink)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button(allSelected ? "None" : "All") { toggleAll() }.foregroundColor(.leather)
            }
        } else {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold))
                        Text(backLabel).font(.system(size: 16))
                    }.foregroundColor(.leather)
                }
            }
            ToolbarItem(placement: .principal) {
                Text(location.title).font(.system(size: 17, weight: .heavy)).foregroundColor(.ink)
            }
            if !(listing?.files.isEmpty ?? true) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Select") { selectMode = true }.foregroundColor(.leather)
                }
            }
        }
    }

    private var backLabel: String {
        location.segments.count <= 1 ? "Filet" : (location.segments.dropLast().last ?? "Filet")
    }
    private var allSelected: Bool {
        guard let f = listing?.files, !f.isEmpty else { return false }
        return selected.count == f.count
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        if let listing {
            if listing.folders.isEmpty && listing.files.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        // Folders only navigate when not selecting (kept visible but inert in select mode).
                        ForEach(listing.folders, id: \.name) { folder in
                            if selectMode {
                                folderRow(folder).opacity(0.5)
                            } else {
                                NavigationLink(value: location.child(folder.name)) { folderRow(folder) }
                                    .buttonStyle(.plain)
                            }
                        }
                        ForEach(listing.files, id: \.name) { file in
                            if selectMode {
                                Button { toggle(file.name) } label: { fileRow(file, selectable: true) }
                                    .buttonStyle(.plain)
                            } else {
                                fileRow(file, selectable: false)
                                    // long-press a single file → share it straight away
                                    .onLongPressGesture(minimumDuration: 0.45) { shareFiles([file.name]) }
                            }
                        }
                    }
                    .padding(16)
                }
            }
        } else if let loadError {
            Spacer(); Text(loadError).foregroundColor(.bad); Spacer()
        } else {
            Spacer(); ProgressView().tint(.leather); Spacer()
        }
    }

    private func folderRow(_ folder: FileStore.Listing.Folder) -> some View {
        HStack(spacing: 12) {
            PocketFolder(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(folder.name).font(.system(size: 15, weight: .semibold)).foregroundColor(.ink)
                Text("\(folder.items) item\(folder.items == 1 ? "" : "s")")
                    .font(.mono(11)).foregroundColor(.faint)
            }
            Spacer()
            if !selectMode {
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundColor(.faint)
            }
        }
        .padding(12)
        .card()
    }

    private func fileRow(_ file: FileStore.Listing.FileEntry, selectable: Bool) -> some View {
        let isSel = selected.contains(file.name)
        return HStack(spacing: 12) {
            if selectable {
                Image(systemName: isSel ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20)).foregroundColor(isSel ? .leather : .faint)
            }
            ExtChip(name: file.name, mime: file.type, side: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(file.name).font(.system(size: 15, weight: .semibold)).foregroundColor(.ink)
                    .lineLimit(1).truncationMode(.middle)
                Text(Self.meta(size: file.size, mtime: file.mtime))
                    .font(.mono(11)).foregroundColor(.faint)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .card(fill: isSel ? .tint : .surface, stroke: isSel ? .leather.opacity(0.4) : .line)
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .foregroundColor(.stitch).frame(width: 92, height: 76)
                PocketFolder(width: 54).opacity(0.9)
            }
            Text(location.segments.isEmpty ? "Filet is empty" : "This folder is empty")
                .font(.section).foregroundColor(.ink)
            Text("Files uploaded from a browser will show up right here.")
                .font(.system(size: 13)).foregroundColor(.faint).multilineTextAlignment(.center)
            Spacer(); Spacer()
        }
        .frame(maxWidth: .infinity).padding(.horizontal, 40)
    }

    // MARK: - Bottom bars

    private var statusBar: some View {
        HStack(spacing: 8) {
            StatusDot(color: controller.isRunning ? .good : .muted)
            Text(controller.isRunning ? "Server running" : "Server stopped")
                .font(.system(size: 12)).foregroundColor(.muted)
            Spacer()
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color.tree)
        .overlay(Rectangle().fill(Color.line).frame(height: 1), alignment: .top)
    }

    private var shareBar: some View {
        HStack {
            Button { share() } label: {
                Label("Share\(selected.isEmpty ? "" : " \(selected.count)")", systemImage: "square.and.arrow.up")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(selected.isEmpty ? .faint : .surface)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(selected.isEmpty ? Color.tree : Color.leather))
            }
            .disabled(selected.isEmpty)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Color.tree)
        .overlay(Rectangle().fill(Color.line).frame(height: 1), alignment: .top)
    }

    // MARK: - Actions

    private func toggle(_ name: String) {
        if selected.contains(name) { selected.remove(name) } else { selected.insert(name) }
    }
    private func toggleAll() {
        let names = listing?.files.map(\.name) ?? []
        selected = allSelected ? [] : Set(names)
    }
    private func exitSelect() { selectMode = false; selected.removeAll() }

    private func share() { shareFiles(Array(selected)) }

    /// Resolve names to real file URLs (via FileStore) and present the iOS share sheet.
    private func shareFiles(_ names: [String]) {
        let urls = names.compactMap { try? store.file(location.segments + [$0]).url }
        guard !urls.isEmpty else { return }
        shareItems = urls
        showShare = true
    }

    // MARK: - Data

    private func load() async {
        do { listing = try store.list(decodedPath: location.apiPath) }
        catch { loadError = "Can't read this folder." }
    }

    private static func meta(size: Int, mtime: String) -> String {
        let bytes = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
        let date = mtime.split(separator: "T").first.map(String.init) ?? ""
        return date.isEmpty ? bytes : "\(bytes) · \(date)"
    }
}

// iOS native share sheet (UIActivityViewController) for sharing local file URLs.
struct ShareSheet: UIViewControllerRepresentable {
    let items: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
