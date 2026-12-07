# POCKET — Swift Student Challenge Readiness

> **"Your money. Your people. Your control."**  
> An offline-first native iOS personal finance, budgeting, and bill-splitting application built with Swift, SwiftUI, SwiftData, Swift Charts, and `UserNotifications`.

---

## 1. Pocket's Core Problem

Students, roommates, and friend groups routinely face a personal-finance distortion: when one person pays a ₹2,400 shared dinner or hostel grocery bill for three people and friends owe ₹1,600 back, conventional expense trackers record the full ₹2,400 as personal spending. That single fronted payment spikes weekly food budgets, skews spending trends, and forces users to maintain separate spreadsheets or bill-splitting apps to reconcile reality.

Pocket solves this inside one offline ledger so paying for friends never corrupts personal budget tracking.

---

## 2. Target Users

- **College Students:** Managing weekly or monthly allowances, mess/canteen splits, utilities, and group study or trip costs without linking bank accounts.
- **Roommates:** Tracking recurring rent, Wi-Fi, and shared household bills alongside personal spending limits.
- **Friend Groups:** Splitting outings, meals, and travel fairly using equal, exact-paise, or basis-point percentage allocations with clear pending vs. settled ledgers.
- **Young Professionals:** Monitoring budget pace, category allocation, recurring expenses, and TrueSpend vs. cash outflow entirely offline.

---

## 3. What Makes Pocket Different

1. **Unified Personal Ledger + Group Bill Splitting:** Personal expenses, shared bills, friend balances, budgets, and insights read from one deterministic `Int64`-paise SwiftData source of truth.
2. **Integer-Paise Accounting Everywhere:** Monetary amounts are stored and calculated strictly as `Int64` paise (`₹1.00 = 100 paise`, percentages as integer basis points `10_000 = 100.00%`) using `CheckedPaiseMath`—never `Double` or `Float` rounding.
3. **TrueSpend Isolation:** Shared bills separate the user's personal slice from cash fronted for friends.
4. **Settlement Separation:** Repayments live in the dedicated `Settlement` model and adjust friend receivables/payables (`Pending`, `Settled`, `Cancelled`) without fabricating phantom expenses or altering historical spending.
5. **100% Native & Offline-First:** Zero third-party SDKs, zero analytics trackers, zero login walls, and full control to export local CSV backups or erase all local records.

---

## 4. TrueSpend Explanation

For any time period, Pocket computes and explains two distinct personal figures side by side:

- **TrueSpend (`personalExpensePaise + sharedUserSharePaise`):** Your true personal consumption—100% of personal expenses plus only your assigned split share of shared bills (regardless of who paid at the counter). Budgets and spending insights evaluate against TrueSpend.
- **Out-of-Pocket Cash Paid (`cashPaidByUserPaise`):** Total cash actually paid by you (`Personal Expenses + Full Bill Amount on Shared Bills Where You Paid`).

When `cashPaidByUserPaise > trueSpendPaise`, Pocket surfaces the exact fronted difference recoverable from friends (`Receivable`) and keeps repayments (`Settlement`) out of personal spending totals.

---

## 5. Main Features (Implemented in Source)

