import Foundation
import PDFKit

@main
struct Ordering {
    @MainActor static func main() async throws {
        let suite = "Shiye.order.test."+UUID().uuidString
        let prefs = UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        let desk = Desk(defaults:prefs)
        defer { desk.clear() }
        precondition(desk.order == JournalOrder(field:.diary,ascending:false))
        let dir = try Disk.scratch()
        defer { try? Disk.fm.removeItem(at:dir) }
        func plist(_ rows: [[Any]]) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList:rows,format:.xml,options:0)
        }
        let early = Date(timeIntervalSince1970:1715600000)
        let mid = early.addingTimeInterval(900)
        let late = mid.addingTimeInterval(900)
        let end = late.addingTimeInterval(900)
        let names = ["2023.5.12","2024.5.31","2024.5.9"]
        let catalogData: [[Any]] = [
            ["a","f","本机","日记",names[0],"0",mid,end],
            ["b","f","本机","日记",names[1],"0",early,mid],
            ["c","f","本机","日记",names[2],"0",late,late],
            ["d","f","本机","日记","锁定","1",late,end]
        ]
        var catalog = try NotesCatalog(data:plist(catalogData))
        precondition(catalog.items.last?.modifiedAt == nil)
        catalog.toggleVisible()
        let returned = catalogData.prefix(3).map { r -> [Any] in ["",r[4],"<div>样本</div>",[Any](),r[0],r[6],r[7]] }
        try plist(returned).write(to:dir.appendingPathComponent("result.plist"))
        let result = try NotesBridge.decode(dir,expected:Set(["a","b","c"]))
        precondition(result.entries.count == 3 && result.entries[0].modifiedAt == end)
        desk.load("模拟导入") { _ in result }
        while desk.busy != nil { try await Task.sleep(nanoseconds:5_000_000) }
        precondition(desk.current?.title == "2024.5.31")
        let allIDs = desk.selected
        for (field,ascendingIDs) in [(JournalOrder.Field.diary,["a","c","b"]),(.created,["b","a","c"]),(.modified,["b","c","a"]),(.title,["a","c","b"])] {
            for up in [true,false] {
                let order = JournalOrder(field:field,ascending:up)
                desk.setOrder(order)
                catalog.sort(by:order)
                let ids = up ? ascendingIDs : Array(ascendingIDs.reversed())
                precondition(catalog.requestedIDs == ids && desk.batch.compactMap(\.notesID) == ids)
                precondition(desk.current?.notesID == ids[0] && desk.selected == allIDs)
                precondition(desk.positionLabel == "第 1 / 3 篇" && Desk(defaults:prefs).order == order)
            }
        }
        let natural = ["项目10","项目2","项目1"].map { Entry(title:$0,blocks:[]) }
        precondition(JournalOrder(field:.title,ascending:true).ordered(natural).map(\.title) == ["项目1","项目2","项目10"])
        let titles = ["2024.5.12","旧日 2023年11月20日","2024-05-02","2024/10/9","2024.2.29","2023.2.29","无日期","2024.4.31"]
        let pages = titles.map { Entry(title:$0,blocks:[]) }
        let sortedTitles = [1,4,2,0,3].map { titles[$0] }
        for up in [true,false] {
            let arranged = JournalOrder(field:.diary,ascending:up).ordered(pages)
            precondition(Array(arranged.prefix(5).map(\.title)) == (up ? sortedTitles : Array(sortedTitles.reversed())))
            let unknown = JournalOrder(field:.modified,ascending:up).ordered([pages[1]]+result.entries)
            precondition(unknown.last?.id == pages[1].id)
        }
        let duplicates = [Entry(title:"同名",blocks:[],modifiedAt:mid),Entry(title:"同名",blocks:[],modifiedAt:mid)]
        precondition(JournalOrder(field:.modified).ordered(duplicates).map(\.id) == duplicates.map(\.id))
        desk.flip(desk.entries.first { $0.notesID == "b" }!)
        let checked = desk.selected
        desk.query = "2024."
        desk.setOrder(JournalOrder(field:.modified,ascending:false))
        precondition(desk.current?.notesID == "c" && desk.selected == checked && desk.visible.count == 2)
        desk.query = "没有这个标题"
        desk.setOrder(JournalOrder(field:.created,ascending:false))
        precondition(desk.current == nil && desk.selected == checked)
        desk.query = ""
        precondition(desk.current?.notesID == "c")
        desk.selected = allIDs
        desk.setOrder(JournalOrder(field:.modified,ascending:false))
        let out = try await Exporter.run(desk.batch,settings:Settings(merged:true),in:dir)
        let pdf = PDFDocument(url:out.folder.appendingPathComponent("日记合订本.pdf"))!
        precondition(pdf.pageCount == 3)
        for (i,title) in [names[0],names[2],names[1]].enumerated() {
            precondition(pdf.page(at:i)?.string?.contains(title) == true)
        }
        let txt = dir.appendingPathComponent("一.txt")
        let md = dir.appendingPathComponent("二.md")
        for (url,time) in [(txt,end),(md,mid)] {
            try "模拟正文".write(to:url,atomically:true,encoding:.utf8)
            try Disk.fm.setAttributes([.modificationDate:time],ofItemAtPath:url.path)
        }
        let imported = try Importer.files([txt,md],into:dir).entries
        precondition(imported.count == 2 && imported.allSatisfy { $0.createdAt != nil })
        precondition(desk.order.ordered(imported).compactMap(\.modifiedAt) == [end,mid])
        print("ORDER_OK modes=4 directions=2 dates=ok selection=ok preview=ok settings=ok notes=ok files=ok merged=3/3")
    }
}
