#if os(macOS)
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Only the temporary picker owns this title index. A row's identity is Notes'
// persistent ID; a title or a visual list offset is never used to fetch a note.
struct NotesCatalog: Sendable {
    struct Item: Identifiable, Sendable, JournalItem {
        let id: String
        let folderID: String
        let account: String
        let path: String
        let title: String
        let locked: Bool
        let createdAt: Date?
        let modifiedAt: Date?
    }
    struct Folder: Identifiable, Sendable {
        let id: String
        let account: String
        let path: String
        var count: Int
    }

    private(set) var items = [Item]()
    private(set) var folders = [Folder]()
    private(set) var skipped = 0
    var folderID: String?
    var query = ""
    var selectedOnly = false
    private(set) var selected = Set<String>()

    init() {}
    init(data: Data) throws {
        guard let rows = try PropertyListSerialization.propertyList(from:data,format:nil) as? [[Any]] else {
            throw JournalError("目录格式异常，请刷新备忘录列表。")
        }
        var seen = Set<String>()
        var groups = [String:Folder]()
        for values in rows {
            guard (values.count == 6 || values.count == 8),
                  let row = Array(values.prefix(6)) as? [String], !row[0].isEmpty, !row[1].isEmpty, ["0","1"].contains(row[5]) else {
                skipped += 1
                continue
            }
            guard seen.insert(row[0]).inserted else { continue }
            let locked = row[5] == "1"
            let title = locked ? "已锁定的备忘录" : (row[4].clean.isEmpty ? "未命名备忘录" : row[4].clean)
            items.append(Item(id:row[0],folderID:row[1],account:row[2],path:row[3],title:title,locked:locked,
                              createdAt:!locked && values.count == 8 ? values[6] as? Date : nil,
                              modifiedAt:!locked && values.count == 8 ? values[7] as? Date : nil))
            groups[row[1],default:Folder(id:row[1],account:row[2],path:row[3],count:0)].count += 1
        }
        folders = groups.values.sorted {
            ($0.account + "/" + $0.path).localizedStandardCompare($1.account + "/" + $1.path) == .orderedAscending
        }
    }

    mutating func sort(by order: JournalOrder) {
        items = order.ordered(items)
    }
    var visible: [Item] {
        let needle = query.clean
        return items.filter { item in
            if selectedOnly { return selected.contains(item.id) }
            return (folderID == nil || item.folderID == folderID)
                && (needle.isEmpty || item.title.localizedCaseInsensitiveContains(needle))
        }
    }
    var requestedIDs: [String] {
        items.compactMap { !($0.locked) && selected.contains($0.id) ? $0.id : nil }
    }
    mutating func toggle(_ item: Item) {
        guard !item.locked else { return }
        if !selected.insert(item.id).inserted { selected.remove(item.id) }
    }
    mutating func toggleVisible() {
        let ids = Set(visible.filter { !$0.locked }.map(\.id))
        if ids.isSubset(of:selected) { selected.subtract(ids) }
        else { selected.formUnion(ids) }
    }
    mutating func clear() { selected.removeAll(); selectedOnly = false }
    mutating func refresh(_ updated: NotesCatalog) {
        let remaining = selected.intersection(updated.items.filter { !$0.locked }.map(\.id))
        let oldFolder = folderID
        let oldQuery = query
        self = updated
        selected = remaining
        folderID = folders.contains { $0.id == oldFolder } ? oldFolder : nil
        query = oldQuery
    }
}


