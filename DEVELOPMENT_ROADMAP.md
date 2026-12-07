# POCKET — Development Roadmap

> **Incremental Build Policy:** Pocket is built strictly one phase at a time. Each phase produces clean, testable, offline-first Swift code verified against `PRODUCT_REQUIREMENTS.md`, `DESIGN_SYSTEM.md`, and `APP_ARCHITECTURE.md` before moving on.

---

## Phase 0 — Planning, Architecture & Project Structure *(Completed)*
- Inspect workspace and establish modular Xcode/SwiftUI directory layout.
- Author and align `PRODUCT_REQUIREMENTS.md`, `DESIGN_SYSTEM.md`, `APP_ARCHITECTURE.md`, and `DEVELOPMENT_ROADMAP.md`.

---

## Phase 1: Design System
- **Scope:**
  - Implement `Pocket/DesignSystem/` color tokens (`#328C67`, `#263C32`, `#E8F2EC`, `#F8F9F7`, `#E5A85B`, `#D97757`, plus derived surface/text/border tokens).
  - Implement SF Pro typography modifiers (`.monospacedDigit()`, semantic type roles) and 4pt spacing/radius constants.
  - Build foundational UI primitives in `Pocket/Components/` (`PocketCard`, `StatusBadge`, `PocketEmptyStateView`).
- **Exit Criteria:** Design tokens and core styling primitives match `DESIGN_SYSTEM.md` with WCAG AA contrast and Dynamic Type support.

---

## Phase 2: Utilities and Data Models
- **Scope:**
  - Implement `Pocket/Utilities/`: `CurrencyFormatter` (`Int64` paise ↔ formatted `₹` string + VoiceOver readout) and `DatePeriodHelper` (day/week/month intervals).
  - Implement `Pocket/Models/`: SwiftData `@Model` entities (`Expense`, `ExpenseSplit`, `Friend`, `FriendGroup`, `Settlement`, `Budget`, `PaymentReminder`) and domain enums (`ExpenseCategory`, `PaymentMethod`, `SplitMode`, `BudgetPeriod`, `SettlementDirection`) with integer-paise (`Int64`) storage.
  - Implement `Pocket/Services/Persistence/`: `ModelContainer` configuration, value-snapshot mappers, and `LocalDemoDataSeeder` (distinguishing `isDemoProfile` / `isDemoRecord`).
- **Exit Criteria:** Zero floating-point money fields; SwiftData schema and local sample seeder compile cleanly.

---

## Phase 3: Financial Engine and Unit Tests
- **Scope:**
  - Implement pure Swift, UI-independent `Pocket/Services/FinancialEngine/` modules with explanatory financial comments:
    - `TrueSpendCalculator`
    - `SplitCalculator` (Equal split deterministic paise remainder distribution, Exact validation, Basis-point percentage split)
    - `BalanceEngine` (Per-friend and per-group pending/settled net balances)
    - `BudgetEvaluator`
    - `ReportAggregator`
    - `InsightGenerator`
  - Write unit tests in `PocketTests/` covering paise rounding edge cases, TrueSpend vs. Out-of-Pocket deltas, partial/full settlements, and budget thresholds.
- **Exit Criteria:** 100% of `FinancialEngine` and `CurrencyFormatter` invariants pass deterministic unit tests.

---

## Phase 4: Home Dashboard
- **Scope:**
  - Implement `Pocket/App/` (`PocketApp.swift`, `RootTabView`) with the 4-tab navigation shell (`Home`, `Activity`, `Groups`, `Budget`), plus Settings toolbar access.
  - Build reusable `MoneyText`, `TransactionRow`, and `InsightCalloutCard` components.
  - Implement `DashboardViewModel` and `DashboardView` (`Home` tab) featuring summary metrics, quick `+ Log` entry trigger, active budget preview, insights preview linking to Insights, and recent activity.
- **Exit Criteria:** App launches offline with zero sign-in, displays local/seeded data on `Home`, and navigates cleanly across the four tabs.

---

