import Foundation

struct Bucket:Identifiable, Equatable {
    var name:String, count:Int
    var id:String { name }
}
struct Statistics {
    var months = [Bucket](), hours = [Bucket](), forums = [Bucket](), keywords = [Bucket]()
    var total = 0, threads = 0, first = 0, last = 0
    static func frequency(_ dict:[String:Int]) -> [Bucket] {
        dict.map { Bucket(name:$0.key,count:$0.value) }
            .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }
    // TextAnalyzer.kt uses Chinese bigrams/trigrams, suppressing frequent 2-character subsets.
    static func words(_ strings:[String]) -> [Bucket] {
        let stop = Set("的了是我你他她它在有和就不也都要会说这那吗吧啊呢很还被把给对与及个们为以之而且或于上下中里后前时么什怎如但并去过")
        var counts:[String:Int] = [:]
        for text in strings {
            var preceding = [Character]()
            for ch in text {
                guard let scalar = ch.unicodeScalars.first, (0x4e00...0x9fa5).contains(scalar.value), !stop.contains(ch) else {
                    preceding.removeAll(keepingCapacity:true); continue
                }
                preceding.append(ch)
                if preceding.count >= 2 { counts[String(preceding.suffix(2)),default:0] += 1 }
                if preceding.count == 3 { counts[String(preceding),default:0] += 1; preceding.removeFirst() }
            }
        }
        var suppressed = Set<String>()
        for (key,n) in counts where n >= 2 && key.count == 3 {
            let a = String(key.prefix(2)), b = String(key.suffix(2))
            if n*10 >= max(counts[a] ?? 0,counts[b] ?? 0)*7 { suppressed.insert(a); suppressed.insert(b) }
        }
        return Array(frequency(counts.filter { $0.value >= 2 && !suppressed.contains($0.key) }).prefix(50))
    }
    init(_ stories:[Story] = []) {
        total = stories.count; threads = stories.filter { !$0.isReply }.count
        var byMonth = [String:Int](), byHour = Array(repeating:0,count:24), byBar = [String:Int]()
        let calendar = Calendar(identifier:.gregorian)
        for story in stories {
            if !story.bar.isEmpty { byBar[story.bar,default:0] += 1 }
            guard story.time > 0 else { continue }
            let d = calendar.dateComponents([.year,.month,.hour],from:story.time.date)
            if let y = d.year, let m = d.month { byMonth[String(format:"%04d-%02d",y,m),default:0] += 1 }
            if let h = d.hour, byHour.indices.contains(h) { byHour[h] += 1 }
            first = first == 0 ? story.time : min(first,story.time)
            last = max(last,story.time)
        }
        months = byMonth.keys.sorted().map { Bucket(name:$0,count:byMonth[$0] ?? 0) }
        hours = byHour.enumerated().map { Bucket(name:"\($0.offset) 时",count:$0.element) }
        forums = Self.frequency(byBar)
        keywords = Self.words(stories.map { $0.title + "\n" + $0.detail })
    }
}
extension Client {
    func analyze(_ uid:String,pages:Int) async throws -> ([Story],Statistics,String) {
        var stories = [Story](), notes = Set<String>()
        for reply in [false,true] {
            var cursor = Cursor()
            for _ in 0..<pages {
                try Task.checkCancellation()
                do {
                    let page = try await load(.posts(uid,reply),cursor:cursor)
                    if !page.note.isEmpty { notes.insert(page.note) }
                    let count = stories.count
                    stories = (stories+page.stories).unique()
                    cursor = page.next
                    if stories.count == count || !cursor.hasMore { break }
                } catch {
                    try Task.checkCancellation()
                    notes.insert((reply ? "回帖":"主题帖") + " · " + error.localizedDescription)
                    break
                }
            }
        }
        try Task.checkCancellation()
        stories.sort { $0.time > $1.time }
        return (stories,Statistics(stories),notes.sorted().joined(separator:"\n"))
    }
}
