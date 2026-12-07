import Foundation

/// Pure Swift spending report aggregator producing daily, weekly, monthly,
/// and category breakdowns while keeping personal consumption (`TrueSpend`)
/// separate from cash paid out of pocket (`cashPaidPaise`).
public enum ReportAggregator {

    private struct BucketAccumulator {
        var trueSpendPaise: Int64 = 0
        var cashPaidPaise: Int64 = 0
        var transactionCount: Int = 0
    }

    /// Generates a `SpendingReport` over `period` using `Int64` paise arithmetic.
    public static func generate(
        expenses: [ExpenseSnapshot],
        for period: DatePeriod,
        calendar: Calendar = .current
    ) throws -> SpendingReport {
        guard period.endDate > period.startDate else {
            throw FinancialEngineError.invalidDatePeriod
        }

        var seenExpenseIDs = Set<UUID>()
        var totalTrueSpendPaise: Int64 = 0
        var totalCashPaidPaise: Int64 = 0
        var frontedForOthersPaise: Int64 = 0
        var transactionCount = 0

        var dailyMap: [Date: BucketAccumulator] = [:]
        var weeklyMap: [Date: (period: DatePeriod, acc: BucketAccumulator)] = [:]
        var monthlyMap: [Date: (period: DatePeriod, acc: BucketAccumulator)] = [:]
        var categoryMap: [ExpenseCategory: BucketAccumulator] = [:]

        for expense in expenses {
            guard seenExpenseIDs.insert(expense.id).inserted else { continue }
            guard !expense.isExcludedFromSpending else { continue }
            guard period.contains(expense.date) else { continue }

            let expenseTrueSpend = try ExpenseValidator.validateActiveExpense(expense)
            if expense.expenseType == .shared && expense.paidByUser {
                let fronted = try CheckedPaiseMath.subtract(
                    expense.amountPaise,
                    expenseTrueSpend,
                    context: "report fronted cash"
                )
                frontedForOthersPaise = try CheckedPaiseMath.add(
                    frontedForOthersPaise,
                    fronted,
                    context: "report total fronted cash"
                )
            }

            let expenseCashPaid: Int64 = expense.paidByUser ? expense.amountPaise : 0

            totalTrueSpendPaise = try CheckedPaiseMath.add(
                totalTrueSpendPaise,
                expenseTrueSpend,
                context: "report total trueSpend"
            )
            totalCashPaidPaise = try CheckedPaiseMath.add(
                totalCashPaidPaise,
                expenseCashPaid,
                context: "report total cash paid"
            )
            transactionCount += 1

            // Daily bucket
            let dayStart = calendar.startOfDay(for: expense.date)
            var dayAcc = dailyMap[dayStart] ?? BucketAccumulator()
            dayAcc.trueSpendPaise = try CheckedPaiseMath.add(dayAcc.trueSpendPaise, expenseTrueSpend, context: "day trueSpend")
            dayAcc.cashPaidPaise = try CheckedPaiseMath.add(dayAcc.cashPaidPaise, expenseCashPaid, context: "day cashPaid")
            dayAcc.transactionCount += 1
            dailyMap[dayStart] = dayAcc

            // Weekly bucket
            let weekPeriod = DatePeriod.week(containing: expense.date, calendar: calendar)
            var weekEntry = weeklyMap[weekPeriod.startDate] ?? (weekPeriod, BucketAccumulator())
            weekEntry.acc.trueSpendPaise = try CheckedPaiseMath.add(weekEntry.acc.trueSpendPaise, expenseTrueSpend, context: "week trueSpend")
            weekEntry.acc.cashPaidPaise = try CheckedPaiseMath.add(weekEntry.acc.cashPaidPaise, expenseCashPaid, context: "week cashPaid")
            weekEntry.acc.transactionCount += 1
            weeklyMap[weekPeriod.startDate] = weekEntry

            // Monthly bucket
            let monthPeriod = DatePeriod.month(containing: expense.date, calendar: calendar)
            var monthEntry = monthlyMap[monthPeriod.startDate] ?? (monthPeriod, BucketAccumulator())
            monthEntry.acc.trueSpendPaise = try CheckedPaiseMath.add(monthEntry.acc.trueSpendPaise, expenseTrueSpend, context: "month trueSpend")
            monthEntry.acc.cashPaidPaise = try CheckedPaiseMath.add(monthEntry.acc.cashPaidPaise, expenseCashPaid, context: "month cashPaid")
            monthEntry.acc.transactionCount += 1
            monthlyMap[monthPeriod.startDate] = monthEntry

            // Category bucket
            var catAcc = categoryMap[expense.category] ?? BucketAccumulator()
            catAcc.trueSpendPaise = try CheckedPaiseMath.add(catAcc.trueSpendPaise, expenseTrueSpend, context: "category trueSpend")
            catAcc.cashPaidPaise = try CheckedPaiseMath.add(catAcc.cashPaidPaise, expenseCashPaid, context: "category cashPaid")
            catAcc.transactionCount += 1
            categoryMap[expense.category] = catAcc
        }

        // Build complete chronological daily buckets across the requested period.
        let dailyBuckets: [PeriodSpendingBucket] = period.days(calendar: calendar).map { dayStart in
            let dayPeriod = DatePeriod.day(containing: dayStart, calendar: calendar)
            let acc = dailyMap[dayStart] ?? BucketAccumulator()
            return PeriodSpendingBucket(
                period: dayPeriod,
                trueSpendPaise: acc.trueSpendPaise,
                cashPaidPaise: acc.cashPaidPaise,
                transactionCount: acc.transactionCount
            )
        }

        // Build complete weekly buckets intersecting the period.
        let weeklyBuckets = buildSpanningBuckets(
            for: period,
            granularity: .week,
            accumulated: weeklyMap,
            calendar: calendar
        )

        // Build complete monthly buckets intersecting the period.
        let monthlyBuckets = buildSpanningBuckets(
            for: period,
            granularity: .month,
            accumulated: monthlyMap,
            calendar: calendar
        )

        let totalDays = period.totalDays(calendar: calendar)
        let averageDailySpendingPaise = totalTrueSpendPaise / Int64(totalDays)

        // Only report a highest-spending day when at least one transaction contributed positive spend.
        let highestSpendingDay = dailyBuckets
            .filter { $0.transactionCount > 0 && $0.trueSpendPaise > 0 }
            .max { lhs, rhs in
                if lhs.trueSpendPaise != rhs.trueSpendPaise {
                    return lhs.trueSpendPaise < rhs.trueSpendPaise
                }
                return lhs.period.startDate > rhs.period.startDate
            }

        let categoryTotals: [CategorySpendingTotal] = try categoryMap
            .map { category, acc in
                let shareBasisPoints: Int64
                if totalTrueSpendPaise > 0 {
                    let scaled = try CheckedPaiseMath.multiply(
                        acc.trueSpendPaise,
                        10_000,
                        context: "category share scaling"
                    )
                    shareBasisPoints = scaled / totalTrueSpendPaise
                } else {
                    shareBasisPoints = 0
                }
                return CategorySpendingTotal(
                    category: category,
                    trueSpendPaise: acc.trueSpendPaise,
                    cashPaidPaise: acc.cashPaidPaise,
                    transactionCount: acc.transactionCount,
                    shareBasisPoints: shareBasisPoints
                )
            }
            .sorted { lhs, rhs in
                if lhs.trueSpendPaise != rhs.trueSpendPaise {
                    return lhs.trueSpendPaise > rhs.trueSpendPaise
                }
                return lhs.category.rawValue < rhs.category.rawValue
            }

        return SpendingReport(
            period: period,
            totalTrueSpendPaise: totalTrueSpendPaise,
            totalCashPaidPaise: totalCashPaidPaise,
            frontedForOthersPaise: frontedForOthersPaise,
            averageDailySpendingPaise: averageDailySpendingPaise,
            highestSpendingDay: highestSpendingDay,
            transactionCount: transactionCount,
            dailyBuckets: dailyBuckets,
            weeklyBuckets: weeklyBuckets,
            monthlyBuckets: monthlyBuckets,
            categoryTotals: categoryTotals
        )
    }

    private static func buildSpanningBuckets(
        for period: DatePeriod,
        granularity: DatePeriodKind,
        accumulated: [Date: (period: DatePeriod, acc: BucketAccumulator)],
        calendar: Calendar
    ) -> [PeriodSpendingBucket] {
        var buckets: [PeriodSpendingBucket] = []
        var cursor = DatePeriod.current(granularity, containing: period.startDate, calendar: calendar)

        while cursor.startDate < period.endDate {
            let acc = accumulated[cursor.startDate]?.acc ?? BucketAccumulator()
            buckets.append(
                PeriodSpendingBucket(
                    period: cursor,
                    trueSpendPaise: acc.trueSpendPaise,
                    cashPaidPaise: acc.cashPaidPaise,
                    transactionCount: acc.transactionCount
                )
            )
            let next = cursor.next(calendar: calendar)
            guard next.startDate > cursor.startDate else { break }
            cursor = next
        }

        return buckets
    }
}
