# POCKET — Application Architecture

> **Core Architectural Rule:** Financial logic is 100% decoupled from SwiftUI views. All money is represented as `Int64` paise (`1 INR = 100 paise`). Zero network dependencies, zero third-party SDKs, and full offline-first SwiftData persistence.

---

## 1. Architectural Pattern

Pocket uses a **Clean Modular MVVM + Pure Domain Engine** architecture tailored for SwiftUI + SwiftData on iOS 17+:

```
┌───────────────────────────────────────────────────────────┐
│                 SwiftUI Views & Components                │
│     (Dashboard, Expenses, Budgets, Reports, Split,        │
│      Pocket Connect Demo, Settings)                       │
└───────────────────────────┬───────────────────────────────┘
                            │ @Observable State & Actions
┌───────────────────────────▼───────────────────────────────┐
│                     ViewModels Layer                      │
│   (DashboardViewModel, SplitViewModel, BudgetViewModel,   │
│    ReportsViewModel, RemindersViewModel)                  │
└───────────┬───────────────────────────────┬───────────────┘
            │ Value Snapshots               │ Persistence / OS
┌───────────▼───────────────┐ ┌─────────────▼───────────────┐
│   Pure FinancialEngine    │ │    Platform Services        │
│  (Zero SwiftUI imports)   │ │  • SwiftDataStore & Seeder  │
│  • TrueSpendCalculator    │ │  • NotificationScheduler    │
│  • SplitCalculator        │ │  • PocketConnectDemoService │
│  • BalanceEngine          │ └─────────────────────────────┘
│  • BudgetEvaluator        │
│  • ReportAggregator       │
│  • InsightGenerator       │
└───────────────────────────┘
```

### Why Value Snapshots for `FinancialEngine`?
- SwiftData `@Model` objects are bound to a `ModelContext`. Passing lightweight `Sendable` value structs (`ExpenseSnapshot`, `SplitSnapshot`, `SettlementSnapshot`, `BudgetSnapshot`) into `FinancialEngine` ensures:
  1. **Strict separation** between financial math and UI/persistence state.
  2. **Deterministic, fast unit tests** in `PocketTests` without needing an in-memory `ModelContainer` for every math assertion.
  3. **Zero accidental floating-point leakage** (`Int64` paise only).

---

## 2. Folder Structure Mapping

```text
Pocket/
├── App/                        # PocketApp.swift, RootTabView, ModelContainer bootstrap
├── DesignSystem/               # Color tokens, Typography helpers, Spacing, Theme
├── Models/                     # SwiftData @Model schemas & domain enums (Category, SplitMode)
├── Services/
│   ├── FinancialEngine/        # Pure Swift integer-paise calculators & evaluators
│   ├── Persistence/            # ModelContainer config, LocalDemoDataSeeder, Snapshot mappers
│   ├── Notifications/          # UNUserNotificationCenter wrapper for payment/budget reminders
│   └── PocketConnect/          # Offline local demonstration service (no P2P/network sync)
├── ViewModels/                 # @Observable screen state coordinators
├── Views/
│   ├── Dashboard/              # Home overview, TrueSpend banner, recent activity, quick insights
│   ├── Expenses/               # Add/Edit personal or shared expense, filterable ledger
│   ├── Budgets/                # Weekly/Monthly caps, category budgets, pace indicators
│   ├── Reports/                # Daily/Weekly/Monthly Swift Charts & TrueSpend vs Outflow toggle
│   ├── Split/                  # Friends, Groups, Split composer, Balances, Pocket Connect Demo
│   └── Settings/               # Reminders management, Sample Data toggle, Local Reset
├── Components/                 # Reusable SwiftUI primitives (PocketCard, MoneyText, etc.)
├── Utilities/                  # CurrencyFormatter (Int64 -> ₹), DatePeriodHelper, A11y helpers
└── Resources/                  # Assets.xcassets (AppIcon, color sets if needed), Info.plist
PocketTests/                    # Unit tests for FinancialEngine & CurrencyFormatter
PocketUITests/                  # Core flows, VoiceOver, and Dynamic Type verification
```

---

## 3. SwiftData Schema (`Pocket/Models/`)

All monetary attributes use the suffix `Paise` and type `Int64`.

### 3.1 `Expense` (`@Model`)
- `id: UUID`
- `title: String`
- `amountPaise: Int64` — Total bill or personal expense amount in paise (`> 0`).
- `categoryRaw: String` — Maps to `ExpenseCategory` enum.
- `date: Date`
- `paymentMethodRaw: String` — Maps to `PaymentMethod` enum (`upi`, `cash`, `card`, `bankTransfer`).
- `notes: String`
- `isShared: Bool` — `false` for personal expense, `true` for shared bill.
- `paidByUser: Bool` — `true` if "You" paid the bill; `false` if a friend paid.
- `paidByFriend: Friend?` — Non-nil when `paidByUser == false`.
- `group: FriendGroup?` — Optional association to a group (`nil` for direct 1-to-1 or personal expenses).
- `splits: [ExpenseSplit]` (`@Relationship(deleteRule: .cascade)`) — Empty for personal expenses; populated for shared bills so `sum(splits.sharePaise) == amountPaise`.
- `isDemoRecord: Bool` — Marks seeded demo entries for clean local demo management.

