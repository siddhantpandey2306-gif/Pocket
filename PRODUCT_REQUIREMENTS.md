# POCKET — Product Requirements Document (PRD)

> **"Your money. Your people. Your control."**

---

## 1. Executive Summary & Product Vision

**Pocket** is a native iOS application combining **personal expense tracking**, **budget planning**, and **friend-to-friend bill splitting** in a single, offline-first experience.

Most students and young adults track their personal spending in one place and split bills with roommates or friends in another—creating a blind spot: when you pay ₹2,400 for a group dinner and friends owe you ₹1,800 back, a traditional expense tracker treats the entire ₹2,400 as your personal spend and blows up your food budget. Pocket solves this with **TrueSpend**, an integer-paise financial engine that separates *cash fronted for others* from *your true personal consumption*.

### Tagline
**"Your money. Your people. Your control."**

### Target Users
- **College Students:** Managing monthly allowances, hostel/mess bills, canteen splits, and shared study/trip expenses without complex banking setups.
- **Roommates:** Tracking shared rent, utilities, groceries, Wi-Fi, and household supplies alongside personal budgets.
- **Friend Groups:** Splitting dinners, outings, concerts, and weekend trips fairly with equal or custom splits and clear settlement tracking.
- **Young Professionals:** Monitoring weekly/monthly category budgets, understanding cashflow vs. net spending, and keeping peer IOUs organized offline.

---

## 2. Core Principles & Platform Constraints

1. **100% Native iOS:** Built strictly with Swift, SwiftUI, SwiftData, Swift Charts, SF Symbols, Apple SF Pro system typography, and `UserNotifications`. Zero HTML, CSS, JavaScript, React, Flutter, or web views.
2. **Offline-First & Zero Sign-In:** All core features work completely offline with zero account creation, no login gate, and no dependency on Firebase, Supabase, or remote servers.
3. **Integer Paise Precision:** Every monetary amount is stored and computed as `Int64` paise (`₹1.00 = 100 paise`). Floating-point types (`Double`, `Float`) are never used for money storage or arithmetic.
4. **Original Design Identity:** Pocket establishes its own calm, high-trust financial aesthetic—never copying Splitwise or Apple's built-in app layouts.
5. **Accessibility by Default:** VoiceOver semantic labels, Dynamic Type scaling across all layouts, sufficient color contrast, and non-color indicators for every state.
6. **Zero Third-Party Dependencies:** Built exclusively on Apple first-party frameworks so the app remains portable, lightweight, and competition-ready offline.

---

## 3. Functional Requirements

### FR-1: Personal Expense Tracking
- **FR-1.1:** Users can log a personal expense with:
  - Amount in INR (`₹`) converted at input into integer paise (`Int64`).
  - Title / merchant or short note.
  - Category (e.g., Food & Dining, Groceries, Rent & Utilities, Transport, Entertainment, Shopping, Health, Education, Subscriptions, Other).
  - Date and time (defaulting to current date/time, editable).
  - Payment method tag (e.g., UPI, Cash, Card, Bank Transfer — informational local metadata).
- **FR-1.2:** Users can edit or delete any personal expense, with immediate recalculation of budgets, reports, and TrueSpend metrics.
- **FR-1.3:** Users can search and filter expenses by keyword, category, date range, and type (Personal vs. Shared).

### FR-2: TrueSpend Financial Calculations
- **FR-2.1:** Pocket distinguishes between two primary personal metrics for any time window:
  - **Out-of-Pocket Cash Paid (`cashOutflowPaise`):** Total money the user actually paid out (`Personal Expenses + Full Amount Paid by User on Shared Bills`).
  - **TrueSpend (`trueSpendPaise`):** The user's actual personal consumption (`Personal Expenses + User's Own Assigned Share of All Shared Bills`).
- **FR-2.2:** Pocket also computes **Net Recoverable / Receivable (`pendingOwedToUserPaise`)** and **Net Payable (`pendingUserOwesPaise`)** across friends and groups so users immediately understand why their cash balance differs from their TrueSpend.
- **FR-2.3:** Budgets evaluate against **TrueSpend** by default (with an optional toggle/breakdown showing Out-of-Pocket Cash Paid), ensuring fronting a group bill does not falsely trigger a personal overspend alert.
- **FR-2.4:** All financial formulas reside in an isolated, UI-independent `FinancialEngine` module with explicit inline comments documenting rounding and settlement rules.

### FR-3: Weekly, Monthly & Category-Wise Budgets
- **FR-3.1:** Users can configure:
  - An overall **Weekly Budget** and/or **Monthly Budget** (stored in integer paise).
  - **Category-Wise Budgets** (e.g., Food & Dining: ₹4,000/month; Transport: ₹1,500/month).
- **FR-3.2:** Each budget displays:
  - Allocated limit, TrueSpend used, remaining amount (or over-budget amount), and percentage progress.
  - Visual status thresholds:
    - **Healthy (< 75%):** Pocket Green (`#328C67`)
    - **Approaching Limit (75% – 99%):** Amber (`#E5A85B`)
    - **Exceeded (≥ 100%):** Coral (`#D97757`)
