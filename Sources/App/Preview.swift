import SwiftUI
import PDFKit
private typealias ViewState<Value> = SwiftUI.State<Value>


#if os(macOS)
struct NativeReader: NSViewRepresentable {
    let reader: PDFView
    func makeNSView(context: Context) -> PDFView { reader }
    func updateNSView(_ nsView: PDFView, context: Context) {}
}
#else
struct NativeReader: UIViewRepresentable {
    let reader: PDFView
    func makeUIView(context: Context) -> PDFView { reader }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}
#endif

struct Proof: View {
    let entry: Entry
    let quality: Quality
    let revision: Int
    let stem: String?
    var position: String? = nil
    @ViewState private var reader = PDFView()
    @ViewState private var preview: URL?
    @ViewState private var issue: String?
    @ViewState private var pages = 0
    @ViewState private var index = 1
    @ViewState private var rendering = true
    @ViewState private var showingIssue = false
    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:13) {
                Label("PDF 预览",systemImage:"doc.richtext").font(.system(size:14,weight:.semibold))
                if let position {
                    ViewThatFits(in:.horizontal) {
                        Text(position).font(.system(size:12)).monospacedDigit().foregroundStyle(Color.quiet).fixedSize()
                        Color.clear.frame(width:0,height:0)
                    }
                }
                Spacer(minLength:0)
                if issue != nil {
                    Button { showingIssue = true } label: { Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange) }
                }
                Button { reader.autoScales = false; reader.scaleFactor /= 1.25 } label: { Image(systemName:"minus.magnifyingglass") }.accessibilityLabel("缩小")
                Button("适应页面") { fit() }.font(.system(size:12))
                Button { reader.autoScales = false; reader.scaleFactor *= 1.25 } label: { Image(systemName:"plus.magnifyingglass") }.accessibilityLabel("放大")
            }.buttonStyle(.plain).padding(.horizontal,20).frame(height:60).foregroundStyle(Color.ink)
            if entry.orderedAttachments > 0 {
                Label("有 \(entry.orderedAttachments) 个附件按导入顺序排列，请核对顺序。", systemImage:"info.circle")
                    .font(.caption).foregroundStyle(Color.quiet).padding(.horizontal,12).padding(.bottom,10)
            }
            ZStack {
                NativeReader(reader:reader)
                if rendering {
                    Color.desk.overlay { ProgressView("正在排版…") }
                } else if pages == 0 { Text(issue ?? "预览生成失败").foregroundStyle(Color.ink).padding() }
            }
            HStack(spacing:18) {
                Button { reader.goToPreviousPage(nil) } label: { Image(systemName:"chevron.left").padding(6) }.disabled(index <= 1)
                Text("\(index)  /  \(pages)").monospacedDigit().font(.system(size:13,weight:.medium))
                Button { reader.goToNextPage(nil) } label: { Image(systemName:"chevron.right").padding(6) }.disabled(index >= pages)
            }.buttonStyle(.plain).frame(height:48)
        }
        .background(Color.desk)
        .onReceive(NotificationCenter.default.publisher(for:.PDFViewPageChanged,object:reader)) { _ in
            if let doc = reader.document, let page = reader.currentPage { index = doc.index(for:page)+1 }
        }
        .task(id:"\(entry.id)-\(quality.rawValue)-\(revision)-\(stem ?? "")") {
            rendering = true; issue = nil
            reader.document = nil
            if let preview { try? Disk.fm.removeItem(at:preview) }
            let url = Disk.fm.temporaryDirectory.appendingPathComponent(UUID().uuidString+".pdf")
            do {
                let report = try await Paper.write([entry],url:url,quality:quality,stems:stem.map { [$0] })
                try Task.checkCancellation()
                guard let doc = PDFDocument(url:url) else { throw JournalError("预览打开失败") }
                preview = url; pages = doc.pageCount; index = 1
                let warnings = entry.warnings + report.warnings
                issue = warnings.isEmpty ? nil : warnings.joined(separator:"\n")
                reader.displayMode = .singlePageContinuous
                reader.displayDirection = .vertical
                reader.displaysPageBreaks = true
                #if os(macOS)
                reader.backgroundColor = NSColor(Color.desk)
                #else
                reader.backgroundColor = UIColor(Color.desk)
                #endif
                reader.document = doc
                fit()
                rendering = false
            } catch {
                try? Disk.fm.removeItem(at:url)
                if !Task.isCancelled { rendering = false; issue = error.localizedDescription; pages = 0 }
            }
        }
        .onDisappear {
            reader.document = nil
            if let preview { try? Disk.fm.removeItem(at:preview) }
        }
        .alert("附件核对",isPresented:$showingIssue) { Button("知道了") {} } message: { Text(issue ?? "") }
    }
    func fit() {
        reader.autoScales = true
        if reader.scaleFactorForSizeToFit > 0 {
            reader.scaleFactor = reader.scaleFactorForSizeToFit
            reader.autoScales = true
        }
    }
}

struct SamplePaper: View {
    @ViewState private var page: CGImage?
    var body: some View {
        GeometryReader { proxy in
            let w = min(proxy.size.width*0.78,proxy.size.height*0.82*0.707)
            ZStack {
                RoundedRectangle(cornerRadius:2).fill(.white.opacity(0.68))
                    .frame(width:w,height:w*1.414).rotationEffect(.degrees(-5)).offset(x:-6,y:1)
                    .shadow(color:.black.opacity(0.08),radius:12,x:0,y:7)
                if let page {
                    Image(decorative:page,scale:2).resizable().interpolation(.high).scaledToFit()
                        .frame(width:w).shadow(color:Color.ink.opacity(0.16),radius:18,x:0,y:14)
                        .rotationEffect(.degrees(2))
                } else { ProgressView() }
            }.frame(maxWidth:.infinity,maxHeight:.infinity)
        }
        .task {
            page = try? await Task.detached(priority:.userInitiated) {
                let scratch = try Disk.scratch()
                defer { try? Disk.fm.removeItem(at:scratch) }
                let entry = try Example.make(scratch)[0]
                let url = scratch.appendingPathComponent("example.pdf")
                _ = try await Paper.write([entry],url:url,quality:.compact)
                guard let doc = CGPDFDocument(url as CFURL), let first = doc.page(at:1),
                      let context = CGContext(data:nil,width:1191,height:1684,bitsPerComponent:8,bytesPerRow:0,
                                         space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
                else { throw JournalError("示例加载失败") }
                context.scaleBy(x:2,y:2)
                context.drawPDFPage(first)
                return context.makeImage()
            }.value
        }
    }
}
