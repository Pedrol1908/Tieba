import SwiftUI
import BackgroundTasks
import UserNotifications

final class InboxDelegate:NSObject,UNUserNotificationCenterDelegate {
    static let shared = InboxDelegate()
    static func install() { UNUserNotificationCenter.current().delegate = shared }
    static func identifier(_ kind:Int) -> String { "tieba-inbox-\(kind)" }
    static func clearRead(_ counts:InboxCounts) {
        let values = counts.values
        let identifiers = values.indices.filter { values[$0] == 0 }.map(identifier) + ["tieba-inbox"]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers:identifiers)
        center.removeDeliveredNotifications(withIdentifiers:identifiers)
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let kind = info["kind"] as? Int,let token = info["session"] as? String else { return }
        await MainActor.run {
            let store = Store.shared
            guard store.notificationsEnabled,
                  let route = InboxCounts.destination(kind:kind,token:token,active:store.prefs.noticeToken) else { return }
            store.navigate(route)
        }
    }
}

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
        try Task.checkCancellation()
        let ids = SignPlan.eligible(bars,limits:limits)
        guard !ids.isEmpty else { return [] }
        let result = try await form("/c/c/forum/msign",["forum_ids":ids.joined(separator:","),"authsid":"null","user_id":account?.id ?? ""])
        return try SignPlan.confirmed(result,requested:ids)
    }
}

extension Store {
    var autoEnabled:Bool { canWrite && !selected.isEmpty && prefs.autoOwner == selected }
    var notificationsEnabled:Bool { account != nil && prefs.notifyOwner == selected }
    func setNotifications(_ enabled:Bool) {
        let allowed = enabled && account != nil
        prefs.notifyOwner = allowed ? selected : ""
        prefs.noticeToken = allowed ? UUID().uuidString : nil
        prefs.notificationCounts = allowed ? inbox : nil
        InboxDelegate.clearRead(InboxCounts())
    }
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
            let before = inbox
            await updateInbox()
            let current = inbox
            let labels = ["回复我的","@ 我的","收到的赞"]
            for kind in current.increases(since:before) {
                guard !Task.isCancelled,selected == owner,notificationsEnabled,let token = prefs.noticeToken,
                      UIApplication.shared.applicationState == .background else { break }
                let content = UNMutableNotificationContent()
                content.title = labels[kind]; content.body = "有 \(current.values[kind]) 条未读消息"
                content.userInfo = ["kind":kind,"session":token]
                content.sound = .default
                let request = UNNotificationRequest(identifier:InboxDelegate.identifier(kind),content:content,trigger:nil)
                try? await UNUserNotificationCenter.current().add(request)
                if prefs.noticeToken != token { InboxDelegate.clearRead(InboxCounts()); break }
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
                if index > 0 { try await Task.sleep(for:.seconds(prefs.nextSignDelay)) }
                guard !Task.isCancelled, selected == owner, autoEnabled, !manualSigning else { return }
                guard !prefs.excluded.contains(bar.id) else { continue }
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