enum NotesBridge {
    // Index only folder metadata, titles, persistent IDs, dates and lock flags. No
    // body, preview text or media queries until the user confirms a selection.
    static let catalogScript = """
    use framework "Foundation"
    use scripting additions
    on listFolder(f, acctName, prefixPath, seenFolders, outputRows)
        tell application "Notes"
            set folderID to (get id of f) as text
            if seenFolders contains folderID then return
            set end of seenFolders to folderID
            set folderLabel to (get name of f) as text
            if folderLabel is in {"Recently Deleted", "最近删除", "最近刪除"} then return
            set folderPath to prefixPath & folderLabel
            try
                set folderRows to {}
                set noteIDs to (get id of every note of f)
                set titlesList to (get name of every note of f)
                set lockList to (get password protected of every note of f)
                if (count of noteIDs) is not (count of titlesList) then error "list changed"
                if (count of noteIDs) is not (count of lockList) then error "list changed"
                set createdList to (get creation date of every note of f)
                set updatedList to (get modification date of every note of f)
                if (count of createdList) is not (count of noteIDs) then error "list changed"
                if (count of updatedList) is not (count of noteIDs) then error "list changed"
                if noteIDs is not equal to (get id of every note of f) then error "list changed"
                repeat with k from 1 to count of noteIDs
                    set keyText to (item k of noteIDs) as text
                    if item k of lockList is false then
                        set createdStamp to ""
                        set modifiedStamp to ""
                        if (item k of createdList) is not missing value then set createdStamp to item k of createdList
                        if (item k of updatedList) is not missing value then set modifiedStamp to item k of updatedList
                        set end of folderRows to {keyText, folderID, acctName, folderPath, (item k of titlesList) as text, "0", createdStamp, modifiedStamp}
                    else
                        set end of folderRows to {keyText, folderID, acctName, folderPath, "", "1"}
                    end if
                end repeat
            on error
                set folderRows to {}
                repeat with n in (get notes of f)
                    try
                        set keyText to (get id of n) as text
                        if (get password protected of n) is false then
                            set createdStamp to ""
                            set modifiedStamp to ""
                            try
                                set createdStamp to (get creation date of n)
                                if createdStamp is missing value then set createdStamp to ""
                            end try
                            try
                                set modifiedStamp to (get modification date of n)
                                if modifiedStamp is missing value then set modifiedStamp to ""
                            end try
                            set end of folderRows to {keyText, folderID, acctName, folderPath, (get name of n) as text, "0", createdStamp, modifiedStamp}
                        else
                            set end of folderRows to {keyText, folderID, acctName, folderPath, "", "1"}
                        end if
                    on error
                        set end of folderRows to {""}
                    end try
                end repeat
            end try
            repeat with oneRow in folderRows
                set end of outputRows to contents of oneRow
            end repeat
            repeat with subFolder in (get folders of f)
                try
                    my listFolder(contents of subFolder, acctName, folderPath & " / ", seenFolders, outputRows)
                on error
                    set end of outputRows to {""}
                end try
            end repeat
        end tell
    end listFolder

    on run argv
        set outputRows to {}
        set seenFolders to {}
        with timeout of 180 seconds
            tell application "Notes"
                set allAccounts to (get accounts)
                repeat with acct in allAccounts
                    try
                        set acctName to (get name of acct) as text
                        repeat with parentFolder in (get folders of acct)
                            try
                                my listFolder(contents of parentFolder, acctName, "", seenFolders, outputRows)
                            on error
                                set end of outputRows to {""}
                            end try
                        end repeat
                    on error
                        set end of outputRows to {""}
                    end try
                end repeat
            end tell
        end timeout
        set rowsArray to current application's NSArray's arrayWithArray:outputRows
        set didWrite to rowsArray's writeToFile:((item 1 of argv) & "/catalog.plist") atomically:true
        if not (didWrite as boolean) then error "目录写入失败"
    end run
    """