- **FR-3.3:** Budget pace indicator compares % of budget spent vs. % of period elapsed (e.g., "Day 10 of 30 — on track" vs. "Spending faster than pace").

### FR-4: Daily, Weekly & Monthly Reports
- **FR-4.1:** Dedicated Reports experience powered by **Swift Charts** supporting three time granularities:
  - **Daily:** Hourly/itemized breakdown and 7-day rolling daily bar chart.
  - **Weekly:** Day-by-day bar comparison across the selected week + week-over-week delta.
  - **Monthly:** Daily spend trend / cumulative burn-down vs. monthly budget cap + category distribution chart.
- **FR-4.2:** Reports allow switching between **TrueSpend** view and **Out-of-Pocket** view so users can audit both real consumption and cashflow.
- **FR-4.3:** Category breakdown lists exact paise totals and percentage shares sorted descending.

### FR-5: Friend Groups & Contacts
- **FR-5.1:** Users can create local **Friends** (name, optional avatar symbol/initials color, optional local phone/UPI handle note for convenience — stored strictly locally in SwiftData, no Contacts permission forced).
- **FR-5.2:** Users can create **Friend Groups** (e.g., "Room 402", "Goa Trip", "Campus Squad") containing the current user ("You") plus two or more friends.
- **FR-5.3:** Each group displays total group spend, current user's net group balance, member list, shared bills, and recorded settlements.

### FR-6: Equal & Custom Bill Splitting
- **FR-6.1:** Users can log a **Shared Bill** inside a group or directly with selected friends, specifying:
  - Total bill amount in integer paise.
  - Description, category, and date.
  - Who paid (`Paid By`: "You" or a specific friend; single payer in v1, multi-payer extensible).
  - Participants included in the split.
- **FR-6.2:** **Equal Split Mode:**
  - Divides `totalPaise` across `N` participants using integer division: `baseShare = totalPaise / N` and `remainder = totalPaise % N`.
  - Distributes the `remainder` paise deterministically (1 paisa each to the first `remainder` participants in sorted/canonical order, or explicitly documented rule) so `sum(shares) == totalPaise` *always* holds with zero lost paise.
- **FR-6.3:** **Custom Split Mode:**
  - Supports **Exact Amounts** (user enters exact ₹/paise per participant) and **Percentages / Shares** (converted deterministically to integer paise with remainder adjustment).
  - Live validation prevents saving unless `sum(participantSharesPaise) == totalPaise`, clearly showing remaining/excess paise to allocate.

### FR-7: Pending & Settled Balances
- **FR-7.1:** Pocket calculates exact net balances:
  - Per friend across all groups and direct splits (`netBalancePaise`: positive = friend owes you; negative = you owe friend; zero = settled).
  - Per group (net balance with each member in that group).
