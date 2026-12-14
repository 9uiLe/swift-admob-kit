@testable import AdMobKit
import StoreKit
import XCTest

final class StoreDistributionTests: XCTestCase {
    func testStoreEnvironmentsParseToObservations() {
        XCTAssertEqual(StoreDistribution.observation(for: .production), .production)
        XCTAssertEqual(StoreDistribution.observation(for: .sandbox), .sandbox)
        XCTAssertEqual(StoreDistribution.observation(for: .xcode), .xcode)
    }

    func testReceiptNamesParseToObservations() {
        XCTAssertEqual(StoreDistribution.observation(receiptLastPathComponent: "receipt"), .production)
        XCTAssertEqual(StoreDistribution.observation(receiptLastPathComponent: "sandboxReceipt"), .sandbox)
        XCTAssertNil(StoreDistribution.observation(receiptLastPathComponent: nil))
        XCTAssertNil(StoreDistribution.observation(receiptLastPathComponent: "missing"))
    }
}
