import CoreFoundation
import XCTest
import LyriaCore

final class TagEncodingTests: XCTestCase {
    func testUTF8MojibakeRepairsChinese() throws {
        let mojibake = try misreadLatin1("周杰伦", encoding: .utf8)
        XCTAssertNotEqual(mojibake, "周杰伦")
        XCTAssertEqual(TagEncoding.repair(mojibake), "周杰伦")
    }

    func testGBKMojibakeRepairsChinese() throws {
        let mojibake = try misreadLatin1("七里香", encoding: gbk95)
        XCTAssertNotEqual(mojibake, "七里香")
        XCTAssertEqual(TagEncoding.repair(mojibake), "七里香")
    }

    func testShiftJISMojibakeRepairsHiragana() throws {
        let mojibake = try misreadLatin1("こんにちは", encoding: .shiftJIS)
        XCTAssertNotEqual(mojibake, "こんにちは")
        XCTAssertEqual(TagEncoding.repair(mojibake), "こんにちは")
    }

    func testShiftJISWindows1252MojibakeRepairsHiragana() throws {
        let mojibake = try misreadWindows1252("こんにちは", encoding: .shiftJIS)
        XCTAssertNotEqual(mojibake, "こんにちは")
        XCTAssertTrue(mojibake.contains("\u{201A}"))
        XCTAssertEqual(TagEncoding.repair(mojibake), "こんにちは")
    }

    func testBig5MojibakeRepairsChinese() throws {
        let mojibake = try misreadLatin1("你好", encoding: big5)
        XCTAssertNotEqual(mojibake, "你好")
        XCTAssertEqual(TagEncoding.repair(mojibake), "你好")
    }

    func testGBKAndBig5DualSuccessLeavesUnchanged() throws {
        let mojibake = try misreadLatin1("周杰伦", encoding: gbk95)
        XCTAssertNotEqual(mojibake, "周杰伦")
        XCTAssertEqual(TagEncoding.repair(mojibake), mojibake)
    }

    func testAlreadyCorrectChineseUnchanged() {
        XCTAssertEqual(TagEncoding.repair("周杰伦"), "周杰伦")
        XCTAssertEqual(TagEncoding.repair("七里香"), "七里香")
        XCTAssertEqual(TagEncoding.repair("こんにちは"), "こんにちは")
    }

    func testLatinCafeUnchanged() throws {
        XCTAssertEqual(TagEncoding.repair("café"), "café")
        let utf8Mojibake = try misreadLatin1("café", encoding: .utf8)
        XCTAssertEqual(utf8Mojibake, "cafÃ©")
        XCTAssertEqual(TagEncoding.repair(utf8Mojibake), "cafÃ©")
    }

    func testReplacementCharacterUnchanged() {
        let text = "坏\u{FFFD}题"
        XCTAssertEqual(TagEncoding.repair(text), text)
    }

    func testShiftJISKanaExceptionBeatsGBKHan() throws {
        let bytes = try encode("こんにちは", encoding: .shiftJIS)
        XCTAssertNotNil(String(data: bytes, encoding: gbk95))
        let mojibake = try misreadLatin1("こんにちは", encoding: .shiftJIS)
        XCTAssertEqual(TagEncoding.repair(mojibake), "こんにちは")
    }

    func testRepairIsIdempotent() throws {
        let repaired = TagEncoding.repair(try misreadLatin1("七里香", encoding: gbk95))
        XCTAssertEqual(repaired, "七里香")
        XCTAssertEqual(TagEncoding.repair(repaired), "七里香")
    }

    func testDecideRepairsBeforeNormalize() throws {
        let title = try misreadLatin1("七里香", encoding: gbk95)
        let decision = EntityID.decide(title: title, artist: "  周杰伦  ", album: "叶惠美")
        XCTAssertEqual(decision.normalizedTitle, "七里香")
        XCTAssertEqual(decision.normalizedArtist, "周杰伦")
        XCTAssertFalse(decision.encodingSuspect)
        XCTAssertEqual(decision.artistID, EntityID.artist(normalizedName: "周杰伦"))
        XCTAssertEqual(decision.albumID, EntityID.album(normalizedName: "叶惠美"))
    }

    func testUnmappableScalarUnchanged() {
        let text = "song\u{0100}"
        XCTAssertEqual(TagEncoding.repair(text), text)
    }

    private var gbk95: String.Encoding {
        String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GBK_95.rawValue)
            )
        )
    }

    private var big5: String.Encoding {
        String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.big5.rawValue)
            )
        )
    }

    private func encode(_ text: String, encoding: String.Encoding) throws -> Data {
        let data = text.data(using: encoding, allowLossyConversion: false)
        return try XCTUnwrap(data)
    }

    private func misreadLatin1(_ text: String, encoding: String.Encoding) throws -> String {
        latin1String(try encode(text, encoding: encoding))
    }

    private func misreadWindows1252(_ text: String, encoding: String.Encoding) throws -> String {
        let data = try encode(text, encoding: encoding)
        return try XCTUnwrap(String(data: data, encoding: .windowsCP1252))
    }

    private func latin1String(_ data: Data) -> String {
        var text = ""
        for byte in data {
            text.unicodeScalars.append(Unicode.Scalar(UInt32(byte))!)
        }
        return text
    }
}
