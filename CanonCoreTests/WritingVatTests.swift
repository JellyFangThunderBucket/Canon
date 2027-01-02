import XCTest
@testable import CanonCore

final class WritingVatTests: XCTestCase {
    func testDescentClampsDepthAndInterpolatesBetweenStops() {
        let vat = WritingVat.indigo
        XCTAssertEqual(vat.color(at: -.infinity), vat.color(at: 0))
        XCTAssertEqual(vat.color(at: .nan), vat.color(at: 0))
        XCTAssertEqual(vat.color(at: -1), vat.color(at: 0))
        XCTAssertEqual(vat.color(at: 2), vat.color(at: 1))
        XCTAssertEqual(vat.color(at: 0.125), vat.color(at: 0).mixed(with: vat.color(at: 0.25), amount: 0.5))
    }

    func testInkChangesForLightAndDeepPigments() {
        for vat in [WritingVat.indigo, .weld, .walnut] {
            XCTAssertEqual(vat.stages.count, 5)
            XCTAssertTrue(vat.color(at: 0).prefersDarkInk)
            XCTAssertFalse(vat.color(at: 1).prefersDarkInk)
        }
        XCTAssertEqual(WritingVat.paper.color(at: 0), WritingVat.paper.color(at: 1))
    }
}
