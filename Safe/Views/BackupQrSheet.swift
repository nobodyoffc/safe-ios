import SwiftUI
import FCUI

/// How much one QR code carries. Fewer bytes make larger modules that an
/// older phone or a dim screen reads first time; more bytes mean fewer
/// codes to scan. The same three steps as Safe for Mac; the pick is kept.
enum QrDensity: Int, CaseIterable, Identifiable {
    case easy = 200
    case standard = 400
    case dense = 800

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .easy: return String(localized: "Easy (\(String(rawValue)) B)")
        case .standard: return String(localized: "Standard (\(String(rawValue)) B)")
        case .dense: return String(localized: "Dense (\(String(rawValue)) B)")
        }
    }

    static let storageKey = "qr.density"
}

/// One QR code of an export: which item it belongs to and which part of it.
struct BackupQrPage: Equatable {
    var text: String
    var item: Int
    var itemCount: Int
    var label: String
    var fileTag: String?
    var part: Int
    var partCount: Int

    /// An export's items as codes, every item starting on a code of its
    /// own, so a lost or misordered code costs only its own item. The
    /// header's `qrCodes` is filled with the total, as Android and Mac do;
    /// its own length depends on that number, so the count is settled by
    /// running again until it holds (once, in practice).
    static func pages(_ items: [ExportItem], capacity: Int) -> [BackupQrPage] {
        func build(_ qrCodes: Int?) -> [BackupQrPage] {
            items.enumerated().flatMap { index, item -> [BackupQrPage] in
                let json = qrCodes.flatMap { item.header?.json(qrCodes: $0) } ?? item.json
                let parts = QrCoder.splitContent(json, capacity: capacity)
                return parts.enumerated().map { part, text in
                    BackupQrPage(text: text, item: index, itemCount: items.count, label: item.label,
                                 fileTag: item.fileTag, part: part, partCount: parts.count)
                }
            }
        }
        var pages = build(nil)
        guard items.contains(where: { $0.header != nil }) else { return pages }
        for _ in 0 ..< 4 {
            let next = build(pages.count)
            if next.count == pages.count { return next }
            pages = next
        }
        return pages
    }

    /// `keys_03_FID.png`, `keys_03_FID_p2.png`: numbered so that a folder
    /// sorted by name is in scan order.
    static func fileNames(_ pages: [BackupQrPage], base: String) -> [String] {
        let width = String(max(pages.last.map { $0.item + 1 } ?? 1, 1)).count
        return pages.map { page in
            var name = base + "_" + String(repeating: "0", count: max(0, width - String(page.item + 1).count))
                + String(page.item + 1)
            if let tag = page.fileTag?.filter({ $0.isLetter || $0.isNumber }), !tag.isEmpty { name += "_" + tag }
            if page.partCount > 1 { name += "_p" + String(page.part + 1) }
            return name + ".png"
        }
    }
}

/// An export as QR codes, item by item: "Item 3 of 12 · label" under each
/// code, "Part 1 of 2" when an item spans codes, and a density choice.
/// The codes hold the export's text and nothing else, so any Safe reads
/// them.
struct BackupQrSheet: View {
    let title: String
    let items: [ExportItem]
    var unencrypted = false
    /// Saved PNGs are named after it: "keys", "secrets", "multisigs".
    var fileBase = "qr"

    @Environment(\.dismiss) private var dismiss
    @AppStorage(QrDensity.storageKey) private var densityBytes = QrDensity.standard.rawValue
    @State private var page = 0
    @State private var note: String?

    private var density: Binding<QrDensity> {
        Binding(get: { QrDensity(rawValue: densityBytes) ?? .standard },
                set: { densityBytes = $0.rawValue; page = 0; note = nil })
    }

