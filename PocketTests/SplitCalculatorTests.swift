import XCTest
@testable import Pocket

final class SplitCalculatorTests: XCTestCase {

    private let user = LedgerParticipant.currentUser
    private let friendA = LedgerParticipant.friend(UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
    private let friendB = LedgerParticipant.friend(UUID(uuidString: "00000000-0000-0000-0000-000000000002")!)

    func testEqualDivisionExact() throws {
        let splits = try SplitCalculator.splitEqually(
            totalPaise: 90_000,
            participants: [user, friendA, friendB]
        )

        XCTAssertEqual(splits.map(\.sharePaise), [30_000, 30_000, 30_000])
        XCTAssertEqual(splits.reduce(0) { $0 + $1.sharePaise }, 90_000)
    }

    func testSingleParticipantSplit() throws {
        let splits = try SplitCalculator.splitEqually(totalPaise: 42_500, participants: [user])
        XCTAssertEqual(splits.count, 1)
        XCTAssertEqual(splits[0].participant, user)
        XCTAssertEqual(splits[0].sharePaise, 42_500)
    }

    func testRemainderDistributionDeterministic() throws {
        let splits = try SplitCalculator.splitEqually(
            totalPaise: 10_000,
            participants: [user, friendA, friendB]
        )

        XCTAssertEqual(splits.map(\.sharePaise), [3_334, 3_333, 3_333])
        XCTAssertEqual(splits.reduce(0) { $0 + $1.sharePaise }, 10_000)
    }

    func testCustomAmountSplit() throws {
        let splits = try SplitCalculator.splitCustomAmounts(
            totalPaise: 50_000,
            allocations: [
                (user, 20_000),
                (friendA, 18_500),
                (friendB, 11_500)
            ]
        )

        XCTAssertEqual(splits.map(\.sharePaise), [20_000, 18_500, 11_500])
        XCTAssertEqual(splits.reduce(0) { $0 + $1.sharePaise }, 50_000)
    }

    func testPercentageSplitWithBasisPointsAndRemainder() throws {
        let splits = try SplitCalculator.splitByPercentageBasisPoints(
            totalPaise: 10_001,
            allocations: [
                (user, 5_000),
                (friendA, 3_000),
                (friendB, 2_000)
            ]
        )

        XCTAssertEqual(splits.reduce(0) { $0 + $1.sharePaise }, 10_001)
        XCTAssertEqual(splits[0].sharePaise, 5_001)
        XCTAssertEqual(splits[1].sharePaise, 3_000)
        XCTAssertEqual(splits[2].sharePaise, 2_000)
    }

    func testExactShareWeightsSplit() throws {
        let splits = try SplitCalculator.splitByExactShares(
            totalPaise: 10_000,
            shares: [
                (user, 2),
                (friendA, 1),
                (friendB, 1)
            ]
        )

        XCTAssertEqual(splits.map(\.sharePaise), [5_000, 2_500, 2_500])
        XCTAssertEqual(splits.reduce(0) { $0 + $1.sharePaise }, 10_000)
    }

    func testEmptyParticipantsRejected() {
        XCTAssertThrowsError(try SplitCalculator.splitEqually(totalPaise: 10_000, participants: [])) { error in
            XCTAssertEqual(error as? FinancialEngineError, .emptyParticipants)
        }
        XCTAssertThrowsError(try SplitCalculator.splitCustomAmounts(totalPaise: 0, allocations: [])) { error in
            XCTAssertEqual(error as? FinancialEngineError, .emptyParticipants)
        }
        XCTAssertThrowsError(try SplitCalculator.splitByPercentageBasisPoints(totalPaise: 10_000, allocations: [])) { error in
            XCTAssertEqual(error as? FinancialEngineError, .emptyParticipants)
        }
        XCTAssertThrowsError(try SplitCalculator.splitByExactShares(totalPaise: 10_000, shares: [])) { error in
            XCTAssertEqual(error as? FinancialEngineError, .emptyParticipants)
        }
    }

    func testDuplicateParticipantsRejectedAcrossAllModes() {
        XCTAssertThrowsError(try SplitCalculator.splitEqually(totalPaise: 10_000, participants: [user, user])) { error in
            XCTAssertEqual(error as? FinancialEngineError, .duplicateParticipant(user))
        }
        XCTAssertThrowsError(
            try SplitCalculator.splitCustomAmounts(totalPaise: 10_000, allocations: [(friendA, 5_000), (friendA, 5_000)])
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .duplicateParticipant(friendA))
        }
        XCTAssertThrowsError(
            try SplitCalculator.splitByPercentageBasisPoints(totalPaise: 10_000, allocations: [(user, 5_000), (user, 5_000)])
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .duplicateParticipant(user))
        }
        XCTAssertThrowsError(
            try SplitCalculator.splitByExactShares(totalPaise: 10_000, shares: [(friendB, 1), (friendB, 1)])
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .duplicateParticipant(friendB))
        }
    }

    func testNegativeBasisPointsAndInvalidWeightsRejected() {
        XCTAssertThrowsError(
            try SplitCalculator.splitByPercentageBasisPoints(
                totalPaise: 10_000,
                allocations: [(user, 10_500), (friendA, -500)]
            )
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .negativeBasisPoints(-500))
        }

        XCTAssertThrowsError(
            try SplitCalculator.splitByExactShares(
                totalPaise: 10_000,
                shares: [(user, 0), (friendA, 0)]
            )
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .zeroTotalShareWeight)
        }

        XCTAssertThrowsError(
            try SplitCalculator.splitByExactShares(
                totalPaise: 10_000,
                shares: [(user, 2), (friendA, -1)]
            )
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .invalidShareWeight(-1))
        }
    }

    func testInvalidPercentagesRejected() {
        XCTAssertThrowsError(
            try SplitCalculator.splitByPercentageBasisPoints(
                totalPaise: 10_000,
                allocations: [(user, 5_000), (friendA, 4_000)]
            )
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .invalidBasisPointsTotal(actualBasisPoints: 9_000))
        }
    }

    func testInvalidCustomTotalsRejected() {
        XCTAssertThrowsError(
            try SplitCalculator.splitCustomAmounts(
                totalPaise: 10_000,
                allocations: [(user, 5_000), (friendA, 4_000)]
            )
        ) { error in
            XCTAssertEqual(
                error as? FinancialEngineError,
                .splitTotalMismatch(expectedPaise: 10_000, actualPaise: 9_000)
            )
        }
    }

    func testZeroAmountSplit() throws {
        let splits = try SplitCalculator.splitEqually(totalPaise: 0, participants: [user, friendA])
        XCTAssertEqual(splits.map(\.sharePaise), [0, 0])
    }

    func testNegativeAmountRejected() {
        XCTAssertThrowsError(
            try SplitCalculator.splitEqually(totalPaise: -100, participants: [user, friendA])
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .invalidTotalAmount(-100))
        }

        XCTAssertThrowsError(
            try SplitCalculator.splitCustomAmounts(
                totalPaise: 10_000,
                allocations: [(user, 11_000), (friendA, -1_000)]
            )
        ) { error in
            XCTAssertEqual(error as? FinancialEngineError, .negativeShareAmount(-1_000))
        }
    }

    func testIntegerOverflowRejected() {
        XCTAssertThrowsError(
            try SplitCalculator.splitByPercentageBasisPoints(
                totalPaise: Int64.max,
                allocations: [(user, 5_000), (friendA, 5_000)]
            )
        ) { error in
            XCTAssertEqual(
                error as? FinancialEngineError,
                .integerOverflow(operation: "percentage split numerator")
            )
        }

        XCTAssertThrowsError(
            try SplitCalculator.splitCustomAmounts(
                totalPaise: Int64.max,
                allocations: [(user, Int64.max), (friendA, 1)]
            )
        ) { error in
            XCTAssertEqual(
                error as? FinancialEngineError,
                .integerOverflow(operation: "custom split sum")
            )
        }
    }
}