- **3-Screen First-Launch Onboarding (`PocketOnboardingView`):** Concise native walkthrough introducing personal tracking, shared splits, and TrueSpend with Skip/Continue/Get Started controls, persisted completion state, and an explicit `"Replay Welcome Guide"` option in About Pocket.
- **Home Dashboard (`HomeView`):** Greeting header, quick Add Expense & Settings buttons, Weekly/Monthly switcher (respecting Monday/Sunday week start), TrueSpend hero overview, TrueSpend breakdown card, featured overall budget snapshot, friend balance summary, top deterministic insight, and recent activity rows.
- **Expenses & Expense Details (`ExpensesView`, `AddEditExpenseView`, `ExpenseDetailView`):** Filter by Week/Month/Custom range, category chips, keyword search, daily sections, decimal-paise keypad input, edit support, and safe **Archive vs. Delete** protection (expenses linked to shared splits or settlements archive cleanly to preserve balance history).
- **Groups, Friends & Bill Splitting (`GroupsView`, `FriendsView`, `AddSharedExpenseView`, `RecordSettlementSheet`):** Create local friends and groups, split bills equally (deterministic paise remainder distribution), by exact amounts, or by basis-point percentages, inspect simplified group debts, and record `Pending` or `Settled` repayments with confirmation protection before marking paid.
- **Budget Planner (`BudgetsView`, `AddEditBudgetView`, `BudgetDetailView`):** Weekly and monthly overall or category budgets evaluated against TrueSpend, semantic health thresholds (`On track < 75%`, `Approaching 75–99%`, `Over limit ≥ 100%`), elapsed-time pace markers, and optional threshold local alerts (`BudgetNotificationService`).
- **TrueSpend Breakdown (`TrueSpendView`):** Period-over-period comparisons, plain-language shared-bill cards, receivable/payable clarity, and full settlement audit history.
- **Insights & Charts (`InsightsView`, `SafeToSpendCard`):** Daily and aligned custom-period weekly Swift Charts trends (handling partial edge weeks and unavailable comparison days cleanly), Safe-to-Spend daily allowance strictly backed by an active overall budget, category concentration shares, and `RecurringExpenseDetector` patterns.
- **Local Payment Reminders (`RemindersView`, `AddEditReminderView`, `ReminderDetailView`):** Overdue, Due Today, Upcoming, Completed, and Cancelled reminders linked optionally to friends, groups, expenses, or settlements; automatic completion when obligations settle; and privacy-safe `UserNotifications` alerts.
- **Settings, Data Export & Reset (`SettingsView`, `AppearanceSettingsView`, `NotificationSettingsView`, `DataManagementView`, `AboutPocketView`):** System/Light/Dark mode selector, INR read-only currency clarity, Monday/Sunday week start, passive permission status + category toggles, RFC 4180 local CSV export (`.fileExporter` across 5 datasets preserving both full bills and TrueSpend shares), and 2-step atomic reset of all 7 SwiftData entities.

---

## 6. Technical Architecture

- **UI & Navigation:** SwiftUI (`@Observable`, Swift 5.9+, iOS 17+) with a fixed 4-tab `TabView` (`Home`, `Expenses`, `Groups`, `Budgets`), `NavigationStack` drill-downs (including `Settings`), and semantic sheets.
- **Persistence (`Pocket/Models/`, `Pocket/Services/Persistence/`):** Single production SwiftData `ModelContainer` storing 7 `@Model` classes: `Expense`, `ExpenseSplit`, `Friend`, `FriendGroup`, `Settlement`, `Budget`, and `PaymentReminder`.
- **Pure Financial Engine (`Pocket/Services/FinancialEngine/`):** Independent of SwiftUI and `ModelContext`, operating on immutable `Sendable` snapshots (`ExpenseSnapshot`, `ExpenseSplitSnapshot`, `SettlementSnapshot`, `BudgetSnapshot`):
  - `TrueSpendCalculator`
  - `SplitCalculator`
  - `BalanceEngine`
  - `BudgetEvaluator`
  - `ReportAggregator`
  - `InsightGenerator`
  - `RecurringExpenseDetector`
- **Services & ViewModels:** `BudgetNotificationService`, `PaymentReminderNotificationService`, `PocketPreferencesStore`, `PocketCSVExporter`, `PocketDataResetService`, and 8 `@Observable` screen/settings ViewModels.

---

## 7. Offline-First Approach

- Launches directly into the app (after 3-screen local onboarding on first run) with zero sign-in, phone number, email, or account gate.
- All queries, calculations, charts, budgets, reminders, and CSV exports run locally on-device without network access, remote APIs, or external Swift packages.
- Designed to operate 100% identically in Airplane Mode.

---

## 8. Accessibility Features

- **WCAG AA Semantic Palette (`PocketColors`):** Adaptive Light & Dark semantic ink tokens (`receivableText`, `warningText`, `dangerText`, `textPrimary`, `textSecondary`) paired with tinted badge fills rather than raw hex text on bright backgrounds.
- **Non-Color Status Meaning:** Every semantic state (budget health, trend direction, pending vs. settled status, due status) pairs color with explicit text labels and SF Symbols.
- **Dynamic Type (`AX1`–`AX5`) & Responsive Layouts:** Built on native SF Pro text roles (`PocketTypography`), monospaced digits (`.monospacedDigit()`), `ViewThatFits(in: .horizontal)` stack fallbacks, multi-line wrapping, and minimum `44pt` touch targets (`PocketSpacing.minTouchTarget`).
- **VoiceOver Support (`AccessibilityHelpers`):** Combined accessible elements (`pocketAccessibleElement`), semantic headings (`pocketAccessibilityHeading`), spoken currency phrases (`CurrencyFormatter.formatSpoken`), and Swift Charts audio/value summaries.
- **Interaction & Form Safety:** `.pocketDecimalKeyboardSupport()` Done toolbar, `.pocketUnsavedChangesProtection` across all 7 modal forms using `UIPresentationControllerDelegate` swipe-dismiss interception, and `@Environment(\.accessibilityReduceMotion)` animation fallbacks (`PocketTheme.standardAnimation`).

