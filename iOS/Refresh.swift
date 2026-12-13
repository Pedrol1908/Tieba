import SwiftUI
import BackgroundTasks
import UserNotifications

enum RefreshPolicy {
    static let identifier = "io.github.pedrol1908.tieba.refresh"
    static func window(_ now:Date,minutes:Int,calendar:Calendar = .current) -> Date {
        let bounded = max(0,min(1439,minutes))
        return calendar.date(bySettingHour:bounded/60,minute:bounded%60,second:0,of:now) ?? now
    }
    static func dateToken(_ now:Date,calendar:Calendar = .current) -> String {
        let day = calendar.dateComponents([.year,.month,.day],from:now)
        return "\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
    }
}

extension Client {
    func groupSign(_ bars:[Bar]) async throws -> Set<String> {
        try Access.check(false,safe:safe,account:account)
        let limits = try await form("/c/f/forum/getforumlist")
        guard let level = Int(limits["level"].value), limits["msign_step_num"].int > 0 else { return [] }
        let ids = bars.filter { !$0.signed && $0.level >= level }.prefix(limits["msign_step_num"].int).map(\.id)
        guard !ids.isEmpty else { return [] }
        let result = try await form("/c/c/forum/msign",["forum_ids":ids.joined(separator:","),"authsid":"null","user_id":account?.id ?? ""])
        guard !result["is_timeout"].yes, !result["info"].list.isEmpty else {
            throw Failure(result.text("timeout_notice","sign_notice").or("批量签到结果不确定，请刷新后核对"))
        }
        let status = result["info"].list
        let reported = Set(status.map { $0["forum_id"].value })
        guard Set(ids).isSubset(of:reported) else { throw Failure("部分贴吧未返回结果，请刷新确认") }
        return Set(status.filter { $0["signed"].yes }.map { $0["forum_id"].value })
    }
}

