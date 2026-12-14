import Foundation
import AppIntents

enum TiebaAction:String, AppEnum {
    case search, favorite, notifications, sign
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "贴吧功能"
    static var caseDisplayRepresentations: [Self:DisplayRepresentation] = [
        .search:"搜索", .favorite:"我的收藏", .notifications:"我的消息", .sign:"一键签到"
    ]
}

struct OpenTiebaSection:AppIntent {
    static var title:LocalizedStringResource = "打开贴吧功能"
    static var supportedModes:IntentModes { .foreground }
    @Parameter(title:"功能") var destination:TiebaAction

    @MainActor func perform() async throws -> some IntentResult {
        let store = Store.shared
        guard store.draft == nil && !store.login else { return .result() }
        store.path = []
        switch destination {
        case .search: store.navigate(.search(""))
        case .favorite: store.navigate(.favorites)
        case .notifications: store.navigate(.messages(0))
        case .sign: store.navigate(.sign)
        }
        return .result()
    }
}

struct OpenTiebaForum:AppIntent {
    static var title:LocalizedStringResource = "打开指定贴吧"
    static var description = IntentDescription("输入完整吧名或粘贴吧页链接。可将此快捷指令添加到主屏幕。")
    static var supportedModes:IntentModes { .foreground }
    @Parameter(title:"吧名或吧页链接") var forum:String

    @MainActor func perform() async throws -> some IntentResult {
        let store = Store.shared
        guard store.draft == nil && !store.login else { throw Failure("请先完成登录或退出编辑。") }
        guard let destination = EntryPoint.forumShortcut(forum) else { throw Failure("请输入完整吧名或有效的吧页链接。") }
        store.path = []
        store.navigate(destination)
        return .result()
    }
}

struct TiebaShortcuts:AppShortcutsProvider {
    static var appShortcuts:[AppShortcut] {
        AppShortcut(intent:OpenTiebaSection(),phrases:[
            "在\(.applicationName)打开\(\.$destination)",
            "打开\(.applicationName)的\(\.$destination)"
        ],shortTitle:"打开贴吧功能",systemImageName:"bubble.left.and.text.bubble.right")
        AppShortcut(intent:OpenTiebaForum(),phrases:[
            "用\(.applicationName)打开指定贴吧"
        ],shortTitle:"打开指定贴吧",systemImageName:"number")
    }
}