    // argv is an app-created temporary directory. No note or file name becomes script code.
    static let script = """
    use framework "Foundation"
    use scripting additions
    on run argv
        set basePath to (item 1 of argv) & "/"
        set recordsList to {}
        set serialNo to 0
        set byID to ((item 2 of argv) is "ids")
        if byID then
            set requestList to current application's NSArray's arrayWithContentsOfFile:(basePath & "request.plist")
            if requestList is missing value then error "读取请求为空"
            set pickedNotes to requestList as list
            if pickedNotes is {} then error "请先选择备忘录"
        else if (item 2 of argv) is "selection" then
            tell application "Notes" to set pickedNotes to selection
        else
            error "导入来源无效"
        end if
        tell application "Notes"
            repeat with requestedItem in pickedNotes
                try
                    if byID then
                        set wantedID to (contents of requestedItem) as text
                        set picked to (get note id wantedID)
                        if ((get id of picked) as text) is not wantedID then error "备忘录已变更，请刷新列表。"
                    else
                        set picked to contents of requestedItem
                        set wantedID to (get id of picked) as text
                    end if
                    if (get password protected of picked) is not false then
                        set end of recordsList to {"已跳过一篇锁定的备忘录", "", "", {}}
                    else
                        set createdStamp to ""
                        set modifiedStamp to ""
                        try
                            set createdStamp to (get creation date of picked)
                            if createdStamp is missing value then set createdStamp to ""
                        end try
                        try
                            set modifiedStamp to (get modification date of picked)
                            if modifiedStamp is missing value then set modifiedStamp to ""
                        end try
                        set heading to name of picked as text
                        set markup to body of picked as text
                        set mediaRows to {}
                        repeat with att in (get attachments of picked)
                            set serialNo to serialNo + 1
                            set token to "media-" & (serialNo as text)
                            set cidText to ""
                            set refText to ""
                            set labelText to ""
                            try
                                set cidValue to content identifier of att
                                if cidValue is not missing value then set cidText to cidValue as text
                            end try
                            try
                                set refValue to id of att
                                if refValue is not missing value then set refText to refValue as text
                            end try
                            try
                                set fname to name of att
                                if fname is not missing value then set labelText to fname as text
                            end try
                            set errText to ""
                            try
                                set dest to basePath & token
                                with timeout of 180 seconds
                                    save att in POSIX file dest
                                end timeout
                            on error msg
                                set errText to msg
                            end try
                            set end of mediaRows to {cidText, labelText, token, errText, refText}
                        end repeat
                        set end of recordsList to {"", heading, markup, mediaRows, wantedID, createdStamp, modifiedStamp}
                    end if
                on error msg
                    set end of recordsList to {msg, "", "", {}}
                end try
            end repeat
        end tell
        set rowsArray to current application's NSArray's arrayWithArray:recordsList
        set didWrite to rowsArray's writeToFile:(basePath & "result.plist") atomically:true
        if not (didWrite as boolean) then error "读取结果写入失败"
    end run
    """

    static func catalog() async throws -> NotesCatalog {
        let folder = try Disk.scratch()
        defer { try? Disk.fm.removeItem(at:folder) }
        let process = Process()
        return try await withTaskCancellationHandler(operation: {
            try Task.checkCancellation()
            try run(catalogScript, in:folder, process:process)
            try Task.checkCancellation()
            return try NotesCatalog(data:Data(contentsOf:folder.appendingPathComponent("catalog.plist")))
        }, onCancel: {
            if process.isRunning { process.terminate() }
        })
    }

    static func selected(in workspace: URL) throws -> ImportResult {
        let folder = try Disk.scratch(in:workspace)
        try run(script,in:folder,mode:"selection")
        return try decode(folder)
    }

    // Pass IDs as plist data, not source code or command-line arguments. A
    // missing request or stale ID must never fall back to the Notes selection.
    static func requested(_ ids: [String], in workspace: URL) throws -> ImportResult {
        let folder = try Disk.scratch(in:workspace)
        let request = folder.appendingPathComponent("request.plist")
        try writeRequest(ids,to:request)
        defer { try? Disk.fm.removeItem(at:request) }
        try run(script,in:folder,mode:"ids")
        return try decode(folder,expected:Set(ids))
    }

    static func writeRequest(_ ids: [String], to url: URL) throws {
        guard !ids.isEmpty, ids.allSatisfy({ !$0.clean.isEmpty }), Set(ids).count == ids.count else {
            throw JournalError("请重新勾选要导出的备忘录。")
        }
        try PropertyListSerialization.data(fromPropertyList:ids,format:.xml,options:0).write(to:url,options:.atomic)
    }