## Phase 5: Expense Tracking
- **Scope:**
  - Implement `AmountKeypadField` (integer-paise input with zero float drift).
  - Implement `ExpensesViewModel`, `ActivityHubView` (`Activity` tab — Ledger view with keyword search, category/date/type filters), and `AddEditExpenseView` (create, edit, and delete personal expenses).
- **Exit Criteria:** End-to-end offline personal expense creation, editing, deletion, search, and filtering persist reliably in SwiftData.

---

## Phase 6: Budget Planner
- **Scope:**
  - Build `BudgetProgressRow` with semantic `pocketGreen` / `pocketAmber` / `pocketCoral` thresholds and non-color SF Symbol status indicators.
  - Implement `BudgetsViewModel`, `BudgetsView` (`Budget` tab), and `BudgetEditorSheet` for overall weekly/monthly budgets and category-wise budgets with period pace indicators.
- **Exit Criteria:** Users can create, edit, and disable weekly/monthly and category budgets with accurate live utilization progress.

---

## Phase 7: TrueSpend
- **Scope:**
  - Build `TrueSpendBannerCard` and integrate **TrueSpend** vs. **Out-of-Pocket Cash Paid** breakdowns across `Home`, `Activity`, and `Budget` evaluation.
  - Add clear inline explanations showing fronted amounts recoverable from friends (`frontedForOthersPaise`) and verify settlements do not distort TrueSpend history.
- **Exit Criteria:** Shared bills paid by the user accurately isolate personal share into TrueSpend while protecting personal budgets from fronted friend shares.

---

## Phase 8: Groups and Bill Splitting
- **Scope:**
  - Build `FriendAvatarBadge` and implement `SplitViewModel` & `GroupsHubView` (`Groups` tab).
  - Implement local Friends (including local demo profiles) and Friend Groups (`GroupDetailView`).
  - Implement `SharedBillComposerView` supporting Equal, Exact, and Basis-Point Percentage splits with live remaining-paise validation.
  - Implement Pending vs. Settled balances view and `RecordSettlementSheet` for locally recorded shared expenses and repayments.
- **Exit Criteria:** Equal/custom splits preserve exact `sum(shares) == totalPaise`, and settlements accurately transition balances between Pending and Settled.

---

## Phase 9: Pocket Connect and Reminders
- **Scope:**
  - Implement `PocketConnectDemoService` and `PocketConnectView` as an **offline local demonstration** (no actual peer-to-peer networking or multi-device synchronization):
    - Local split summary card preview.
    - Simulated local roommate actions using local demo profiles and locally recorded shared expenses, clearly labeled **"Offline Local Demo"**.
  - Implement `NotificationScheduler` (`UserNotifications`) and `RemindersView` / `SettingsView`:
    - Local payment & weekly budget reminders with graceful permission handling.
    - Simulated payment notification trigger for local demo testing.
    - Local Sample Data loader and full local data reset.
- **Exit Criteria:** Pocket Connect demo, local reminders, and simulated payment notifications operate 100% offline with clear distinction from excluded multi-device sync.

---

## Phase 10: Insights
- **Scope:**
  - Implement `ReportsViewModel` and the `Insights` experience (`Activity → Insights` segment + drill-down from `Home`):
    - Daily, Weekly, and Monthly **Swift Charts** visualizations.
    - TrueSpend vs. Out-of-Pocket chart toggle.
    - Category distribution breakdown and ranked `InsightGenerator` callout feed.
- **Exit Criteria:** All charts and deterministic spending insights update live from integer-paise aggregates across all three time granularities.

---

## Phase 11: Final Testing and Accessibility
- **Scope:**
  - Full VoiceOver navigation and spoken-summary audit across all 4 tabs and sheets.
  - Dynamic Type verification up to `AX3` / `AX5` (`ViewThatFits` / adaptive vertical stacks) and `accessibilityReduceMotion` checks.
  - WCAG AA color contrast verification across all semantic states.
  - Author `PocketUITests/` covering core user journeys (expense logging, budgeting, TrueSpend, bill splitting, settlements, Pocket Connect local demo, and Insights).
  - Airplane Mode verification confirming zero network calls or external dependencies.
- **Exit Criteria:** Competition-ready native iOS app passing unit and UI tests with full offline autonomy and verified accessibility.
