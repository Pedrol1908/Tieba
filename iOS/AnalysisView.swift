import SwiftUI
import Charts

struct AnalysisView:View {
    let uid:String
    @EnvironmentObject var store:Store
    @State private var pages = 5
    @State private var records:[Story] = []
    @State private var stats = Statistics()
    @State private var progress = false
    @State private var loaded = false
    @State private var term = ""
    @State private var note = ""
    @State private var scope = 0
    var results:[Story] {
        records.filter { s in
            (scope == 0 || (scope == 1 ? !s.isReply : s.isReply)) &&
            (term.clean.isEmpty || (s.title+"\n"+s.detail+"\n"+s.bar).localizedCaseInsensitiveContains(term.clean))
        }
    }
    var body:some View {
        List {
            Section {
                Picker("主题与回帖各读取",selection:$pages) {
                    ForEach([1,3,5,10,20],id:\.self) { Text("\($0) 页").tag($0) }
                }
                if progress { ProgressView("正在汇总公开发言") }
                if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
            } footer: { Text("仅统计本次读取到的公开内容。已删除、受限或未加载的发言不计入结果。") }
            if loaded && stats.total > 0 {
                Section("发言概览") {
                    LabeledContent("发言总计",value:String(stats.total))
                    LabeledContent("主题 / 回帖",value:"\(stats.threads) / \(stats.total-stats.threads)")
                    LabeledContent("活跃贴吧",value:String(stats.forums.count))
                    if stats.first > 0 {
                        LabeledContent("最早",value:stats.first.date.formatted(date:.numeric,time:.omitted))
                        LabeledContent("最近",value:stats.last.date.formatted(date:.numeric,time:.omitted))
                    }
                }
                if !stats.months.isEmpty {
                    Section("按月统计") { chart(stats.months) }
                    Section("活跃时段") { chart(stats.hours) }
                }
                if !stats.forums.isEmpty {
                    Section("活跃贴吧") {
                        ForEach(stats.forums.prefix(12)) { b in
                            Button { term = b.name } label:{ LabeledContent(b.name.barLabel,value:"\(b.count) 次") }
                        }
                    }
                }
                if !stats.keywords.isEmpty {
                    Section("高频词 · 点按筛选") {
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:84))],spacing:12) {
                            ForEach(stats.keywords) { word in
                                Button { term = word.name } label: {
                                    Text("\(word.name) \(word.count)").lineLimit(1).minimumScaleFactor(0.65).font(.subheadline)
                                }.buttonStyle(.bordered)
                            }
                        }.padding(.vertical,6)
                    }
                }
                Section("发言记录") {
                    TextField("搜索关键词或吧名",text:$term)
                    Picker("类型",selection:$scope) { Text("全部").tag(0); Text("主题").tag(1); Text("回复").tag(2) }.pickerStyle(.segmented)
                    let filtered = results
                    Text("共 \(filtered.count) 条").font(.caption).foregroundStyle(.secondary)
                    ForEach(filtered) { item in
                        Button { store.open(item) } label: {
                            VStack(alignment:.leading,spacing:6) {
                                Text(item.title).font(.headline).lineLimit(2)
                                if !item.detail.isEmpty { Text(item.detail).lineLimit(3) }
                                Text(item.bar.barLabel+" · "+item.time.relative).font(.caption).foregroundStyle(.secondary)
                            }
                        }.buttonStyle(.plain)
                    }
                }
            } else if loaded { StatusView(message:"没有可分析的公开发言") }
        }.navigationTitle("发言分析").task(id:pages) { await load() }.refreshable { await load() }
    }
    func chart(_ data:[Bucket]) -> some View {
        Chart(data) { b in
            BarMark(x:.value("时间",b.name),y:.value("条数",b.count)).cornerRadius(4)
        }.chartXAxis { AxisMarks(values:data.enumerated().compactMap { $0.offset % max(1,data.count/4) == 0 ? $0.element.name : nil }) }.frame(height:150).padding(.vertical)
    }
    func load() async {
        progress = true; note = ""; loaded = false
        defer { if !Task.isCancelled { progress = false } }
        do {
            let out = try await store.client.analyze(uid,pages:pages)
            try Task.checkCancellation()
            (records,stats,note) = out
            loaded = true
        } catch { if !Task.isCancelled { note = error.localizedDescription } }
    }
}