### 3.2 `ExpenseSplit` (`@Model`)
- `id: UUID`
- `expense: Expense?`
- `participantIsUser: Bool` — `true` if this slice belongs to "You".
- `friend: Friend?` — Non-nil when `participantIsUser == false`.
- `sharePaise: Int64` — Exact integer paise assigned to this participant.
- `splitModeRaw: String` — `equal`, `exact`, or `percentage`.
- `basisPoints: Int?` — Optional percentage stored as integer basis points (`10000 = 100.00%`, `2550 = 25.50%`) to avoid `Double`.

### 3.3 `Friend` (`@Model`)
- `id: UUID`
- `name: String`
- `handleNote: String` — Optional local UPI/phone note (never synced externally).
- `avatarTintRaw: String`
- `isDemoProfile: Bool` — Distinguishes seeded local demo profiles from user-created local contacts.
- `createdAt: Date`
- `groups: [FriendGroup]` (inverse relationship)

### 3.4 `FriendGroup` (`@Model`)
- `id: UUID`
- `name: String`
- `symbolName: String` — SF Symbol name (e.g., `house.fill`, `airplane`, `fork.knife`).
- `createdAt: Date`
- `members: [Friend]`
- `expenses: [Expense]` (`@Relationship(deleteRule: .nullify)`)
- `settlements: [Settlement]` (`@Relationship(deleteRule: .nullify)`)

### 3.5 `Settlement` (`@Model`)
- `id: UUID`
- `amountPaise: Int64` — Always positive (`> 0`).
- `directionRaw: String` — `friendPaidUser` or `userPaidFriend`.
- `date: Date`
- `note: String`
- `friend: Friend?`
- `group: FriendGroup?`

### 3.6 `Budget` (`@Model`)
- `id: UUID`
- `periodRaw: String` — `weekly` or `monthly`.
- `categoryRaw: String?` — `nil` represents the overall period budget; non-nil targets a specific `ExpenseCategory`.
- `limitPaise: Int64`
- `isActive: Bool`
- `createdAt: Date`

### 3.7 `PaymentReminder` (`@Model`)
- `id: UUID`
- `title: String`
- `amountPaise: Int64`
- `scheduledDate: Date`
- `repeatRuleRaw: String` — `none`, `daily`, `weekly`.
- `notificationIdentifier: String` — Matches `UNNotificationRequest.identifier`.
- `isActive: Bool`
- `friend: Friend?`

---

## 4. Pure Financial Engine Specifications (`Pocket/Services/FinancialEngine/`)

### 4.1 `TrueSpendCalculator`
For any date interval `[start, end)`:
- **Personal Expenses:** Sum of `amountPaise` where `isShared == false`.
- **Shared Bill User Share:** For each `isShared == true` expense in the interval, sum `split.sharePaise` where `split.participantIsUser == true`.
- **TrueSpend (`trueSpendPaise`):**
  ```
  trueSpendPaise = personalExpensesPaise + userSharedBillSharesPaise
  ```
- **Cash Outflow (`cashOutflowPaise`):**
  ```
  cashOutflowPaise = personalExpensesPaise + sum(sharedExpense.amountPaise where paidByUser == true)
  ```
- **Fronted for Friends (`frontedForOthersPaise`):**
  ```
  frontedForOthersPaise = sum(sharedExpense.amountPaise - userSharePaise where paidByUser == true)
  ```
  *(Note: Settlements do **not** inflate or deflate `trueSpendPaise` because settlements merely settle debt for shares already accounted for in `TrueSpend` at the time the expense occurred.)*

### 4.2 `SplitCalculator`
- **Equal Split (`splitEqually(totalPaise:participantIds:)`):**
  - `base = totalPaise / count`
  - `remainder = totalPaise % count`
  - First `remainder` participants (in deterministic canonical order, with "You" or sorted IDs clearly documented in comments) receive `base + 1`; remaining participants receive `base`.
  - Invariant assertion: `shares.reduce(0, +) == totalPaise`.
- **Percentage Split (`splitByBasisPoints(totalPaise:basisPointsByParticipant:)`):**
  - Requires `sum(basisPoints) == 10_000` (100.00%).
  - Computes integer floor `(totalPaise * bps) / 10_000` and distributes leftover remainder paise using largest-remainder method (purely integer remainders `(totalPaise * bps) % 10_000`, zero floats!).
- **Exact Split Validation:**
  - Verifies each share `>= 0` and `sum(shares) == totalPaise`.

