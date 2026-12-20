import SwiftUI
import UniformTypeIdentifiers
import PDFKit

@MainActor
final class Desk: ObservableObject {
    enum Panel { case files, folder, add, destination }
    enum Screen { case library, preview, settings }
    @Published var entries = [Entry]()
    @Published var selected = Set<UUID>()
    @Published var focus: UUID?
    @Published var query = "" {
        didSet {
            if oldValue != query { focus = visible.first?.id }
        }
    }
    @Published var settings = Settings()
    @Published var screen = Screen.library
    @Published var message: String?
    @Published var busy: String?
    @Published var result: Receipt?
    @Published var showPicker = false
    @Published var showReset = false
    @Published var panel = Panel.files
    @Published var exampleMode = false
    @Published private(set) var order: JournalOrder
    private let defaults: UserDefaults?
    private static let orderKey = "journalOrder.v1"

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        self.order = defaults?.data(forKey:Self.orderKey).flatMap {
            try? JSONDecoder().decode(JournalOrder.self,from:$0)
        } ?? JournalOrder()
    }
    @Published var revision = 0
    private var work: URL?
    var current: Entry? { entries.first { $0.id == focus } }
    var visible: [Entry] {
        query.clean.isEmpty ? entries : entries.filter { $0.title.localizedCaseInsensitiveContains(query.clean) || $0.bodyText.localizedCaseInsensitiveContains(query.clean) }
    }
    var batch: [Entry] { entries.filter { selected.contains($0.id) } }
    var positionLabel: String? {
        let rows = visible
        guard let i = rows.firstIndex(where:{ $0.id == focus }) else { return nil }
        return "第 \(i+1) / \(rows.count) 篇"
    }
    var previewStem: String? {
        let chosen = batch
        guard let i = chosen.firstIndex(where: { $0.id == focus }) else { return nil }
        return Exporter.stems(for:chosen)[i]
    }

    func clear() {
        focus = nil; entries.removeAll(); selected.removeAll(); query = ""; exampleMode = false
        screen = .library; result = nil
        if let work { try? Disk.fm.removeItem(at: work) }
        work = nil
    }
    func session() throws -> URL {
        if let work { return work }
        let dir = try Disk.scratch()
        work = dir
        return dir
    }
    func flip(_ item: Entry) {
        if !selected.insert(item.id).inserted { selected.remove(item.id) }
    }
    func flipAll() {
        let visibleIds = Set(visible.map(\.id))
        if visibleIds.isSubset(of:selected) { selected.subtract(visibleIds) }
        else { selected.formUnion(visibleIds) }
    }
    func setOrder(_ value: JournalOrder) {
        guard value != order else { return }
        order = value
        entries = value.ordered(entries)
        // Sorting changes the first visible item, not the checked IDs.
        focus = visible.first?.id
        if let data = try? JSONEncoder().encode(value) { defaults?.set(data,forKey:Self.orderKey) }
    }

    func load(_ status: String, demo: Bool = false, append: Bool = false, picking ids: Set<String>? = nil, using read: @escaping @Sendable (URL) throws -> ImportResult) {
        guard busy == nil else { return }
        busy = status
        Task {
            defer { busy = nil }
            do {
                let dir = try session()
                let loaded = try await Task.detached(priority:.userInitiated) { try read(dir) }.value
                guard !loaded.entries.isEmpty else { throw JournalError(loaded.notices.joined(separator:"\n")) }
                if append, let i = entries.firstIndex(where: { $0.id == focus }) {
                    entries[i].blocks += loaded.entries.flatMap(\.blocks)
                    revision += 1
                } else {
                    if exampleMode && !demo { entries.removeAll(); selected.removeAll() }
                    exampleMode = demo
                    entries = order.ordered(entries + loaded.entries)
                    if let ids {
                        selectSources(ids)
                    } else {
                        selected.formUnion(loaded.entries.map(\.id))
                    }
                    query = ""
                    focus = batch.first?.id ?? entries.first?.id
                    screen = .library
                }
                let issues = loaded.notices + loaded.entries.flatMap { $0.warnings }
                if !issues.isEmpty {
                    message = "有 \(issues.count) 处需要核对：\n" + issues.prefix(5).joined(separator:"\n") + (issues.count > 5 ? "\n其余请在预览中查看。" : "")
                }
            } catch { message = error.localizedDescription }
        }
    }
    func demo() {
        load("正在准备三篇示例…",demo:true) { dir in
            ImportResult(entries:try Example.make(Disk.scratch(in:dir)))
        }
    }
    #if os(macOS)
    @Published var showBrowser = false
    var pendingNotes: [String] = []

    func finishBrowsing() {
        let requested = pendingNotes
        pendingNotes = []
        guard !requested.isEmpty else { return }
        let existing = Set(entries.compactMap(\.notesID))
        let newIDs = requested.filter { !existing.contains($0) }
        let ids = Set(requested)
        if newIDs.isEmpty {
            selectSources(ids)
            query = ""
            focus = entries.first { selected.contains($0.id) }?.id
            return
        }
        load("正在读取选中的 \(newIDs.count) 篇备忘录及附件…",picking:ids) { workspace in
            try NotesBridge.requested(newIDs,in:workspace)
        }
    }

    func notes() { load("正在读取备忘录中选中的日记及附件…",using:{ try NotesBridge.selected(in:$0) }) }
    #else
    func inbox() {
        load("正在导入快捷指令收件箱…") { dir in
            guard Disk.fm.fileExists(atPath:Inbox.url.path) else {
                throw JournalError("收件箱还是空的。请在快捷指令中使用「查找备忘录」→「重复每一项」→「加入拾页收件箱」，传入标题、正文和可用的附件。")
            }
            return try Importer.files([Inbox.url],into:dir)
        }
    }
    #endif
    private func selectSources(_ ids: Set<String>) {
        selected = Set(entries.compactMap { item in
            guard let source = item.notesID, ids.contains(source) else { return nil }
            return item.id
        })
    }
    var folderPicker: Bool { panel == .folder || panel == .destination }
    var contentTypes: [UTType] {
        if folderPicker { return [.folder] }
        if panel == .add { return [.image,.movie,.video] }
        return [.plainText,.text,.image,.movie,.video, UTType(filenameExtension:"md") ?? .plainText]
    }
    func pick(_ kind: Panel) {
        panel = kind
        #if os(macOS)
        let dialog = NSOpenPanel()
        dialog.canChooseDirectories = folderPicker
        dialog.canChooseFiles = !folderPicker
        dialog.canCreateDirectories = kind == .destination
        dialog.allowsMultipleSelection = !folderPicker
        if !folderPicker { dialog.allowedContentTypes = contentTypes }
        dialog.prompt = kind == .destination ? "导出到这里" : "导入"
        dialog.message = kind == .destination ? "将新建独立的「拾页」文件夹，保留原始附件。" : (folderPicker ? "选择含 Markdown 和附件的文件夹" : "多选多篇日记，或一篇正文和多张照片")
        dialog.begin { [weak self] response in
            if response == .OK { self?.received(.success(dialog.urls)) }
        }
        #else
        showPicker = true
        #endif
    }
    func received(_ choice: Result<[URL],Error>) {
        do {
            let urls = try choice.get()
            guard let first = urls.first else { return }
            if panel == .destination { export(to:first); return }
            load("正在整理文字与附件…",append:panel == .add) { dir in try Importer.files(urls,into:dir) }
        } catch {
            if (error as NSError).code != NSUserCancelledError { message = error.localizedDescription }
        }
    }
    func export(to destination: URL) {
        guard busy == nil else { return }
        let picked = batch, options = settings
        busy = "准备导出…"
        Task {
            defer { busy = nil }
            do {
                result = try await Exporter.run(picked,settings:options,in:destination) { status in
                    Task { @MainActor in if self.busy != nil { self.busy = status } }
                }
            } catch { message = error.localizedDescription }
        }
    }
}
