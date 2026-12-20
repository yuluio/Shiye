import SwiftUI
#if os(macOS)
import AppKit
#endif

struct Studio: View {
    @StateObject var desk = Desk()
    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()
            if desk.entries.isEmpty { Welcome(desk:desk) }
            else {
                #if os(macOS)
                HStack(spacing:0) {
                    Library(desk:desk).frame(width:267)
                    Divider()
                    if let entry = desk.current {
                        Proof(entry:entry,quality:desk.settings.quality,revision:desk.revision,stem:desk.previewStem,position:desk.positionLabel).frame(maxWidth:.infinity,maxHeight:.infinity)
                    } else { Color.desk }
                    Divider()
                    Inspector(desk:desk).frame(width:302)
                }
                #else
                VStack(spacing:0) {
                    if desk.screen != .library {
                        HStack {
                            Button { desk.screen = .library } label: { Label("列表",systemImage:"chevron.left") }
                            Spacer()
                            if desk.screen == .preview { Button("添加照片或视频") { desk.pick(.add) } }
                            else { Text("导出设置").font(.headline) }
                        }.padding()
                    }
                    switch desk.screen {
                    case .library: Library(desk:desk)
                    case .settings: Inspector(desk:desk)
                    case .preview:
                        if let entry = desk.current { Proof(entry:entry,quality:desk.settings.quality,revision:desk.revision,stem:desk.previewStem,position:desk.positionLabel) }
                    }
                }
                #endif
            }
            if let busy = desk.busy {
                Color.black.opacity(0.12).ignoresSafeArea().contentShape(Rectangle())
                VStack(spacing:16) {
                    ProgressView()
                    Text(busy).font(.body).lineLimit(3).multilineTextAlignment(.center)
                }.padding(30).frame(maxWidth:340).background(.regularMaterial,in:RoundedRectangle(cornerRadius:21))
            }
        }
        .foregroundStyle(Color.ink).tint(.pine).preferredColorScheme(.light)
        .alert("拾页",isPresented:Binding(get:{ desk.message != nil },set:{ if !$0 { desk.message = nil } })) {
            Button("知道了") { desk.message = nil }
        } message: { Text(desk.message ?? "") }
        .alert("清空当前列表？",isPresented:$desk.showReset) {
            Button("清空列表",role:.destructive) { desk.clear() }
            Button("取消",role:.cancel) {}
        } message: { Text("只清除本次导入的临时内容，保留备忘录和已导出文件。") }
        .alert(desk.result?.warnings.isEmpty == false ? "已导出，请核对附件" : "导出完成",
               isPresented:Binding(get:{ desk.result != nil },set:{ if !$0 { desk.result = nil } })) {
            #if os(macOS)
            if let result = desk.result {
                Button("在访达中显示") { NSWorkspace.shared.open(result.folder) }
            }
            #endif
            Button("完成",role:.cancel) { desk.result = nil }
        } message: {
            if let result = desk.result {
                Text(result.summary + "\n\n" + result.folder.lastPathComponent +
                    (result.warnings.isEmpty ? "" : "\n\n有 \(result.warnings.count) 处需要检查，详见「请核对附件.txt」。"))
            }
        }
        #if os(iOS)
        .fileImporter(isPresented:$desk.showPicker,allowedContentTypes:desk.contentTypes,allowsMultipleSelection:!desk.folderPicker,onCompletion:desk.received)
        #else
        .frame(minWidth:995,minHeight:660)
        .sheet(isPresented:$desk.showBrowser,onDismiss:desk.finishBrowsing) {
            NotesPicker(desk:desk)
        }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.willTerminateNotification)) { _ in desk.clear() }
        #endif
    }
}

#if os(macOS)
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps:true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication) -> Bool { true }
}
#endif
#if !UI_TEST
@main
struct ShiyeApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    #endif
    var body: some Scene {
        #if os(macOS)
        Window("拾页  ·  备忘录批量导出",id:"studio") { Studio() }
            .defaultSize(width:1120,height:735)
        #else
        WindowGroup { Studio() }
        #endif
    }
}
#endif