### 4.3 `BalanceEngine`
For each `Friend` (optionally filtered by `FriendGroup`):
- When `User` paid a shared expense: `friendBalance += friendSplit.sharePaise` (friend owes user).
- When `Friend` paid a shared expense: `friendBalance -= userSplit.sharePaise` (user owes friend).
- When `Settlement` occurs:
  - `friendPaidUser`: `friendBalance -= settlement.amountPaise`
  - `userPaidFriend`: `friendBalance += settlement.amountPaise`
- **Status Classification:**
  - `friendBalance > 0` → Pending Receivable (`Owed to you`)
  - `friendBalance < 0` → Pending Payable (`You owe`)
  - `friendBalance == 0` → `Settled`

### 4.4 `BudgetEvaluator` & `ReportAggregator` & `InsightGenerator`
- **`BudgetEvaluator`:** Compares `TrueSpend` within the active calendar week/month (and optional category) against `limitPaise`, returning `usedPaise`, `remainingPaise`, `utilizationBasisPoints` (`0...10000+`), `periodElapsedBasisPoints`, and `BudgetStatus` (`.healthy`, `.approaching`, `.exceeded`).
- **`ReportAggregator`:** Groups transactions into `Daily` (hourly/itemized + 7-day bars), `Weekly` (7 day buckets + prior week comparison), and `Monthly` (daily trend + cumulative spend + category breakdown) structs for **Swift Charts**.
- **`InsightGenerator`:** Produces prioritized, deterministic `SpendingInsight` items (TrueSpend vs. Cash Outflow delta, top category, pace warning, period delta, oldest/largest pending balance).

---

## 5. Navigation & Screen Flow

Pocket uses a clean **4-Tab Root Navigation** paired with focused modal sheets for quick entry, ensuring **Home**, **Activity**, **Groups**, **Budget**, and **Insights** are all accessible within one tap:

1. **Home (`DashboardView`)** — TrueSpend vs. Out-of-Pocket banner, quick `+ Log Expense / Split` action, active budget snapshot, **Insights** summary cards (with direct drill-down to full Insights), and recent **Activity**.
2. **Activity (`ActivityHubView` — Ledger & Insights)** — Contains a top segmented switcher (`Ledger` | `Insights`):
   - **Ledger:** Full searchable/filterable list of personal expenses, locally recorded shared expenses, and settlements.
   - **Insights:** Daily / Weekly / Monthly Swift Charts reports, TrueSpend vs. Out-of-Pocket toggle, category distribution, and ranked `InsightGenerator` takeaways.
3. **Groups (`GroupsHubView`)** — Friend Groups, local friend/demo profiles, Equal & Custom bill splitting, Pending vs. Settled balances, Settlement recording, and **Pocket Connect (Offline Local Demo)** entry point.
4. **Budget (`BudgetView`)** — Weekly & Monthly overall budgets, Category-wise budgets, TrueSpend pace indicators, budget burn insights, and budget editor sheet.
- **Settings (`SettingsView`)** — Accessible via top-right toolbar slider icon from Home/Groups: Payment Reminders manager, Local Demo Data loader/reset, and offline architecture summary.

*(Note: `Insights` is reachable both from **Home** summary cards and directly via the **Activity → Insights** segment, keeping the tab bar clean at four tabs without hiding analytics.)*

---

## 6. Offline-First Services & Local vs. Sync Boundaries

### 6.1 Explicit Offline Boundaries
To maintain complete clarity for users and competition judges:
- **Local Demo Profiles:** Stored strictly in on-device SwiftData (`Friend.isDemoProfile == true`) to showcase group and roommate flows immediately offline.
- **Locally Recorded Shared Expenses:** All shared bills, `ExpenseSplit` shares, and `Settlement` records are entered and calculated purely on-device.
- **Simulated Payment Notifications:** `NotificationScheduler` schedules local `UserNotifications` (`UNCalendarNotificationTrigger`) and supports triggering immediate/preview demo notifications locally—zero APNs or external push servers are used.
- **Actual Multi-Device Synchronization:** **Not included** in the competition-critical offline version. Pocket performs zero network, Bluetooth, MultipeerConnectivity, or cloud transport.

### 6.2 `NotificationScheduler` (`Pocket/Services/Notifications/`)
- Uses `UNUserNotificationCenter.current()` strictly locally (`UNCalendarNotificationTrigger`).
- Handles `.notDetermined`, `.denied`, and `.authorized` gracefully without crashing or blocking UX.

### 6.3 `PocketConnectDemoService` (`Pocket/Services/PocketConnect/`)
- **Strictly an offline local demonstration**—not actual peer-to-peer synchronization.
- Generates local split summary cards and simulates deterministic in-app roommate actions (using local demo profiles and local SwiftData records) paired with simulated payment notifications and a prominent **"Offline Local Demo"** badge.
