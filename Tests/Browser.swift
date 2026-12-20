import Foundation

// Standalone test of the real catalog parser, filters and request boundary.
// No Apple events are sent to a user's Notes library.
@main
struct BrowserTests {
    static func main() throws {
        let source = [
            ["a","folder1","iCloud","日记 / 2024","2024.5.14","0"],
            ["b","folder1","iCloud","日记 / 2024","2024.5.15","0"],
            ["c","folder2","我的 Mac","旅行","2024.5.14","0"],
            ["d","folder2","我的 Mac","旅行","锁定标题","1"],
            ["e","folder2","我的 Mac","旅行","行李清单","0"],
            ["a","folder1","iCloud","日记 / 2024","2024.5.14","0"],
            [""]
        ]
        func catalog(_ rows: [[String]]) throws -> NotesCatalog {
            try NotesCatalog(data:PropertyListSerialization.data(fromPropertyList:rows,format:.xml,options:0))
        }
        var model = try catalog(source)
        precondition(model.items.count == 5 && model.skipped == 1 && model.folders.count == 2)
        precondition(model.requestedIDs.isEmpty && model.items[3].title != "锁定标题")
        model.toggle(model.items[3])
        precondition(model.requestedIDs.isEmpty)
        model.query = "2024.5"
        model.folderID = "folder1"
        model.toggleVisible()
        precondition(model.requestedIDs == ["a","b"])
        model.folderID = "folder2"
        model.toggleVisible()
        precondition(model.requestedIDs == ["a","b","c"])
        model.query = "行李"
        model.selectedOnly = true
        precondition(model.visible.count == 3)
        model.toggle(model.items[1])
        precondition(model.requestedIDs == ["a","c"])
        let ids = model.requestedIDs

        let dir = try Disk.scratch()
        defer { try? Disk.fm.removeItem(at:dir) }
        let request = dir.appendingPathComponent("request.plist")
        try NotesBridge.writeRequest(ids,to:request)
        let saved = try PropertyListSerialization.propertyList(from:Data(contentsOf:request),format:nil) as? [String]
        precondition(saved == ["a","c"])
        do { try NotesBridge.writeRequest([],to:request); preconditionFailure("empty request") }
        catch is JournalError {}
        let rows: [[Any]] = [
            ["","2024.5.14","<div>正文甲</div>",[],"a"],
            ["","2024.5.14","<div>正文乙</div>",[],"c"],
            ["","未选中","<div>不应导入</div>",[],"b"],
            ["","重复","<div>不应重复</div>",[],"a"],
            ["已锁定","","",[]]
        ]
        let resultFile = dir.appendingPathComponent("result.plist")
        try PropertyListSerialization.data(fromPropertyList:rows,format:.xml,options:0).write(to:resultFile)
        let decoded = try NotesBridge.decode(dir,expected:Set(ids))
        precondition(decoded.entries.compactMap(\.notesID) == ids && decoded.notices.count == 3)
        precondition(decoded.entries.map(\.bodyText) == ["正文甲","正文乙"])
        precondition(!Disk.fm.fileExists(atPath:resultFile.path))
        var changed = source
        changed[2][5] = "1"
        model.refresh(try catalog(changed))
        precondition(model.requestedIDs == ["a"])
        model.clear()
        model.folderID = nil; model.query = ""
        model.toggleVisible()
        precondition(model.requestedIDs == ["a","b","e"])
        precondition(!NotesBridge.catalogScript.contains("body of") && !NotesBridge.catalogScript.contains("attachments of"))
        precondition(NotesBridge.script.contains("get note id wantedID"))
        print("\(CommandLine.arguments[1]) picker=2/2")
    }
}
