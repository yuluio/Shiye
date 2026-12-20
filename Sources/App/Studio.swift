import SwiftUI

extension Color {
    static let pine = Color(red:0.075,green:0.385,blue:0.322)
    static let ink = Color(red:0.095,green:0.17,blue:0.157)
    static let quiet = Color(red:0.35,green:0.41,blue:0.39)
    static let mist = Color(red:0.90,green:0.95,blue:0.93)
    static let desk = Color(red:0.925,green:0.938,blue:0.928)
    static let line = Color.black.opacity(0.09)
}

struct ActionStyle: ButtonStyle {
    var main = false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:15,weight:.semibold))
            .frame(maxWidth:.infinity,minHeight:47)
            .foregroundStyle(main ? Color.white : Color.pine)
            .background(main ? Color.pine : Color.white,in:RoundedRectangle(cornerRadius:11))
            .overlay { RoundedRectangle(cornerRadius:11).stroke(main ? .clear : Color.pine.opacity(0.28),lineWidth:1) }
            .opacity(!enabled ? 0.4 : (configuration.isPressed ? 0.72 : 1))
            .contentShape(Rectangle())
    }
}

struct Wordmark: View {
    var body: some View {
        HStack(spacing:11) {
            ZStack {
                RoundedRectangle(cornerRadius:11).fill(Color.pine)
                Image(systemName:"book.pages.fill").font(.system(size:22,weight:.medium)).foregroundStyle(.white)
                Circle().fill(Color(red:1,green:0.78,blue:0.43)).frame(width:7,height:7).offset(x:10,y:-10)
            }.frame(width:41,height:41)
            Text("拾页").font(.system(size:22,weight:.bold)).foregroundStyle(Color.ink)
        }
    }
}

struct Welcome: View {
    @ObservedObject var desk: Desk
    var body: some View {
        #if os(macOS)
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:0) {
                Wordmark()
                Spacer()
                Text("备忘录批量导出").font(.system(size:31,weight:.bold))
                Text("把每天写下的文字和照片排成一册，\n视频与原图随日记一起保存。")
                    .font(.system(size:15)).foregroundStyle(Color.quiet).lineSpacing(6).padding(.top,14)
                VStack(spacing:12) {
                    Button { desk.showBrowser = true } label: { Label("浏览备忘录",systemImage:"note.text") }.buttonStyle(ActionStyle(main:true))
                    HStack(spacing:10) {
                        Button { desk.pick(.folder) } label: { Label("导入文件夹",systemImage:"folder") }.buttonStyle(ActionStyle())
                        Button { desk.pick(.files) } label: { Label("选择文件",systemImage:"doc.on.doc") }.buttonStyle(ActionStyle())
                    }
                }.padding(.top,31)
                Text("直接在拾页里搜索、勾选。浏览时只读取目录信息，确认后才导入所选笔记的正文与附件。")
                    .font(.system(size:13)).foregroundStyle(Color.quiet).lineSpacing(4).fixedSize(horizontal:false,vertical:true).padding(.top,17)
                Button { desk.notes() } label: {
                    Label("导入在「备忘录」中已选的笔记",systemImage:"square.and.arrow.down")
                        .font(.system(size:13,weight:.medium)).foregroundStyle(Color.pine)
                }.buttonStyle(.plain).padding(.top,16)
                Spacer()
                demo
            }.padding(.horizontal,54).padding(.vertical,47).frame(width:455)
            ZStack {
                LinearGradient(colors:[Color(red:0.87,green:0.92,blue:0.89),Color(red:0.78,green:0.85,blue:0.82)],startPoint:.topLeading,endPoint:.bottomTrailing)
                SamplePaper().padding(.bottom,25)
                VStack { Spacer(); Text("示例日记    /    A4 图文排版").font(.system(size:12,weight:.medium)).tracking(1.2).foregroundStyle(Color.ink.opacity(0.68)).padding(.bottom,24) }
            }.clipped()
        }
        #else
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                Wordmark()
                SamplePaper().frame(height:295).background(Color.mist,in:RoundedRectangle(cornerRadius:20))
                Text("备忘录批量导出").font(.title.bold())
                Text("把备忘录导出为 Markdown，连同附件一起存入「文件」。在这里选取整个文件夹，就能批量排版。").foregroundStyle(Color.quiet).font(.subheadline).lineSpacing(4)
                Button { desk.pick(.folder) } label: { Label("导入日记文件夹",systemImage:"folder") }.buttonStyle(ActionStyle(main:true))
                HStack {
                    Button { desk.pick(.files) } label: { Label("选择文件",systemImage:"doc.on.doc") }.buttonStyle(ActionStyle())
                    Button { desk.inbox() } label: { Label("快捷指令",systemImage:"tray") }.buttonStyle(ActionStyle())
                }
                demo.padding(.top,8)
            }.frame(maxWidth:530).padding(24).frame(maxWidth:.infinity)
        }
        #endif
    }
    var demo: some View {
        Button { desk.demo() } label: {
            HStack(spacing:8) { Image(systemName:"play.circle"); Text("先用 3 篇示例试一试"); Image(systemName:"arrow.right").font(.caption) }
                .foregroundStyle(Color.pine).font(.system(size:14,weight:.semibold)).padding(.vertical,5)
        }.buttonStyle(.plain)
    }
}

