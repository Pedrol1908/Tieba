import Foundation

extension OfflineRequests {
    @MainActor static func testSigning(client:Client,locked:Client,guest:Client) async throws {
        let server = FixtureServer.shared
        let guide = "/c/f/forum/forumGuide", limits = "/c/f/forum/getforumlist"
        let batch = "/c/c/forum/msign", sign = "/c/c/forum/sign"
        func check(_ request:URLRequest,_ params:[String]) {
            let pairs = String(decoding:request.httpBody!,as:UTF8.self).split(separator:"&").map(String.init)
            precondition(params.allSatisfy { pairs.contains($0) })
        }
        func row(_ id:Int,_ level:Int = 5,signed:Int = 0) -> Object {
            ["forum_id":id,"forum_name":"吧\(id)","level_id":level,"is_sign":signed]
        }
        func page(_ rows:[Object],more:Bool = false) -> Data {
            json(["error_code":"0","is_login":1,"like_forum":rows,"like_forum_has_more":more])
        }
        let first = page([row(10),row(11),row(12)],more:true)
        let last = page([row(12,signed:1),row(13,1),row(14),row(15)])
        await rejected("请先登录") { _ = try await guest.allBars() }
        await server.prepare([
            Step(guide,first) { check($0,["page_no=1","top_forum_num=0","res_num=50","call_from=3","sort_type=3","tbs=mock"]) },
            Step(guide,last) { check($0,["page_no=2"]) },
            Step(guide,page([])),
            Step(guide,json(["is_login":0,"like_forum":[Object]()])),
            Step(guide,json(["like_forum":"unexpected"])),
            Step(guide,page([["forum_id":10]])),
            Step(guide,page([],more:true)),
            Step(guide,first),Step(guide,first),Step(guide,first)
        ])
        let forums = try await locked.allBars()
        precondition(forums.map(\.id) == ["10","11","12","13","14","15"] && forums[2].signed && forums.allSatisfy(\.liked))
        let none = try await locked.allBars()
        precondition(none.isEmpty)
        await rejected("失效") { _ = try await locked.allBars() }
        await rejected("完整") { _ = try await locked.allBars() }
        await rejected("不完整") { _ = try await locked.allBars() }
        await rejected("缺页") { _ = try await locked.allBars() }
        await rejected("重复页") { _ = try await locked.allBars() }
        await rejected("分页过多") { _ = try await locked.allBars(pageLimit:1) }
        print("PASS: followed forums, empty versus malformed lists, overlapping pages, login expiry and bounded paging")

        let rules = json(["level":"3","msign_step_num":"2","can_use":"1"])
        let reward = json(["error_code":0,"user_info":["user_id":"41","is_sign_in":"1","sign_bonus_point":"8"]])
        let agreed = json(["error_code":0,"info":[["forum_id":"10","signed":"1"],["forum_id":"11","signed":"0"]]])
        let error = json(["error_code":17,"error_msg":"测试错误"])
        var writesStarted = 0
        let settings = SignOptions(owner:"41",excluded:SignExclusions(ids:["15"]),delay:0)
        func run(_ session:Client,_ options:() -> SignOptions?) async throws -> SignReport {
            try await session.signForums(forums,options:options,beforeFirstWrite:{ writesStarted += 1 },progress:{ _ in })
        }
        for readOnly in [guest,locked] {
            await rejected { _ = try await run(readOnly) { settings } }
        }
        await rejected("账号") { _ = try await run(client) { SignOptions(owner:"42") } }
        await server.prepare([
            Step(limits,rules) { check($0,["user_id=41"]) },Step(limits,error),
            Step(limits,rules),Step(batch,agreed) { check($0,["forum_ids=10%2C11","user_id=41","tbs=mock"]) },
            Step(sign,reward) { check($0,["fid=11","from_widget=1"]) },
            Step(sign,reward) { check($0,["fid=13"]) }
        ])
        var calls = 0
        await rejected("账号") {
            _ = try await run(client) {
                calls += 1
                return calls == 1 ? settings : nil
            }
        }
        await rejected("测试错误") { _ = try await run(client) { settings } }
        precondition(writesStarted == 0)
        calls = 0
        let mixed = try await run(client) {
            calls += 1
            var live = settings
            if calls > 1 { live.excluded.ids.insert("14") }
            return live
        }
        precondition(writesStarted == 1 && mixed.successes == 3 && mixed.failures == 0)
        precondition(mixed.entries["10"] == "已批量签到" && mixed.entries["11"] == "已签到 · 经验 +8")
        precondition(mixed.entries["13"] != nil && mixed.entries["14"] == nil)
        print("PASS: account change during limits request, commit timing, updated exclusions, batch cap and individual fallback")

        let missing = json(["error_code":0,"info":[["forum_id":"10","signed":"1"]]])
        let negative = json(["error_code":0,"user_info":["user_id":"41","is_sign_in":"0"]])
        let wrong = json(["error_code":0,"user_info":["user_id":"99","is_sign_in":"1"]])
        await server.prepare([
            Step(limits,rules),Step(batch,missing),
            Step(limits,rules),Step(batch,Data(),status:0),
            Step(sign,negative) { check($0,["fid=10","from_widget=0"]) },
            Step(sign,wrong) { check($0,["fid=10"]) },
            Step(sign,reward) { check($0,["fid=11"]) },
            Step(sign,Data(),status:0) { check($0,["fid=13"]) },
            Step(sign,reward) { check($0,["fid=14"]) }
        ])
        await rejected("部分贴吧") { _ = try await run(client) { settings } }
        await rejected { _ = try await run(client) { settings } }
        var single = settings
        single.batch = false; single.bonus = false
        let stopped = try await run(client) { single }
        precondition(stopped.failures == 1 && stopped.entries.count == 1 && stopped.successes == 0)
        single.stopOnError = false
        let resumed = try await run(client) { single }
        precondition(resumed.successes == 2 && resumed.failures == 2 && writesStarted == 5)
        print("PASS: single sign-in state, UID and reward, stop on error, missing batch rows and no repeat on timeouts")

        var names = SignNames()
        precondition(!names.add(" \n "))
        precondition(names.add("  Swift吧 ") && !names.add("sWIFT吧"))
        precondition(names.contains(" SWIFT吧 ") && !names.contains("Swift"))
        names = try JSONDecoder().decode(SignNames.self,from:JSONEncoder().encode(names))
        precondition(names.list == ["Swift吧"])
        names.remove(" swift吧")
        precondition(names.list.isEmpty)
        var named = settings
        for b in forums { precondition(named.excluded.names.add(b.name)) }
        let empty = try await run(client) { named }
        precondition(empty.entries.isEmpty && writesStarted == 5)
        // Allow 10 and 11 at first, then add 10 while the batch limit request is pending.
        // Removing name 15 must not override the legacy ID exclusion.
        for name in ["吧10","吧11","吧13","吧15"] { named.excluded.names.remove(name) }
        let one = json(["error_code":0,"info":[["forum_id":"11","signed":"1"]]])
        await server.prepare([
            Step(limits,rules),
            Step(batch,one) { check($0,["forum_ids=11"]) },
            Step(sign,reward) { check($0,["fid=13"]) }
        ])
        calls = 0
        let scoped = try await run(client) {
            calls += 1
            if calls == 2 { precondition(named.excluded.names.add(" 吧10 ")) }
            return named
        }
        precondition(Set(scoped.entries.keys) == ["11","13"] && writesStarted == 6)
        // For individual requests recheck after the delay, before the first write.
        named.batch = false
        calls = 0
        let changed = try await run(client) {
            calls += 1
            if calls == 3 { _ = named.excluded.names.add("吧11"); _ = named.excluded.names.add("吧13") }
            return named
        }
        precondition(changed.entries.isEmpty && writesStarted == 6)
        print("PASS: exact case-insensitive sign names, old ID rules, live batch and individual exclusions")
    }
}
