import Foundation
import PDFKit
import AVFoundation
import CoreVideo

@main
struct Checks {
    static func expect(_ check: Bool, _ label: String) throws {
        if !check { throw JournalError("FAIL: "+label) }
    }
    static func movie(_ url: URL, image: CGImage) async throws {
        let w = 960, h = 640
        let writer = try AVAssetWriter(url:url,fileType:.mov)
        let track = AVAssetWriterInput(mediaType:.video,outputSettings:[
            AVVideoCodecKey:AVVideoCodecType.h264,AVVideoWidthKey:w,AVVideoHeightKey:h])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput:track,sourcePixelBufferAttributes:[
            kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String:w,kCVPixelBufferHeightKey as String:h])
        writer.add(track)
        try expect(writer.startWriting(),"movie start")
        writer.startSession(atSourceTime:.zero)
        for i in 0..<12 {
            while !track.isReadyForMoreMediaData {
                if writer.status == .failed { throw writer.error! }
                try await Task.sleep(nanoseconds:10_000_000)
            }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil,adaptor.pixelBufferPool!,&buffer)
            guard let buffer else { throw JournalError("test video buffer") }
            CVPixelBufferLockBaseAddress(buffer,[])
            let context = CGContext(data:CVPixelBufferGetBaseAddress(buffer),width:w,height:h,bitsPerComponent:8,
                bytesPerRow:CVPixelBufferGetBytesPerRow(buffer),space:CGColorSpaceCreateDeviceRGB(),
                bitmapInfo:CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)!
            context.draw(image,in:CGRect(x:-i*2,y:0,width:w+24,height:h))
            CVPixelBufferUnlockBaseAddress(buffer,[])
            try expect(adaptor.append(buffer,withPresentationTime:CMTime(value:Int64(i),timescale:12)),"encode movie")
        }
        track.markAsFinished()
        await writer.finishWriting()
        try expect(writer.status == .completed,"finish movie")
    }
    static func main() async throws {
        let fm = Disk.fm
        let cwd = URL(fileURLWithPath:fm.currentDirectoryPath)
        let scope = try Disk.scratch(in:cwd.appendingPathComponent("tmp"))
        defer { try? fm.removeItem(at:scope) }
        let input = scope.appendingPathComponent("input")
        let clipDir = input.appendingPathComponent("Attachments")
        try Disk.create(clipDir)
        var source = "# 2026.10.18\n\n清晨从老码头上船。天还没亮透，湖上只看得见几座小岛。原本只想拍一张，等到夕阳落下时，已经拍下了十五张照片。\n\n"
        for i in 1...15 {
            let url = clipDir.appendingPathComponent("湖上 \(i).jpg")
            let dims = i == 1 ? (4032,3024) : (i%5 == 0 ? (1600,2400) : (2400,1600))
            try Example.landscape(url,variant:i-1,width:dims.0,height:dims.1)
            source += "![湖上](Attachments/湖上%20\(i).jpg)\n\n"
            if i == 5 { source += "风停了，水面像一面镜子。\n\n" }
        }
        let first = clipDir.appendingPathComponent("湖上 1.jpg")
        let movieFile = clipDir.appendingPathComponent("落日.mov")
        try await movie(movieFile,image:Pictures.read(first,maxEdge:1024)!)
        source += "最后一束光落在水上，我录下了回程的片刻。\n\n[一段视频](Attachments/落日.mov)\n"
        try source.write(to:input.appendingPathComponent("湖上.md"),atomically:true,encoding:.utf8)
        try "# 2026.10.18\n\n同名日记也要保留 <script> & 更多。\n".write(to:input.appendingPathComponent("另记.md"),atomically:true,encoding:.utf8)
        let batch = try Importer.files([input],into:scope)
        let entries = batch.entries.sorted { $0.photos > $1.photos }
        try expect(entries.count == 2 && entries[0].photos == 15 && entries[0].movies == 1,"input order & count")
        try expect(entries.allSatisfy { $0.warnings.isEmpty },"media warnings")
        let receipt = try await Exporter.run(entries,settings:Settings(formats:Set(Output.allCases),quality:.full,merged:false),in:scope)
        try expect(receipt.media == 16 && receipt.photos == 15 && receipt.warnings.isEmpty,"media numbers & poster \(receipt.warnings)")
        let output = receipt.folder
        for (i,stem) in ["2026.10.18","2026.10.18 (2)"].enumerated() {
            for format in Output.allCases {
                let file = output.appendingPathComponent(stem+"."+format.ext)
                try expect(fm.fileExists(atPath:file.path),"format \(format)")
                if format == .html {
                    let markup = try String(contentsOf:file,encoding:.utf8)
                    try expect(!markup.contains("<script>") && (i == 1 || markup.contains("<video controls")),"HTML")
                }
            }
        }
        for (i,m) in entries[0].media.enumerated() {
            let saved = output.appendingPathComponent("Media/2026.10.18/"+Exporter.fileName(m,i+1))
            let original = clipDir.appendingPathComponent(m.file.lastPathComponent)
            try expect(fm.contentsEqual(atPath:original.path,andPath:saved.path),"attachment bytes \(i)")
        }
        let pdf = output.appendingPathComponent("2026.10.18.pdf")
        let doc = PDFDocument(url:pdf)!
        let text = doc.string ?? ""
        try expect(text.contains("清晨") && text.contains("落日.mov") && text.contains("风停了"),"searchable Chinese and video path")
        print("BATCH_OK notes=2 formats=4 photos=15 video=1 identical_originals=16 photo_diary_pages=\(doc.pageCount)")
        let examples = try Example.make(scope)
        let book = try await Exporter.run(examples,settings:Settings(formats:[.pdf],quality:.compact,merged:true),in:scope)
        let combined = book.folder.appendingPathComponent("日记合订本.pdf")
        try expect(PDFDocument(url:combined)?.pageCount == 3 && book.photos == 3,"merge")
        let reimport = try Importer.files([output],into:scope)
        try expect(reimport.entries.contains { $0.photos == 15 && $0.movies == 1 && $0.warnings.isEmpty },"Markdown reimport")
        let dates = ["2024.5.14","2024.5.15","2024.5.16"]
        let daily = dates.map { Entry(title:$0,blocks:[.text("日期命名测试")]) }
        let dated = try await Exporter.run(daily,settings:Settings(),in:scope)
        let actual = try fm.contentsOfDirectory(atPath:dated.folder.path).sorted()
        try expect(actual == dates.map { $0+".pdf" },"date-only filenames: \(actual)")
        let titles = ["001 2024.5.14", "2024.5.14 晴", "2024.5.14", "2024-05-16", "2024年5月17日 周五", "出游", "Trip", "trip"]
        let expected = ["2024.5.14","2024.5.14 (2)","2024.5.14 (3)","2024-05-16","2024年5月17日","出游","Trip","trip (2)"]
        try expect(Exporter.stems(for:titles.map { Entry(title:$0,blocks:[]) }) == expected,"naming conflicts")
        let twins = [daily[0],Entry(title:dates[0],blocks:[.media(Medium(file:movieFile))])]
        let twinBook = try await Exporter.run(twins,settings:Settings(formats:Set(Output.allCases),merged:true),in:scope)
        let link = "Media/2024.5.14 (2)/001-落日.mov"
        let bookText = PDFDocument(url:twinBook.folder.appendingPathComponent("日记合订本.pdf"))?.string ?? ""
        try expect(bookText.contains(link) && fm.fileExists(atPath:twinBook.folder.appendingPathComponent(link).path),"merged media link")
        let linked = try Importer.files([twinBook.folder],into:scope)
        try expect(linked.entries.contains { $0.movies == 1 && $0.warnings.isEmpty },"duplicate Markdown video references")
        print("NAMES_OK dates=3 duplicates=ok media_links=ok")
        let blocks: [Block] = [.text("第一段 & 第二段"),.media(Medium(file:first)),.text("尾声"),.media(Medium(file:movieFile))]
        let html = #"<div><b>标题</b></div><div>第一段 &amp; 第二段</div><div><object type="public.jpeg" data="cid:abc"></object></div><div>尾声</div><img src="cid:def">"#
        let fromNotes = Importer.apple(title:"标题",html:html,attachments:[.init(cid:"def",block:blocks[3]),.init(cid:"cid:abc",block:blocks[1])])
        try expect(fromNotes.blocks == blocks,"AppleScript CID matching and order: \(fromNotes.blocks)")
        // Reproduce the original six-orange-markers bug through the same bridge
        // used by the app. Place each image between two known text boundaries.
        let six = try Disk.scratch(in:scope)
        var markup = "<div>图文测试</div>"
        var rows6 = [[String]]()
        for i in 1...6 {
            markup += "<p>段落\(i)</p><object type='public.jpeg' data='cid:slot-\(i)'></object>"
            let file = "湖上 \(i).jpg"
            try fm.copyItem(at:clipDir.appendingPathComponent(file),to:six.appendingPathComponent("media-\(i)"))
            rows6.append(["file-\(i)",file,"media-\(i)","","x-coredata://example/Attachment/p\(i)"])
        }
        markup += "<p>收尾</p>"
        let data6 = try PropertyListSerialization.data(fromPropertyList:[["","图文测试",markup,rows6] as [Any]],format:.xml,options:0)
        try data6.write(to:six.appendingPathComponent("result.plist"))
        let inline = try NotesBridge.decode(six).entries[0]
        try expect(inline.warnings.isEmpty && inline.orderedAttachments == 6 && inline.blocks.count == 13 && inline.photos == 6,"six slots")
        for i in 0..<6 {
            try expect(inline.blocks[2*i] == .text("段落\(i+1)") && inline.blocks[2*i+1] == .media(inline.media[i]) &&
                       inline.media[i].file.lastPathComponent == "湖上 \(i+1).jpg","inline position \(i)")
        }
        try expect(inline.blocks.last == .text("收尾"),"last paragraph")
        let consecutive = Importer.apple(title:"日记",html:"<div>今天的照片</div>" + String(repeating:"<div><img src='cid:unresolved'></div>",count:6),
            attachments:inline.media.map { .init(cid:"", block:.media($0)) })
        try expect(consecutive.blocks == [.text("今天的照片")] + inline.media.map { Block.media($0) } && consecutive.warnings.isEmpty,"consecutive six with empty IDs")
        let restored = try await Exporter.run([inline],settings:Settings(formats:Set(Output.allCases)),in:scope)
        try expect(restored.warnings.isEmpty && restored.photos == 6 && restored.media == 6,"six exported attachments")
        for format in Output.allCases {
            let url = restored.folder.appendingPathComponent("图文测试."+format.ext)
            let text: String
            if format == .pdf {
                text = PDFDocument(url:url)?.string ?? ""
                try Disk.create(cwd.appendingPathComponent("tmp/pdfs"))
                try Data(contentsOf:url).write(to:cwd.appendingPathComponent("tmp/pdfs/slots.pdf"),options:.atomic)
            } else { text = try String(contentsOf:url,encoding:.utf8) }
            try expect(text.contains("收尾") && !text.contains("未匹配") && !text.contains("未定位") && !text.contains("按导入顺序"),"clean export \(format)")
        }
        let a = Importer.Attachment(cid:"cid:<a>",block:blocks[1],reference:"x-coredata://example/Attachment/p1")
        let b = Importer.Attachment(cid:"b",block:.media(inline.media[1]))
        let v = Importer.Attachment(cid:"v",block:blocks[3])
        let partial = Importer.apple(title:"a",html:"<img><p>中间</p><img src='CID:%3Ca%3E'>",attachments:[a,b])
        try expect(partial.blocks == [b.block,.text("中间"),a.block] && partial.orderedAttachments == 1,"reserve later CID")
        let exact = Importer.apple(title:"a",html:"<img src='file:///x/湖上%202.jpg'><object data='x-coredata://example/Attachment/p1'><img></object>",attachments:[a,b])
        try expect(exact.blocks == [b.block,a.block] && exact.orderedAttachments == 0,"filename, nested & reference")
        let mixed = Importer.apple(title:"a",html:"<video><source src='cid:different'></video><img/><object type='public.jpeg'></object>",attachments:[a,v,b])
        try expect(mixed.blocks == [v.block,a.block,b.block] && mixed.warnings.isEmpty,"video/photo separation")
        let dupe = Importer.apple(title:"a",html:"<img src='cid:b'><img src='cid:b'>",attachments:[b,a])
        try expect(dupe.blocks == [b.block,a.block] && dupe.photos == 2,"duplicate references must not duplicate a file")
        let imbalance = Importer.apple(title:"a",html:"<img><img><p>结束</p>",attachments:[a])
        try expect(imbalance.blocks == [.text("结束"),a.block] && imbalance.warnings.count == 1,"unbalanced slots")
        let conflict = Importer.apple(title:"a",html:"<video></video><p>结束</p>",attachments:[b])
        try expect(conflict.blocks == [.text("结束"),b.block] && conflict.warnings.count == 1,"type guard")
        print("SLOTS_OK inline=6/6 formats=4 warnings=0 mixed=ok reserved=ok names=ok duplicate=ok incomplete=ok")
        let fake = try Disk.scratch(in:scope)
        try fm.copyItem(at:first,to:fake.appendingPathComponent("media-1"))
        let rows: [[Any]] = [["","标题",html,[["abc","x.jpg","media-1",""],["def","clip.mov","media-2","missing"]]],["锁定","","",[]]]
        try PropertyListSerialization.data(fromPropertyList:rows,format:.xml,options:0).write(to:fake.appendingPathComponent("result.plist"))
        let bridged = try NotesBridge.decode(fake)
        try expect(bridged.entries.first?.photos == 1 && bridged.entries.first?.warnings.count == 1 && bridged.notices.count == 1,"bridge failure reporting")
        let bad = try Disk.scratch(in:scope)
        let traversal = "![outside](../input/Attachments/湖上%201.jpg)\n![missing](missing.heic)"
        try traversal.write(to:bad.appendingPathComponent("fail.md"),atomically:true,encoding:.utf8)
        let rejected = try Importer.files([bad],into:scope).entries[0]
        try expect(rejected.photos == 0 && rejected.warnings.count == 2,"bounded import")
        let missing = try await Exporter.run([rejected],settings:Settings(),in:scope)
        try expect(missing.warnings.count == 2 && fm.fileExists(atPath:missing.folder.appendingPathComponent("请核对附件.txt").path),"missing report")
        let small = scope.appendingPathComponent("small.jpg")
        try Example.landscape(small,variant:2,width:480,height:320)
        let low = try await Paper.write([Entry(title:"低像素",blocks:[.media(Medium(file:small))])],url:scope.appendingPathComponent("small.pdf"),quality:.full)
        try expect(low.images == 1 && low.warnings.count == 1,"low-resolution warning")
        let paragraph = String(repeating:"一二三四五六七八九十。",count:480)+"这是最后一行"
        let longURL = scope.appendingPathComponent("long.pdf")
        let report = try await Paper.write([Entry(title:"换页",blocks:[.text(paragraph)])],url:longURL,quality:.full)
        try expect(report.pages >= 5 && PDFDocument(url:longURL)?.string?.contains("最后一行") == true,"long paragraphs")
        print("CHECKS_OK merged=3 cid_order=ok duplicate_titles=ok md_roundtrip=ok missing_warning=ok low_resolution=ok path_boundary=ok long_text=ok")
        if CommandLine.arguments.count > 1 {
            let sample = URL(fileURLWithPath:CommandLine.arguments[1])
            let copy = try Disk.copy(sample,into:scope)
            guard let img = Pictures.read(copy.file) else { throw JournalError("HEIC decode failed") }
            let file = scope.appendingPathComponent("heic.pdf")
            let result = try await Paper.write([Entry(title:"HEIC",blocks:[.media(copy)])],url:file,quality:.full)
            try expect(result.images == 1 && result.warnings.isEmpty,"HEIC")
            let bytes = try Data(contentsOf:file)
            let ascii = String(decoding:bytes,as:UTF8.self)
            try expect(ascii.contains("/Width \(img.width)") && ascii.contains("/Height \(img.height)"),"HEIC size in PDF")
            print("HEIC_OK embedded=\(img.width)x\(img.height)")
        }
        let artifacts = cwd.appendingPathComponent("tmp/pdfs/checked")
        try Disk.create(artifacts)
        let sampleSet = artifacts.appendingPathComponent("multi")
        if fm.fileExists(atPath:sampleSet.path) { try fm.removeItem(at:sampleSet) }
        try fm.copyItem(at:output,to:sampleSet)
        for (src,name) in [(pdf,"stress.pdf"),(combined,"book.pdf")] {
            let dst = artifacts.appendingPathComponent(name)
            try Data(contentsOf:src).write(to:dst,options:.atomic)
        }
    }
}