struct OrderControls: View {
    let order: JournalOrder
    let change: (JournalOrder) -> Void

    var body: some View {
        HStack(spacing:8) {
            Menu {
                ForEach(JournalOrder.Field.allCases,id:\.self) { field in
                    Button {
                        change(JournalOrder(field:field,ascending:order.ascending))
                    } label: {
                        if field == order.field { Label(field.label,systemImage:"checkmark") }
                        else { Text(field.label) }
                    }
                }
            } label: {
                Label(order.field.label,systemImage:"arrow.up.arrow.down")
            }
            .accessibilityLabel("排序依据：\(order.field.label)")
            .help("排序依据：日记日期、名称、创建时间或修改时间")
            Divider().frame(height:14)
            Menu {
                ForEach([true,false],id:\.self) { up in
                    Button {
                        change(JournalOrder(field:order.field,ascending:up))
                    } label: {
                        if up == order.ascending { Label(order.direction(up),systemImage:"checkmark") }
                        else { Text(order.direction(up)) }
                    }
                }
            } label: {
                Label(order.direction(order.ascending),systemImage:order.ascending ? "arrow.up" : "arrow.down")
            }
            .accessibilityLabel("排列方向：\(order.direction(order.ascending))")
            .help("切换升序或降序")
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        #endif
        .font(.system(size:13,weight:.medium)).foregroundStyle(Color.pine)
        .lineLimit(1).padding(.horizontal,9).frame(height:34)
        .background(Color.mist.opacity(0.75),in:RoundedRectangle(cornerRadius:9))
    }
}

struct Library: View {
    @ObservedObject var desk: Desk
    var body: some View {
        VStack(spacing:0) {
            HStack {
                Wordmark()
                Spacer()
                Menu {
                    #if os(macOS)
                    Button("浏览备忘录") { desk.showBrowser = true }
                    Button("导入在「备忘录」中已选的笔记") { desk.notes() }
                    #else
                    Button("快捷指令收件箱") { desk.inbox() }
                    #endif
                    Button("导入文件夹") { desk.pick(.folder) }
                    Button("选择文件") { desk.pick(.files) }
                    Divider()
                    Button("清空列表",role:.destructive) { desk.showReset = true }
                } label: {
                    Label("导入",systemImage:"plus")
                }
                #if os(macOS)
                .menuStyle(.borderlessButton)
                #endif
                .fixedSize().font(.system(size:14,weight:.medium))
            }.padding(.horizontal,19).padding(.top,18)
            HStack(spacing:6) {
                Image(systemName:"magnifyingglass").foregroundStyle(Color.quiet)
                TextField("搜索标题或正文",text:$desk.query).textFieldStyle(.plain).font(.system(size:14))
                if !desk.query.isEmpty {
                    Button { desk.query = "" } label: { Image(systemName:"xmark.circle.fill").foregroundStyle(Color.quiet) }.buttonStyle(.plain)
                }
            }.padding(.horizontal,11).frame(height:36).background(Color.desk.opacity(0.76),in:RoundedRectangle(cornerRadius:9)).padding(.horizontal,17).padding(.top,20)
            OrderControls(order:desk.order,change:desk.setOrder)
                .padding(.horizontal,17).padding(.top,10)
            HStack {
                Button { desk.flipAll() } label:{
                    Text(Set(desk.visible.map(\.id)).isSubset(of:desk.selected) && !desk.visible.isEmpty ? "取消全选" : "全选").foregroundStyle(Color.pine)
                }.disabled(desk.visible.isEmpty)
                Spacer()
                Text("已选 \(desk.selected.count)/\(desk.entries.count)").foregroundStyle(Color.quiet)
            }.buttonStyle(.plain).font(.system(size:13,weight:.medium)).padding(.horizontal,21).padding(.vertical,11)
            ScrollView {
                LazyVStack(spacing:6) {
                    if desk.visible.isEmpty { Text("没有匹配的日记").foregroundStyle(Color.quiet).padding(.top,35) }
                    ForEach(desk.visible) { entry in
                        HStack(spacing:5) {
                            Button { desk.flip(entry) } label: {
                                Image(systemName:desk.selected.contains(entry.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size:19)).foregroundStyle(desk.selected.contains(entry.id) ? Color.pine : Color.quiet)
                                    .frame(width:35,height:51).contentShape(Rectangle())
                            }.accessibilityLabel(desk.selected.contains(entry.id) ? "取消选择 \(entry.title)" : "选择 \(entry.title)")
                            Button {
                                desk.focus = entry.id
                                desk.screen = .preview
                            } label: {
                                VStack(alignment:.leading,spacing:6) {
                                    Text(entry.title).font(.system(size:16,weight:.semibold)).lineLimit(1)
                                    if let time = desk.order.timestamp(entry) {
                                        Text(time).font(.system(size:11)).foregroundStyle(Color.pine).lineLimit(1)
                                    }
                                    Text(entry.summary).font(.system(size:12)).lineLimit(1).foregroundStyle(entry.warnings.isEmpty ? Color.quiet : Color.orange)
                                }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,12).contentShape(Rectangle())
                            }
                            Image(systemName:"chevron.right").font(.caption2).foregroundStyle(Color.quiet).padding(.trailing,10).allowsHitTesting(false)
                        }.buttonStyle(.plain).padding(.leading,6)
                            .background(desk.focus == entry.id ? Color.mist : Color.clear,in:RoundedRectangle(cornerRadius:11))
                            .contextMenu {
                                Button("添加照片或视频") { desk.focus = entry.id; desk.pick(.add) }
                                Button("从列表移除",role:.destructive) {
                                    desk.selected.remove(entry.id); desk.entries.removeAll { $0.id == entry.id }
                                    if desk.focus == entry.id { desk.focus = desk.visible.first?.id }
                                    if desk.entries.isEmpty { desk.clear() }
                                }
                            }
                    }
                }.padding(.horizontal,10)
            }.id(desk.order).id(desk.query)
            if desk.exampleMode {
                Text("示例模式 · 导入时将替换示例").font(.system(size:12)).foregroundStyle(Color.pine).padding(.vertical,13)
            }
            Divider()
            #if os(macOS)
            HStack {
                Button { desk.pick(.add) } label: { Label("为当前篇添加附件",systemImage:"paperclip") }.disabled(desk.focus == nil)
                Spacer()
                Button { desk.showReset = true } label: { Image(systemName:"trash") }.help("清空列表")
            }.buttonStyle(.plain).font(.system(size:13)).foregroundStyle(Color.quiet).padding(20)
            #else
            Button { desk.screen = .settings } label: { Text("导出设置 · \(desk.selected.count) 篇") }.buttonStyle(ActionStyle(main:true)).disabled(desk.selected.isEmpty).padding()
            #endif
        }
    }
}

