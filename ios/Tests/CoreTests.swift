import XCTest
@testable import Core

final class CoreTests: XCTestCase {
    func testRSA() throws {
        let a = try Client.encrypted("+86")
        XCTAssertEqual(Data(base64Encoded: a)?.count, 128)
        XCTAssertNotEqual(a, try Client.encrypted("+86"))
    }
    func testUnicode() throws {
        let body = try Message.outgoing("你好\n🎉", chat:"test", local:"example")
        XCTAssertEqual(Message(body).text, "你好\n🎉")
        XCTAssertEqual(body.str("message_type"), "9")
    }
    func testMerge() {
        let a = Message(["message_id":"2","send_time":1700000000000000])
        let b = Message(["message_id":"10","send_time":1700000000])
        XCTAssertEqual(a.date,b.date)
        XCTAssertEqual(Message.merged([b],[a,b]).map(\.id),["2","10"])
    }
    func testEndOfHistory() throws {
        let page = try Page(["list":[["message_id":"2"]],"last_id":"x"], cursor:"x")
        XCTAssertNil(page.next)
        XCTAssertThrowsError(try Page([:],cursor:""))
    }
    func testChallenge() throws {
        let input = #"{"session_id":"test","data":{"gt":"sample","risk_type":"word"}}"#
        let challenge = try Challenge(input)
        XCTAssertTrue(challenge.v4)
        XCTAssertTrue(challenge.options.contains("userInfo"))
        XCTAssertThrowsError(try challenge.header("{}"))
        XCTAssertThrowsError(try Challenge(input.replacingOccurrences(of:"sample",with:"</script>")))
    }
}
    func testDayJumpUsesFirstMessageAndExclusiveEnd() {
        let day = DateInterval(start: Date(timeIntervalSince1970: 1000), duration: 100)
        let before = Message(["message_id":"1", "send_time":999])
        let first = Message(["message_id":"2", "send_time":1000])
        let later = Message(["message_id":"3", "send_time":1010])
        let after = Message(["message_id":"4", "send_time":1100])
        XCTAssertEqual(Reading.lookup([later,after], day: day, hasMore: true), .earlier)
        XCTAssertEqual(Reading.lookup([before,after], day: day, hasMore: true), .empty)
        XCTAssertEqual(Reading.lookup([first,later], day: day, hasMore: true), .found("2"))
        XCTAssertEqual(Reading.lookup([later], day: day, hasMore: false), .found("3"))
    }

    func testLocalRemarks() {
        XCTAssertNotEqual(Reading.remarkKey(account:"a",chat:"b.c"), Reading.remarkKey(account:"a.b",chat:"c"))
        XCTAssertEqual(Reading.clean("  小云  "), "小云")
        XCTAssertEqual(Reading.clean("   "), "")
        XCTAssertEqual(Reading.clean(String(repeating: "🌙", count: 33)).count, 32)
    }