    var body: some View {
        let pages = BackupQrPage.pages(items, capacity: density.wrappedValue.rawValue)
        let index = min(page, max(pages.count - 1, 0))
        ScrollView {
            VStack(spacing: 10) {
                Text(title).font(.title3.bold())
                Text("\(String(items.count)) items in \(String(pages.count)) codes. Each item starts on its own code, so a lost code loses only that item.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                ChoiceChips("Density", selection: density,
                            options: QrDensity.allCases.map { ($0, $0.title) })
                if unencrypted, pages.contains(where: { $0.partCount > 1 }) {
                    Text("Not encrypted, and some items span several codes: if a middle code is lost, that item imports cut short without warning. Keep every code, or pick Dense.")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("qr.unencryptedSplit")
                }
                if pages.indices.contains(index) {
                    code(pages[index])
                    caption(pages[index])
                    pager(index: index, count: pages.count)
                }
                if let note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .sheetFrame(width: 480, height: 720)
        .bottomBar(back: { dismiss() }) {
            Button { Task { await save(pages) } } label: { Label("Save all", systemImage: "square.and.arrow.down") }
                .disabled(pages.isEmpty)
        }
    }

    private func code(_ page: BackupQrPage) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white)
            if let image = try? QrCoder.makeImage(for: page.text) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .padding(10)
            }
        }
        .frame(width: 300, height: 300)
        .accessibilityIdentifier("qr.code")
    }

    @ViewBuilder
    private func caption(_ page: BackupQrPage) -> some View {
        Text("Item \(String(page.item + 1)) of \(String(page.itemCount)) · \(page.label)")
            .font(.callout.weight(.medium))
            .lineLimit(1)
            .truncationMode(.middle)
            .accessibilityIdentifier("qr.item")
        if page.partCount > 1 {
            Text("Part \(String(page.part + 1)) of \(String(page.partCount)) of this item — scan all its parts, in order.")
                .font(.caption)
                .foregroundStyle(.orange)
                .multilineTextAlignment(.center)
        }
    }

    private func pager(index: Int, count: Int) -> some View {
        HStack(spacing: 18) {
            Button { page = index - 1 } label: { Image(systemName: "chevron.left").font(.title3) }
                .disabled(index == 0)
                .accessibilityLabel(Text("Previous code"))
            Text("Code \(String(index + 1)) of \(String(count))")
                .font(.callout.monospacedDigit())
                .accessibilityIdentifier("qr.codeIndex")
            Button { page = index + 1 } label: { Image(systemName: "chevron.right").font(.title3) }
                .disabled(index >= count - 1)
                .accessibilityLabel(Text("Next code"))
                .accessibilityIdentifier("qr.next")
        }
        .opacity(count > 1 ? 1 : 0)
    }

    /// The PNGs go to a scratch folder first: iOS exports files that exist.
    private func save(_ pages: [BackupQrPage]) async {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("qr-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var urls: [URL] = []
        for (page, name) in zip(pages, BackupQrPage.fileNames(pages, base: fileBase)) {
            guard let image = try? QrCoder.makeImage(for: page.text), let png = QrCoder.pngData(image) else { continue }
            let url = dir.appendingPathComponent(name)
            if (try? png.write(to: url)) != nil { urls.append(url) }
        }
        guard urls.count == pages.count else {
            note = String(localized: "Save failed: the images could not be written.")
            return
        }
        if await FilePanel.save(filesAt: urls) {
            note = String(localized: "Saved \(String(urls.count)) images")
        }
    }
}

/// Under an import box: how many of a backup's items the scanned text
/// holds so far, and whether the last one waits for its next code.
struct BackupScanProgress: View {
    let text: String

    var body: some View {
        let progress = JsonObjects.progress(text)
        if let declared = progress.declared, declared > 0 || progress.partial {
            Text(line(progress, declared: declared))
                .font(.caption)
                .foregroundStyle(progress.items >= declared && !progress.partial ? Color.secondary : Color.orange)
                .accessibilityIdentifier("import.progress")
        } else if progress.partial {
            Text("The last item needs its next part.")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    private func line(_ progress: JsonObjects.Progress, declared: Int) -> String {
        let read = String(localized: "\(String(progress.items)) of \(String(declared)) items read")
        return progress.partial ? read + " · " + String(localized: "the last item needs its next part") : read
    }
}

extension JsonObjects {
    /// Appends a scanned code to a backup being put together, or replaces
    /// whatever else the box held.
    static func appendScanned(_ current: String, _ scanned: String) -> String {
        current.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{")
            ? current + scanned
            : scanned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A scanned code added to an unfinished JSON object, which a request
    /// split over several codes is until its last part; otherwise the code
    /// replaces the box. The parts are joined as they are, untrimmed: a cut
    /// may fall on a space inside a string.
    static func appendPart(_ current: String, _ scanned: String) -> String {
        isUnfinishedJson(current) ? current + scanned : scanned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Text that starts a JSON object but does not parse yet.
    static func isUnfinishedJson(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.hasPrefix("{") && fields(trimmed) == nil
    }

    /// "Imported 9 of 10 items…" when a header promised more than came in.
    static func shortfall(_ text: String, imported: Int) -> String? {
        guard let declared = declaredItems(text), declared > imported else { return nil }
        return String(localized: "Imported \(String(imported)) of \(String(declared)) items — the rest were missing or unreadable. Scan their codes and import again.")
    }
}