struct Inspector: View {
    @ObservedObject var desk: Desk
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:0) {
                    #if os(macOS)
                    Text("导出设置").font(.system(size:19,weight:.bold)).padding(.top,25)
                    #endif
                    heading("文件格式 · 可多选")
                    VStack(spacing:8) {
                        ForEach(Output.allCases,id:\.self) { format in
                            let on = desk.settings.formats.contains(format)
                            Button {
                                if on { desk.settings.formats.remove(format) } else { desk.settings.formats.insert(format) }
                            } label: {
                                HStack(spacing:13) {
                                    Image(systemName:on ? "checkmark.square.fill" : "square").font(.system(size:17)).foregroundStyle(on ? Color.pine : Color.quiet)
                                    Text(format.rawValue).font(.system(size:14,weight:.semibold))
                                    Spacer()
                                    Text(format.subtitle).font(.system(size:11)).foregroundStyle(Color.quiet).lineLimit(1).minimumScaleFactor(0.8)
                                }.padding(.horizontal,11).frame(height:41).contentShape(Rectangle())
                                    .background(on ? Color.mist : Color.white,in:RoundedRectangle(cornerRadius:9))
                                    .overlay { RoundedRectangle(cornerRadius:9).stroke(on ? Color.pine.opacity(0.50) : Color.line) }
                            }.buttonStyle(.plain)
                        }
                    }
                    if desk.settings.formats.contains(.pdf) {
                        heading("PDF 照片质量")
                        Picker("照片质量",selection:$desk.settings.quality) {
                            ForEach(Quality.allCases,id:\.self) { q in Text(q.rawValue).tag(q) }
                        }.pickerStyle(.segmented).labelsHidden()
                        Text(desk.settings.quality.info).font(.system(size:12)).foregroundStyle(Color.quiet).padding(.top,9).fixedSize(horizontal:false,vertical:true)
                        Toggle("合订为一份 PDF",isOn:$desk.settings.merged).toggleStyle(.switch).font(.system(size:14,weight:.medium)).padding(.top,21)
                    }
                    HStack(alignment:.top,spacing:9) {
                        Image(systemName:"folder.badge.plus").font(.system(size:15))
                        Text("原图和视频另存到 Media 文件夹。PDF 显示视频封面或文件名。").font(.system(size:12)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                    }.padding(.vertical,20).foregroundStyle(Color.quiet)
                }.padding(.horizontal,21)
            }
            Divider()
            VStack(alignment:.leading,spacing:13) {
                let batch = desk.batch
                let warnings = batch.flatMap(\.warnings).count
                if warnings > 0 { Label("\(warnings) 处附件需核对",systemImage:"exclamationmark.triangle").font(.callout).foregroundStyle(.orange) }
                Text("\(batch.count) 篇日记 · \(batch.reduce(0) { $0+$1.photos }) 张照片 · \(batch.reduce(0) { $0+$1.movies }) 段视频")
                    .font(.system(size:13,weight:.medium)).foregroundStyle(Color.quiet)
                Button { desk.pick(.destination) } label: { Label("选择位置并导出",systemImage:"square.and.arrow.up") }
                    .buttonStyle(ActionStyle(main:true)).disabled(batch.isEmpty || desk.settings.formats.isEmpty)
            }.padding(21)
        }
    }
    func heading(_ title: String) -> some View {
        Text(title).font(.system(size:13,weight:.semibold)).foregroundStyle(Color.quiet).padding(.top,24).padding(.bottom,12)
    }
}