---

## 9. Privacy & Data Boundaries

- **On-Device Storage:** Financial records stay in the app's private SwiftData container under iOS Data Protection, and preferences live in local `UserDefaults`.
- **Notification Lock-Screen Privacy:** Scheduled local alerts display concise titles (`"Payment reminder"`) without leaking private notes, UPI handles, or sensitive account balances on the lock screen.
- **Local Export Trade-Off:** Exported `.csv` files are standard unencrypted UTF-8 documents; `DataManagementView` explicitly warns users to store and share exported backups carefully.
- **No Analytics / Tracking:** Zero crash-reporting SDKs, telemetry, advertising IDs, or remote data collection.

---

## 10. Features Requiring Future Backend Infrastructure

The following capabilities intentionally remain out of scope for the offline build and require server/cloud infrastructure:

- **Live Multi-Device Sync & Shared Group Rooms:** **Multi-device synchronization does NOT exist in this version.** Recording a shared expense or settlement updates only the current device's local ledger.
- **Push Notifications & Friend Requests:** Remote APNs alerts when a friend adds or settles an expense elsewhere require an authenticated backend service.
- **Live UPI Payment Execution & Bank Feeds:** Direct payment deep-linking callbacks or open-banking transaction imports require regulated payment/aggregator integrations.
- **Cloud Backup & Multi-Currency FX:** Encrypted cross-device backup or live exchange-rate feeds require cloud storage / verified rate APIs.

---

## 11. Known Limitations

1. **Not Yet Compiled or Runtime-Executed on macOS/Xcode:** All source files, Views, ViewModels, Services, and 16 `XCTest` files (`PocketTests/`) were authored and statically audited in a Windows workspace where `xcodebuild` / Swift compiler / iOS Simulator are unavailable. Compilation, Simulator UI interaction, VoiceOver rotor traversal, `.fileExporter` system sheet behavior, and `XCTest` execution have **not** been run yet.
2. **INR (`₹`) Single Currency:** Currency is intentionally locked read-only to INR (`Int64` paise) so historical ledger totals avoid floating-point or historical FX drift.
3. **Apple `UNUserNotificationCenter` Deletion Semantics:** `removePendingNotificationRequests` / `removeDeliveredNotifications` are void-returning and asynchronous inside iOS; `PocketDataResetService` verifies pending identifiers afterward via `pendingNotificationRequests()`, though immediate OS notification-daemon delays cannot raise synchronous Swift errors.
4. **SwiftUI Project Target Setup:** `PocketUITests/` automation scenarios are planned against `PocketAccessibilityID` constants, while unit tests currently reside under `PocketTests/`.

---

## 12. Final Validation Checklist

### Verified Statically (Completed)
- [x] Single `@main` entry point (`Pocket/App/PocketApp.swift`)
- [x] Single production SwiftData `ModelContainer` (`Pocket/Services/Persistence/PocketModelContainer.swift`)
- [x] Existing 4-tab root navigation preserved (`Home`, `Expenses`, `Groups`, `Budgets`) + Settings pushed from `Home` header
- [x] Zero force unwraps (`!`) and zero `try!` / `as!` casts in `Pocket/`
- [x] Zero `Double`/`Float` monetary storage or calculations in `Models/`, `FinancialEngine/`, `Settings/`, `CSVExport/`, or `DataManagement/`
- [x] Balanced Swift delimiters verified statically across Phase 11.3 / 11.4 modified and created files
- [x] Financial language verified across cards, explanations, settlement history, and archived expense banners

### Required on macOS / Xcode Before Submission (Not Yet Run)
- [ ] Add all files in `Pocket/`, `PocketTests/`, and `Info.plist` to the Xcode iOS 17+ target
- [ ] Run `xcodebuild build` / clean Product -> Build on iOS 17+ SDK (resolve any strict Swift 6 / Sendable concurrency diagnostics if enabled)
- [ ] Run full `PocketTests` suite (`16` test files via Cmd+U / `xcodebuild test`) and verify 100% pass rate
- [ ] Walk all 13 user journeys in iOS Simulator + Airplane Mode (including Onboarding Skip/Continue/Replay, CSV `.fileExporter` save/cancel, 2-step Data Reset, Week Start toggle, and Dark/Light switching)
- [ ] Inspect Light/Dark screenshots and test VoiceOver + Accessibility XXL (`AX5`) Dynamic Type scaling on physical iPhone or Simulator