extension Store {
    var autoEnabled:Bool { canWrite && !selected.isEmpty && prefs.autoOwner == selected }
    var notificationsEnabled:Bool { account != nil && prefs.notifyOwner == selected }
    func scheduleRefresh() {
        let scheduler = BGTaskScheduler.shared
        scheduler.cancel(taskRequestWithIdentifier:RefreshPolicy.identifier)
        guard autoEnabled || notificationsEnabled else { return }
        let request = BGAppRefreshTaskRequest(identifier:RefreshPolicy.identifier)
        let now = Date()
        let today = RefreshPolicy.window(now,minutes:prefs.signMinute)
        let tomorrow = Calendar.current.date(byAdding:.day,value:1,to:today) ?? now.addingTimeInterval(86400)
        let due = today > now || prefs.lastAutoDay != RefreshPolicy.dateToken(now) ? max(today,now.addingTimeInterval(60)) : tomorrow
        request.earliestBeginDate = notificationsEnabled ? min(autoEnabled ? due:tomorrow,now.addingTimeInterval(1800)) : due
        Task { @MainActor in
            guard autoEnabled || notificationsEnabled else { return }
            do { try await scheduler.submitTaskRequest(request); lastBackgroundError = "" }
            catch { lastBackgroundError = "系统未接受后台刷新，请检查设置中的后台 App 刷新。应用仍会在打开时检查。" }
        }
    }
    func runScheduled() async {
        guard !backgroundBusy else { return }
        let owner = selected
        guard !owner.isEmpty && (autoEnabled || notificationsEnabled) else { return }
        backgroundBusy = true
        defer { backgroundBusy = false; scheduleRefresh() }
        if notificationsEnabled {
            let before = unread
            await updateInbox()
            if selected == owner && notificationsEnabled && unread > before && UIApplication.shared.applicationState == .background {
                let content = UNMutableNotificationContent()
                content.title = "贴吧 Lite"; content.body = "有 \(unread) 条未读消息"
                content.sound = .default
                let request = UNNotificationRequest(identifier:"tieba-inbox",content:content,trigger:nil)
                try? await UNUserNotificationCenter.current().add(request)
            }
        }
        let now = Date(), day = RefreshPolicy.dateToken(Date())
        guard !Task.isCancelled, autoEnabled && selected == owner, !manualSigning,
              now >= RefreshPolicy.window(now,minutes:prefs.signMinute),prefs.lastAutoDay != day else { return }
        do {
            let current = try await client.validated()
            guard !Task.isCancelled, current.id == owner, selected == owner, autoEnabled else { return }
            try store(current,activate:false)
            let list = try await client.allBars().filter { !$0.signed && !prefs.excluded.contains($0.id) }
            guard !Task.isCancelled, selected == owner, autoEnabled, !manualSigning else { return }
            // Do not replay an ambiguous write if the process is suspended or killed.
            prefs.lastAutoDay = day
            prefs.autoReport = "\(day) · 开始处理 \(list.count) 个吧"
            var signed = Set<String>()
            if prefs.useMSign && !list.isEmpty { signed = try await client.groupSign(list) }
            guard selected == owner, autoEnabled else { return }
            var failures = 0
            for (index,bar) in list.filter({ !signed.contains($0.id) }).enumerated() {
                if index > 0 { try await Task.sleep(for:.seconds(prefs.signDelay)) }
                guard !Task.isCancelled, selected == owner, autoEnabled, !manualSigning else { return }
                do { try await client.sign(bar,bonus:prefs.doubleXP); signed.insert(bar.id) }
                catch { failures += 1; if prefs.failStop { break } }
                guard selected == owner, autoEnabled else { return }
                prefs.autoReport = "\(day) · 成功 \(signed.count)，失败 \(failures)，共 \(list.count) 个吧"
            }
            guard selected == owner, autoEnabled else { return }
            prefs.autoReport = "\(day) · 成功 \(signed.count)，失败 \(failures)，共 \(list.count) 个吧"
        } catch {
            if selected == owner { prefs.autoReport = "\(day) · " + (Task.isCancelled ? "系统中断了任务，请检查签到结果" : error.localizedDescription) }
        }
    }
}

struct ScheduledOptions:View {
    @EnvironmentObject var store:Store
    @State private var confirm = false
    var body:some View {
        Section {
            Toggle("官方批量签到",isOn:$store.prefs.useMSign)
            Toggle("遇到错误停止",isOn:$store.prefs.failStop)
            Toggle("每日自动签到",isOn:Binding(get:{ store.autoEnabled },set:{ on in
                if on { confirm = true } else { store.prefs.autoOwner = ""; store.scheduleRefresh() }
            }))
            if store.autoEnabled {
                DatePicker("每天最早执行时间",selection:Binding(get:{
                    RefreshPolicy.window(Date(),minutes:store.prefs.signMinute)
                },set:{ date in
                    let c = Calendar.current.dateComponents([.hour,.minute],from:date)
                    store.prefs.signMinute = (c.hour ?? 0)*60 + (c.minute ?? 0)
                    store.scheduleRefresh()
                }),displayedComponents:.hourAndMinute)
                if !store.prefs.autoReport.isEmpty { Text(store.prefs.autoReport).font(.footnote) }
            }
            if !store.lastBackgroundError.isEmpty { Text(store.lastBackgroundError).font(.footnote).foregroundStyle(.secondary) }
        } header: { Text("签到方式") } footer: {
            Text("批量模式会优先处理符合等级的吧，其余逐个签到。自动签到仅针对当前账号，开启安全模式后关闭。iOS 决定后台运行时间，未运行时会在下次打开应用时检查。")
        }
        .confirmationDialog("允许每天自动给当前账号的关注贴吧签到？已排除的吧不会参与。",isPresented:$confirm,titleVisibility:.visible) {
            Button("启用自动签到") {
                store.prefs.autoOwner = store.selected
                store.scheduleRefresh()
            }
        }
    }
}