    private static func run(_ source: String, in folder: URL, mode: String = "catalog", process: Process = Process()) throws {
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:"/usr/bin/osascript")
        process.arguments = ["-e",source,folder.path,mode]
        process.standardError = pipe
        try process.run()
        if Task.isCancelled && process.isRunning { process.terminate() }
        let error = String(decoding:pipe.fileHandleForReading.readDataToEndOfFile(),as:UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            if error.contains("-1743") || error.contains("-1744") {
                throw JournalError("请在「系统设置 → 隐私与安全性 → 自动化」中允许拾页访问备忘录，然后重试。")
            }
            if error.contains("-1712") { throw JournalError("备忘录响应超时，请等待同步完成后重试。") }
            throw JournalError("读取备忘录失败。\(error.clean)")
        }
    }


    static func decode(_ folder: URL, expected: Set<String>? = nil) throws -> ImportResult {
        let resultURL = folder.appendingPathComponent("result.plist")
        let data = try Data(contentsOf: resultURL)
        defer { try? Disk.fm.removeItem(at:resultURL) }
        guard let rows = try PropertyListSerialization.propertyList(from: data, format: nil) as? [[Any]], !rows.isEmpty else {
            throw JournalError("请先在备忘录的列表中按住 ⌘ 或 ⇧ 选中一篇或多篇日记，再返回拾页。")
        }
        var result = ImportResult()
        var received = Set<String>()
        for row in rows {
            guard row.count >= 4, let status = row[0] as? String, let title = row[1] as? String,
                  let html = row[2] as? String, let items = row[3] as? [[String]] else {
                result.notices.append("有一篇日记格式异常"); continue
            }
            guard status.isEmpty else { result.notices.append(status); continue }
            let sourceID = row.count > 4 ? row[4] as? String : nil
            if let expected {
                guard let sourceID, expected.contains(sourceID), received.insert(sourceID).inserted else {
                    result.notices.append("目录已变化，已跳过未选中或重复的笔记。"); continue
                }
            }
            var attachments = [Importer.Attachment]()
            for item in items where item.count >= 4 {
                let reference = item.count > 4 ? item[4] : ""
                var label = item[1].isEmpty ? item[2] : item[1].safeName
                let saved = folder.appendingPathComponent(item[2].safeName)
                let size = try? saved.resourceValues(forKeys: [.fileSizeKey]).fileSize
                if (size ?? 0) > 0 {
                    if (label as NSString).pathExtension.isEmpty {
                        if let src = CGImageSourceCreateWithURL(saved as CFURL, nil),
                           let type = CGImageSourceGetType(src), let ext = UTType(type as String)?.preferredFilenameExtension {
                            label += "." + ext
                        } else if let handle = try? FileHandle(forReadingFrom:saved) {
                            defer { try? handle.close() }
                            if let header = try? handle.read(upToCount:12), header.count == 12,
                               String(decoding:header[4..<8],as:UTF8.self) == "ftyp" {
                                let brand = String(decoding:header[8..<12],as:UTF8.self)
                                if brand == "qt  " { label += ".mov" }
                                else if ["isom","mp41","mp42","avc1","M4V "].contains(brand) { label += ".mp4" }
                            }
                        }
                    }
                    let named = try Disk.scratch(in: folder).appendingPathComponent(label)
                    try Disk.fm.moveItem(at: saved, to: named)
                    attachments.append(.init(cid: item[0], block: .media(Medium(file: named)), reference: reference))
                } else {
                    attachments.append(.init(cid: item[0], block: .missing("未能保存 \(label)，请检查 iCloud 下载状态。\(item[3])"), reference: reference))
                }
            }
            var entry = Importer.apple(title:title,html:html,attachments:attachments)
            entry.notesID = sourceID
            if row.count >= 7 {
                entry.createdAt = row[5] as? Date
                entry.modifiedAt = row[6] as? Date
            }
            result.entries.append(entry)
        }
        if let expected, rows.count < expected.count {
            result.notices.append("部分笔记已移走或尚未同步，请刷新列表。")
        }
        return result
    }
}
#endif
