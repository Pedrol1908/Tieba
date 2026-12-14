import Foundation

let schema = try Schema.load(URL(fileURLWithPath: "iOS/Schema.json"))
let wire = Wire(schema)
precondition(schema.routes.count == 25 && schema.messages.count == 360)
for route in schema.routes.values {
    let request = try wire.encode(route.request, ["data": Object()])
    let decoded = try wire.decode(route.request, request)
    precondition(decoded["data"].present)
    precondition(route.path.hasPrefix("/c/") && schema.messages[route.response] != nil)
}
let transmit = try wire.encode("tieba.pbPage.PbPageRequestData",["app_transmit_data":["wise_sample_id":"1212"]])
let restoredTransmit = try wire.decode("tieba.pbPage.PbPageRequestData",transmit)
precondition(restoredTransmit["app_transmit_data"]["wise_sample_id"].value == "1212")
let lookup = schema.routes["GetUserByTiebaUid"]!
let sample = try wire.encode(lookup.request, ["data": ["tieba_uid":"12345678"]])
precondition(sample == Data([10,10,18,8] + Array("12345678".utf8)))
let extreme = try wire.encode("tieba.ThreadInfo", ["id": Int64.max, "richAbstract": [["text":"示例🙂"],["text":"测试"]]])
let node = try wire.decode("tieba.ThreadInfo", extreme + Data([0xf8,0x7f,1]))
precondition(node["id"].value == String(Int64.max))
precondition(node["richAbstract"].list.map { $0["text"].value } == ["示例🙂","测试"])
let packed = try wire.decode("tieba.frsPage.FrsPageResponseData", Data([0x42,3,1,0x80,1]))
precondition(packed["thread_id_list"].list.map(\.int) == [1,128])
for broken: [UInt8] in [[], [0], [0x80], [10,3,1], [8,0xff], [8]+Array(repeating:255,count:11),[10,255,255,255,255,127]] {
    precondition((try? wire.decode(lookup.request, Data(broken))) == nil)
}
precondition("http://example.com/p".secureURL?.scheme == "https")
precondition("javascript:alert(1)".secureURL == nil)
print("PASS: 25 RPCs, 360 messages, Unicode, unknown fields, packed numbers, 64-bit IDs and malformed data")
try testModels(wire)
try testUpdates(wire)
try testDiscovery()
try testForumPreferencesAndLikes()
testNavigationAndImages()
try testReadingAndUpload()
try testWallpapers()
try testDifferences()
