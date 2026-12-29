import XCTest
@testable import VideoCore

/// 0.9: what a very big library adds up to is said in terabytes.
final class BigWordsTests: XCTestCase {
    func testTerabytes() {
        XCTAssertEqual(Words.size(14_244_000_000_000), "14.2 TB")
        XCTAssertEqual(Words.size(999_400_000_000), "999 GB")
        XCTAssertEqual(Words.size(1_000_000_000_000), "1.0 TB")
        XCTAssertEqual(Words.size(412_000_000), "412 MB")
    }
}
