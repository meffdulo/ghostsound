import XCTest
#if SWIFT_PACKAGE
@testable import GhostSoundCore
#else
@testable import GhostSound
#endif

final class CatalogTests: XCTestCase {
    func testTimeFormatting() {
        XCTAssertEqual(65.9.clock, "1:05")
        XCTAssertEqual((-2.0).clock, "0:00")
        XCTAssertEqual(Double.nan.clock, "0:00")
    }
    func testLinkedAndUnpartitionedPages() throws {
        let linked = try JSONDecoder().decode(Page<Int>.self, from:Data(#"{"collection":[1,2],"next_href":"https://api.soundcloud.com/tracks?cursor=abc"}"#.utf8))
        XCTAssertEqual(linked.collection,[1,2])
        XCTAssertEqual(linked.next_href?.query,"cursor=abc")
        let plain = try JSONDecoder().decode(Page<Int>.self,from:Data("[3]".utf8))
        XCTAssertEqual(plain.collection,[3]); XCTAssertNil(plain.next_href)
    }
    func testPixelBrightnessDeterminesGlyphAndRow() {
        XCTAssertEqual(Luminance.grid([0,255,255,0],columns:2,intensity:1)," @\n@ ")
        XCTAssertNotEqual(Luminance.grid([64],columns:1,intensity:0.5),Luminance.grid([64],columns:1,intensity:2))
    }
    func testEQPresetsAndHeadroom() {
        for name in EQCurve.names {
            let curve = EQCurve.preset(name)
            XCTAssertEqual(curve.gains.count,10)
            XCTAssertLessThanOrEqual((curve.gains.max() ?? 0) + curve.preamp,0)
        }
        XCTAssertEqual(EQCurve.preset("Flat"),EQCurve())
    }
    func testLibraryRoundTrip() throws {
        var shelf = Shelf()
        shelf.favorites = ["phase"]
        shelf.lists = [RecordList(title:"Late listening",tracks:["relay","phase"])]
        let result = try JSONDecoder().decode(Shelf.self,from:JSONEncoder().encode(shelf))
        XCTAssertEqual(result.favorites,shelf.favorites)
        XCTAssertEqual(result.lists,shelf.lists)
    }
}

#if canImport(AVFoundation) && !SWIFT_PACKAGE
import AVFoundation

final class AudioTests: XCTestCase {
    func testSpectrumOfSilenceAndTwoTones() throws {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024))
        buffer.frameLength = 1024
        let analyzer = SpectrumAnalyzer()
        let channel = try XCTUnwrap(buffer.floatChannelData?[0])
        for i in 0..<1024 { channel[i] = 0 }
        XCTAssertEqual(analyzer.read(buffer), Array(repeating: Float(0), count: 32))
        func peak(_ frequency: Double) throws -> Int {
            for i in 0..<1024 { channel[i] = Float(0.5 * sin(2 * .pi * frequency * Double(i) / 44100)) }
            let bins = try XCTUnwrap(analyzer.read(buffer))
            let maximum = try XCTUnwrap(bins.max())
            XCTAssertGreaterThan(maximum, 0.6)
            return try XCTUnwrap(bins.firstIndex(of:maximum))
        }
        let low = try peak(220), high = try peak(4000)
        XCTAssertLessThan(low, high)
    }
}
#endif
