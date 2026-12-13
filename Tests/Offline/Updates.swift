import Foundation

extension OfflineRequests {
    static func testReleaseFallback() async throws {
        let server = FixtureServer.shared
        let api = "/repos/Pedrol1908/Tieba/releases"
        let tag = "ios-v1.9.1-25"
        let path = "/Pedrol1908/Tieba/releases"
        let href = "https://github.com\(path)/tag/\(tag)"
        let feed = Data("<feed><entry><link rel=\"alternate\" href=\"\(href)\"/></entry></feed>".utf8)
        let asset = path+"/download/"+tag+"/Tieba-unsigned.ipa"
        let github = "github.com",rest = "api.github.com"
        let cdn = "https://release-assets.githubusercontent.com/github-production-release-asset/42/sample"
        func anonymous(_ request:URLRequest) {
            precondition(request.value(forHTTPHeaderField:"Cookie") == nil)
            precondition(request.value(forHTTPHeaderField:"Authorization") == nil)
            precondition(request.httpBody == nil)
        }
        let blocked = Step(api,Data(),status:403,host:rest,check:anonymous)
        let listing = Step(path+".atom",feed,host:github,check:anonymous)
        await server.prepare([
            blocked,listing,
            Step(asset,Data(),status:302,host:github,headers:["Location":cdn]) {
                anonymous($0)
                precondition($0.httpMethod == "HEAD")
            },
            blocked,listing,Step(asset,Data(),status:404,host:github),
            Step(api,Data(),status:429,host:rest),listing,
            Step(asset,Data(),status:302,host:github,headers:["Location":"https://example.org/"]),
            Step(api,Data(),status:404,host:rest)
        ])
        let latest = try await AppRelease.check()
        precondition(latest.page.absoluteString == href && latest.build == 25)
        await rejected("HTTP 403") { _ = try await AppRelease.check() }
        await rejected("HTTP 429") { _ = try await AppRelease.check() }
        await rejected("HTTP 404") { _ = try await AppRelease.check() }
        print("PASS: anonymous GitHub 403 fallback, HEAD only, missing IPA, unexpected redirect and unrelated errors")
    }
}
