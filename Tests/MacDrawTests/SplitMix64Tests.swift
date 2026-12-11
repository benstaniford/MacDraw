import XCTest
@testable import MacDraw

final class SplitMix64Tests: XCTestCase {
    func testSameSeedSameSequence() {
        var a = SplitMix64(state: 123), b = SplitMix64(state: 123)
        for _ in 0..<100 { XCTAssertEqual(a.next(), b.next()) }
    }

    func testDifferentSeedsDiffer() {
        var a = SplitMix64(state: 1), b = SplitMix64(state: 2)
        XCTAssertNotEqual(a.next(), b.next())
    }

    func testKnownValue() {
        // Reference output of SplitMix64 seeded with 0.
        var r = SplitMix64(state: 0)
        XCTAssertEqual(r.next(), 0xE220_A839_7B1D_CDAF)
    }

    func testRanges() {
        var r = SplitMix64(state: 99)
        for _ in 0..<10_000 {
            let u = r.unit()
            XCTAssertGreaterThanOrEqual(u, 0)
            XCTAssertLessThan(u, 1)
            let s = r.signed()
            XCTAssertGreaterThanOrEqual(s, -1)
            XCTAssertLessThan(s, 1)
        }
    }
}
