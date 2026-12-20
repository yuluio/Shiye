#if os(macOS)
import SwiftUI

private typealias PickerValue<Value> = SwiftUI.State<Value>

struct NotesPicker: View {
    @ObservedObject var desk: Desk
    @PickerValue private var catalog = NotesCatalog()
    @PickerValue private var order: JournalOrder
    init(desk: Desk) {
        self.desk = desk
        _order = PickerValue(initialValue:desk.order)
    }

    @PickerValue private var loading = true
    @PickerValue private var problem: String?
    @PickerValue private var revision = 0

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:11) {
                Image(systemName:"note.text").font(.title2).foregroundStyle(Color.pine)
                Text("浏览备忘录").font(.system(size:19,weight:.bold))
                Spacer()
                Button { revision += 1 } label: { Label("刷新",systemImage:"arrow.clockwise") }
                    .buttonStyle(.plain).foregroundStyle(Color.pine).disabled(loading)
            }.padding(.horizontal,24).frame(height:62)
            Divider()
            if loading {
                VStack(spacing:15) {
                    ProgressView()
                    Text("正在读取备忘录目录…").font(.headline)
                    Text("首次使用时，请在系统提示中允许拾页访问备忘录。").foregroundStyle(Color.quiet)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            } else if let problem {
                status(icon:"exclamationmark.circle",title:"目录读取失败",detail:problem)
            } else if catalog.items.isEmpty {
                status(icon:"tray",title:"没有可显示的备忘录",detail:catalog.skipped > 0
                    ? "部分目录读取失败。请检查同步状态或使用首页的已选笔记导入。"
                    : "请确认备忘录已同步到这台 Mac，然后点右上角刷新。")
            } else {
                HStack(spacing:0) {
                    sidebar
                    Divider()
                    notes
                }
            }
            Divider()
            HStack(spacing:14) {
                if !catalog.selected.isEmpty {
                    Text("已选 \(catalog.selected.count) 篇").fontWeight(.semibold)
                    Button("清空选择") { catalog.clear() }.buttonStyle(.plain).foregroundStyle(Color.pine)
                } else {
                    Label("勾选后再读取正文和附件",systemImage:"lock").foregroundStyle(Color.quiet)
                }
                Spacer()
                Button("取消") { desk.showBrowser = false }.keyboardShortcut(.cancelAction)
                    .controlSize(.large)
                Button("导入所选") {
                    desk.setOrder(order)
                    desk.pendingNotes = catalog.requestedIDs
                    desk.showBrowser = false
                }.keyboardShortcut(.defaultAction).controlSize(.large).buttonStyle(.borderedProminent)
                    .disabled(loading || problem != nil || catalog.selected.isEmpty)
            }.padding(.horizontal,23).frame(height:66)
        }
        .frame(width:790,height:535).background(Color.white)
        .tint(.pine).foregroundStyle(Color.ink).preferredColorScheme(.light)
        .task(id:revision) {
            loading = true
            problem = nil
            do {
                let next = try await NotesBridge.catalog()
                try Task.checkCancellation()
                catalog.refresh(next)
                catalog.sort(by:order)
            } catch {
                if Task.isCancelled { return }
                problem = error.localizedDescription
            }
            loading = false
        }
    }

    private func status(icon: String,title: String,detail: String) -> some View {
        VStack(spacing:12) {
            Image(systemName:icon).font(.largeTitle).foregroundStyle(Color.quiet)
            Text(title).font(.headline)
            Text(detail).foregroundStyle(Color.quiet).multilineTextAlignment(.center)
                .textSelection(.enabled).lineLimit(5)
            Button("重试") { revision += 1 }.padding(.top,4)
        }.frame(maxWidth:.infinity,maxHeight:.infinity).padding(32)
    }

    private var sidebar: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:4) {
                filter("全部备忘录",icon:"tray.full",count:catalog.items.count,active:catalog.folderID == nil && !catalog.selectedOnly) {
                    catalog.folderID = nil; catalog.selectedOnly = false
                }
                filter("已选笔记",icon:"checkmark.circle",count:catalog.selected.count,active:catalog.selectedOnly) {
                    catalog.selectedOnly = true
                }
                Divider().padding(.vertical,7)
                ForEach(Array(catalog.folders.enumerated()),id:\.element.id) { i,folder in
                    if i == 0 || catalog.folders[i-1].account != folder.account {
                        Text(folder.account).font(.system(size:12,weight:.semibold)).foregroundStyle(Color.quiet)
                            .padding(.leading,10).padding(.vertical,5)
                    }
                    filter(folder.path,icon:"folder",count:folder.count,active:!catalog.selectedOnly && catalog.folderID == folder.id) {
                        catalog.folderID = folder.id; catalog.selectedOnly = false
                    }
                }
            }.padding(12)
        }.frame(width:225).background(Color.desk.opacity(0.52))
    }
    private func filter(_ name:String,icon:String,count:Int,active:Bool,action:@escaping () -> Void) -> some View {
        Button(action:action) {
            HStack(spacing:8) {
                Image(systemName:icon).foregroundStyle(Color.pine).frame(width:17)
                Text(name).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text("\(count)").monospacedDigit().font(.caption).foregroundStyle(Color.quiet)
            }.font(.system(size:14,weight:active ? .semibold : .regular))
                .padding(.horizontal,10).frame(height:34).contentShape(Rectangle())
                .background(active ? Color.mist : Color.clear,in:RoundedRectangle(cornerRadius:8))
        }.buttonStyle(.plain).help(name)
    }

    private var notes: some View {
        let rows = catalog.visible
        let selectable = rows.filter { !$0.locked }
        let all = !selectable.isEmpty && selectable.allSatisfy { catalog.selected.contains($0.id) }
        return VStack(spacing:0) {
            if !catalog.selectedOnly {
                HStack(spacing:8) {
                    Image(systemName:"magnifyingglass").foregroundStyle(Color.quiet)
                    TextField("搜索标题或日期，例如 2024.5",text:$catalog.query).textFieldStyle(.plain)
                    if !catalog.query.isEmpty {
                        Button { catalog.query = "" } label: { Image(systemName:"xmark.circle.fill") }.buttonStyle(.plain)
                    }
                }.padding(.horizontal,12).frame(height:35)
                    .background(Color.desk.opacity(0.8),in:RoundedRectangle(cornerRadius:9))
                    .padding(.horizontal,17).padding(.top,15)
            }
            HStack {
                Text(catalog.selectedOnly ? "已选笔记" : "\(rows.count) 篇 · 可选 \(selectable.count) 篇").foregroundStyle(Color.quiet)
                Spacer()
                OrderControls(order:order) { next in
                    order = next
                    catalog.sort(by:next)
                }.frame(width:232)
                Spacer()
                Button(all ? "取消全选当前结果" : "全选当前结果") { catalog.toggleVisible() }
                    .buttonStyle(.plain).foregroundStyle(Color.pine).disabled(selectable.isEmpty)
            }.font(.system(size:13,weight:.medium)).padding(.horizontal,17).frame(height:47)
            Divider()
            if rows.isEmpty {
                Text(catalog.selectedOnly ? "尚未勾选笔记" : "没有匹配的备忘录").foregroundStyle(Color.quiet)
                    .frame(maxWidth:.infinity,maxHeight:.infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing:3) {
                        ForEach(rows) { item in
                            let chosen = catalog.selected.contains(item.id)
                            Button { catalog.toggle(item) } label: {
                                HStack(spacing:13) {
                                    Image(systemName:item.locked ? "lock.fill" : (chosen ? "checkmark.circle.fill" : "circle"))
                                        .font(.system(size:18)).frame(width:21)
                                        .foregroundStyle(chosen ? Color.pine : Color.quiet)
                                    VStack(alignment:.leading,spacing:4) {
                                        Text(item.title).lineLimit(1).font(.system(size:15,weight:.medium))
                                        Text(item.account + "  /  " + item.path)
                                            .font(.system(size:12)).foregroundStyle(Color.quiet).lineLimit(1).truncationMode(.middle)
                                    }
                                    Spacer()
                                    if !item.locked, let time = order.timestamp(item) {
                                        Text(time).font(.system(size:11)).foregroundStyle(Color.pine).fixedSize()
                                    }
                                }.padding(.horizontal,12).frame(height:53).contentShape(Rectangle())
                                    .background(chosen ? Color.mist : Color.white,in:RoundedRectangle(cornerRadius:9))
                            }.buttonStyle(.plain).disabled(item.locked).opacity(item.locked ? 0.55 : 1)
                                .accessibilityValue(item.locked ? "已锁定" : chosen ? "已选" : "未选")
                        }
                    }.padding(8)
                }.id((catalog.folderID ?? "") + catalog.query + String(catalog.selectedOnly)).id(order)
            }
            if catalog.skipped > 0 {
                Text("有 \(catalog.skipped) 项读取失败，可稍后刷新。").font(.caption).foregroundStyle(Color.quiet).padding(5)
            }
        }
    }
}
#endif