- **FR-7.2:** Users can record a **Settlement** (partial or full payment) between "You" and a friend (either direction: "Friend paid you" or "You paid friend") optionally scoped to a group.
- **FR-7.3:** Settlements are persisted as immutable/editable records in SwiftData, updating **Pending** vs. **Settled** status cleanly without altering historical bill shares (preserving TrueSpend accuracy—receiving a friend's repayment reduces your pending receivable, not your own share of the meal).
- **FR-7.4:** Balances screen clearly separates **Pending Balances** ("Owed to you" / "You owe") from **Settled History**.

### FR-8: Pocket Connect (Offline Local Demonstration)
- **FR-8.1:** **Pocket Connect** is strictly an **offline local demonstration**—it does **not** perform actual peer-to-peer networking, Bluetooth/Multipeer discovery, or multi-device synchronization. It runs entirely on-device without internet, servers, or user accounts.
- **FR-8.2:** To prevent any ambiguity between local features and live networking, Pocket explicitly distinguishes four concepts in both UI and architecture:
  1. **Local Demo Profiles:** Pre-populated or user-added friend/roommate personas stored strictly on the local device in SwiftData.
  2. **Locally Recorded Shared Expenses:** Shared bills, equal/custom splits, and settlements entered and calculated inside the local device ledger.
  3. **Simulated Payment Notifications:** Local `UserNotifications` (or in-app demo preview alerts) that demonstrate payment reminders and simulated roommate activity locally without any remote push service.
  4. **Actual Multi-Device Synchronization (Excluded):** Real-time cross-device sync, cloud state sharing, and remote peer messaging are **not included** in the competition-critical offline version.
- **FR-8.3:** Inside Pocket Connect Local Demo Mode, users can:
  - Generate a local **Split Summary Card / Shareable Receipt Preview** for a friend or group.
  - Trigger a deterministic local simulation (e.g., simulating a demo roommate adding a bill or confirming a settlement using local demo profiles), immediately updating local SwiftData balances while displaying a prominent **"Offline Local Demo"** badge.
- **FR-8.4:** Users can load or reset the local demonstration dataset ("Campus & Flatmate Sample Data") from Settings/Onboarding without requiring any account.

### FR-9: Payment Reminders (`UserNotifications` — Local & Simulated)
- **FR-9.1:** Users can schedule local payment reminders using Apple's `UserNotifications` framework:
  - **Friend Balance Reminder:** Schedule a local notification reminding the user to follow up with a friend who owes them, or reminding the user to pay a friend they owe, on a chosen date/time (or quick presets: Tomorrow 10:00 AM, In 3 Days, Weekly).
  - **Recurring Budget Check-In Reminder:** Optional weekly summary or budget-check local notification.
  - **Simulated Demo Notification:** Within Pocket Connect Local Demo Mode, users can preview a simulated payment notification locally to demonstrate the reminder experience without remote push servers.
- **FR-9.2:** Requests notification authorization gracefully only when the user enables/schedules a reminder (never blocking app launch), and displays clear fallback UI if notification permissions are denied in iOS Settings.
- **FR-9.3:** Pending reminders can be viewed, rescheduled, or cancelled from within Pocket.

### FR-10: Spending Insights
- **FR-10.1:** Locally computed, deterministic spending insights generated from SwiftData records via `FinancialEngine`:
  - **Top Spending Category:** Identifies highest TrueSpend category in the active period and its share %.
  - **TrueSpend vs. Out-of-Pocket Gap:** Highlights how much cash was fronted for friends vs. actual personal spend (e.g., *"You paid ₹6,200 out of pocket, but your TrueSpend is ₹3,850—₹2,350 is recoverable from friends."*).
  - **Period-over-Period Trend:** Compares current week/month TrueSpend against the prior period (% increase/decrease).
  - **Budget Burn Warning:** Flags categories tracking ahead of period pace before they breach 100%.
  - **Pending Settlement Nudge:** Summarizes largest or oldest unsettled balance.
- **FR-10.2:** All insights include plain-language explanations and link directly to the relevant filtered view or action.

### FR-11: Local Demonstration Data & Zero-Friction First Run
- **FR-11.1:** On first launch, the user can immediately start with an empty ledger OR tap **"Load Sample Data"** (populated locally with realistic Indian student/roommate expenses, budgets, friend groups, shared bills, and pending/settled balances).
- **FR-11.2:** Settings provides **"Load Sample Data"** and **"Reset All Local Data"** controls with confirmation alerts.

---

## 4. Non-Functional Requirements

| Category | Requirement |
|---|---|
| **Platform** | iOS 17.0+ (Swift 5.9+ / SwiftData / Swift Charts / `@Observable`). |
| **Offline Capability** | 100% of core features operate in Airplane Mode with zero network calls. |
| **Data Integrity** | All monetary values stored as `Int64` paise; invariant checks ensure `sum(splitShares) == billTotal`. |
| **Performance** | Dashboard, Reports, and Balance calculations render within <100ms for 5,000+ local transactions. |
| **Accessibility** | Full VoiceOver labels/values/hints, Dynamic Type support up to Accessibility XXL (`AX5`), minimum 4.5:1 text contrast, and non-color-only state badges. |
| **Privacy** | Zero analytics SDKs, zero tracking, zero external transmission of financial records. |

---

## 5. Explicit Exclusions (Out of Scope)

- Online user registration, OAuth, phone OTP, or cloud databases (Firebase/Supabase).
- **Actual multi-device synchronization** (cloud sync, live peer-to-peer transport, MultipeerConnectivity/Bluetooth transfer, or remote push notifications) — excluded from the competition-critical offline version.
- Live bank account scraping, real UPI payment execution, or financial institution APIs.
- Cross-platform web/hybrid wrappers (React Native, Flutter, HTML/JS, `WKWebView` UI).
- Multi-currency FX conversion in v1 (primary currency is INR `₹` / paise; architecture keeps currency formatting abstracted for future extension).
- Visual cloning of Splitwise, Apple Wallet, or Apple Notes/Reminders layouts.
