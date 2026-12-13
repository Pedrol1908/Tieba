import Foundation

func testNavigationAndImages() {
    let custom:[SectionTab] = [.messages,.lookup,.home,.lookup,.forums,.me]
    let guest = SectionTab.pages(order:custom,hidden:[.me,.home],signedIn:false)
    precondition(guest == [.lookup,.forums] && SectionTab.messages.resolved(in:guest) == .lookup)
    precondition(SectionTab.forums.resolved(in:guest) == .forums)
    precondition(SectionTab.pages(order:custom,hidden:SectionTab.allCases,signedIn:true) == [.home])
    let restored = SectionTab.pages(order:custom,hidden:[],signedIn:true)
    precondition(restored == [.messages,.lookup,.home,.forums,.me])
    for signedIn in [false,true] {
        for mask in 0..<32 {
            let hidden = SectionTab.allCases.enumerated().compactMap { (offset,item) in mask & (1 << offset) == 0 ? nil : item }
            let tabs = SectionTab.pages(order:custom,hidden:hidden,signedIn:signedIn)
            precondition(!tabs.isEmpty && tabs.count == Set(tabs).count && (signedIn || !tabs.contains(.messages)))
            for item in SectionTab.allCases { precondition(tabs.contains(item.resolved(in:tabs))) }
        }
    }
    precondition(HomeSection.pages(recommended:false,hot:false,following:true,lookup:false,signedIn:false) == [.topics])
    precondition(HomeSection.pages(recommended:true,hot:true,following:true,lookup:true,signedIn:true) ==
                 [.recommended,.topics,.following,.lookup,.hot])
    for wifi in [false,true] {
        precondition(ImageLoadMode.automatic.automaticLoad(wifi:wifi))
        precondition(ImageLoadMode.automatic.preferOriginal(wifi:wifi) == wifi)
        precondition(ImageLoadMode.wifiOnly.automaticLoad(wifi:wifi) == wifi)
        precondition(ImageLoadMode.original.preferOriginal(wifi:wifi))
        precondition(!ImageLoadMode.manual.automaticLoad(wifi:wifi))
    }
    let large = "https://tiebapic.baidu.com/forum/pic/item/picture2.jpg"
    let small = "https://tiebapic.baidu.com/forum/small/picture2.jpg"
    let story = Story(Node(["media":[["originPic":large,"srcPic":small]]]))
    precondition(story.pictures == [large] && story.previews[large] == small)
    let segment = Segment(Node(["type":3,"originSrc":large,"cdnSrc":small]))
    precondition(segment.image == large && segment.preview == small)
    print("PASS: 64 bottom bar combinations, tab fallback, home sections and Wi-Fi image policies")
    let filter = RecommendationScope(owner:"41",enabled:true,revision:1)!
    precondition(RecommendationScope(owner:nil,enabled:true,revision:1) == nil)
    precondition(RecommendationScope(owner:"41",enabled:false,revision:1) == nil)
    precondition(RecommendationScope(owner:"42",enabled:true,revision:1) != filter)
    precondition(RecommendationScope(owner:"41",enabled:true,revision:2) != filter)
    let renamed = Story(Node(["forumId":"9007199254740993","forumName":"新名称"]))
    let unrelated = Story(Node(["forumId":"99","forumName":"新名称"]))
    let nested = Story(Node(["forumId":"0","forumInfo":["id":"9007199254740993"]] as Object))
    let ids:Set<String> = ["9007199254740993"]
    precondition(filter.permits(renamed,followed:ids) && filter.permits(nested,followed:ids))
    precondition(!filter.permits(renamed,followed:[]) && !filter.permits(unrelated,followed:ids))
    precondition(!filter.permits(Story(),followed:["","0"]))
    print("PASS: scoped recommendations use forum IDs, isolate owners, refresh on follow changes and hide unknown forums")
}
