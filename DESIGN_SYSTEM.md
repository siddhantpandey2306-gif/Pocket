# POCKET — Design System Specification

> **Design Philosophy:** Calm, grounded, high-clarity financial craft. Pocket uses an organic botanical-ledger palette—deep Forest ink, warm stone-tinted canvas (`#F8F9F7`), and confident Pocket Green (`#328C67`)—paired with native Apple SF Pro typography and SF Symbols. Pocket is **original by design**: it avoids Splitwise's dense spreadsheet rows and avoids copying Apple Wallet or Apple Cash's dark card stacks.

---

## 1. Color System

### 1.1 Brand & Semantic Palette

| Token Name | Hex | Role & Usage |
|---|---|---|
| `pocketGreen` | `#328C67` | Primary brand accent, primary CTAs, active tab tint, healthy budget fill, settled/positive status accent. |
| `pocketForest` | `#263C32` | Primary high-emphasis ink (headings, hero currency figures, primary text on light surfaces), deep accent headers. |
| `pocketSoftMint` | `#E8F2EC` | Tinted surface for TrueSpend summary callouts, active filter chips, positive badge backgrounds, selected states. |
| `pocketBackground` | `#F8F9F7` | Primary app canvas background (warm off-white stone) replacing harsh `#FFFFFF` glare. |
| `pocketAmber` | `#E5A85B` | Caution / approaching budget limit (75%–99%), pending reminder indicator, "You owe" neutral-warm highlight. |
| `pocketCoral` | `#D97757` | Over-budget alert (≥ 100%), destructive confirmation accent, overdue balance attention highlight. |

### 1.2 Derived Neutral & Surface Tokens

| Token Name | Light Mode Value | Usage |
|---|---|---|
| `pocketSurface` | `#FFFFFF` | Elevated cards, sheets, input containers over `pocketBackground`. |
| `pocketSurfaceSecondary` | `#F0F3F0` | Subtle nested wells, segmented bar tracks, disabled/inactive track fills. |
| `pocketTextSecondary` | `#53655C` | Subtitles, timestamps, category labels, metadata captions (derived Forest muted tint). |
| `pocketBorder` | `#DCE3DE` | Hairline 1pt card borders and subtle row dividers (maintains separation without heavy shadows). |

### 1.3 Accessibility Contrast Rules (WCAG AA ≥ 4.5:1)
- **Hero & Body Text:** Always render primary text in `pocketForest` (`#263C32`) on `pocketBackground` (`#F8F9F7`), `pocketSurface` (`#FFFFFF`), or `pocketSoftMint` (`#E8F2EC`). Contrast ratio exceeds 10:1.
- **Buttons on `pocketGreen` (`#328C67`):** Use white (`#FFFFFF`) only for bold `17pt+` labels or large icons; for smaller text or badges, pair `pocketSoftMint` background with `pocketForest` text and a `pocketGreen` indicator dot/icon.
- **Amber (`#E5A85B`) & Coral (`#D97757`) Usage:** Never place small white text directly on `#E5A85B` or `#D97757`. Use tinted badge backgrounds (15% opacity Amber/Coral over `#FFFFFF`) with `pocketForest` (`#263C32`) text and full-saturation Amber/Coral icons or progress bars.
- **Never Rely on Color Alone:** Every status state (Healthy / Approaching / Over Budget; Owed to You / You Owe / Settled) includes an explicit SF Symbol and text label alongside color.

---

## 2. Typography (Apple SF Pro System Font)

Pocket uses **Apple's SF Pro** via SwiftUI's native semantic `.font(...)` styles so **Dynamic Type** scales seamlessly from `xSmall` to `AX5`.

### 2.1 Type Scale & Numeric Treatment

| Role | SwiftUI Font Style | Weight & Design | Usage |
|---|---|---|---|
| **Hero Balance / TrueSpend** | `.largeTitle` | `.bold`, `.rounded` or `.default` + `.monospacedDigit()` | Main Dashboard TrueSpend figure, Pocket Connect receipt total. |
| **Screen Title** | `.title2` | `.bold` | Navigation headers, sheet titles. |
| **Section Header** | `.headline` | `.semibold` | Card headers ("Category Budgets", "Pending Balances"). |
| **Card Metric / Row Amount** | `.body` / `.title3` | `.semibold` + `.monospacedDigit()` | Transaction amounts, budget remaining, friend net balance. |
| **Body / List Item** | `.body` | `.regular` | Expense titles, insight descriptions, friend names. |
| **Secondary Metadata** | `.subheadline` | `.regular` | Category name, date/time, split breakdown subtitle. |
| **Micro Label / Pill** | `.caption` / `.caption2` | `.medium` | Status pills ("Settled", "Local Demo", "78% used"). |

### 2.2 Numeric & Currency Rules
- **Tabular Figures:** Apply `.monospacedDigit()` to **all** currency amounts, percentages, and budget counters so columns align cleanly and numbers do not jitter during animations or keypad entry.
- **Indian Numbering Format:** Format paise (`Int64`) cleanly using `en_IN` locale grouping (e.g., `₹1,24,500` or `₹450.50`, omitting `.00` only when appropriate or consistently showing exact paise when non-zero—documented in `CurrencyFormatter`).
- **Multi-Line Dynamic Type:** At accessibility text sizes (`sizeCategory.isAccessibilityCategory`), horizontal label + amount rows automatically stack vertically (`ViewThatFits` or `DynamicTypeSize` adaptive layout) so amounts are never truncated (`...`).

---

## 3. Iconography (SF Symbols)

Pocket exclusively uses **SF Symbols** (`Image(systemName:)`) with consistent rendering modes (`.hierarchical` or `.monochrome` tinted to semantic tokens).

### 3.1 Navigation & Feature Symbols
| Feature / Concept | SF Symbol |
|---|---|
| Home (Tab 1) | `wallet.bifold.fill` / `rectangle.grid.2x2.fill` |
| Activity — Ledger & Insights (Tab 2) | `list.bullet.rectangle.portrait.fill` |
| Groups & Bill Splitting (Tab 3) | `person.2.fill` / `person.3.fill` |
| Budget Planner (Tab 4) | `target` or `gauge.with.dots.needle.33percent` |
| Insights & Reports | `chart.bar.xaxis` / `lightbulb.fill` |
| Add Expense / Quick Log | `plus.circle.fill` |
| Pocket Connect (Offline Local Demo) | `wave.3.right.circle.fill` |
| TrueSpend Indicator | `sparkles` or `checkmark.shield.fill` |
| Payment Reminder (Local / Simulated) | `bell.badge.fill` |
| Settled | `checkmark.circle.fill` |
| Pending Receivable | `arrow.down.left.circle.fill` |
| Pending Payable | `arrow.up.right.circle.fill` |
| Settings | `slider.horizontal.3` |

### 3.2 Category Symbol Mapping
- Food & Dining: `fork.knife`
- Groceries: `cart.fill`
- Rent & Utilities: `house.fill`
- Transport: `tram.fill` / `car.fill`
- Entertainment: `ticket.fill`
- Shopping: `bag.fill`
- Health: `cross.case.fill`
- Education: `book.fill`
- Subscriptions: `repeat.circle.fill`
- Other: `ellipsis.circle.fill`

---

## 4. Spacing, Layout & Corner Radius System

Pocket uses a **4pt base grid** for consistent rhythm and generous breathing room.

### 4.1 Spacing Tokens
- `spacingXXS`: `4pt` — Icon-to-micro-label gap, tight stacked metadata.
- `spacingXS`: `8pt` — Inline badge padding, compact element gap.
- `spacingSM`: `12pt` — Inner row spacing, chip spacing.
- `spacingMD`: `16pt` — Standard card internal padding and section vertical spacing.
- `spacingLG`: `24pt` — Major section separation on scrollable dashboards.
- `spacingXL`: `32pt` — Top-level hero breathing space and empty-state padding.

### 4.2 Shape & Elevation
- **Card Corner Radius:** `16pt` (`RoundedRectangle(cornerRadius: 16, style: .continuous)`).
- **Button / Input Corner Radius:** `12pt` (`.continuous`).
- **Pill / Status Badge:** `Capsule()`.
- **Surface Separation:** Prefer subtle `1pt` `pocketBorder` (`#DCE3DE`) + crisp background contrast (`#FFFFFF` card on `#F8F9F7` canvas) over heavy drop shadows. Use only ultra-soft ambient shadow (`color: pocketForest.opacity(0.05), radius: 8, y: 2`) on primary floating/hero elements.

### 4.3 Touch Targets & Safe Areas
- Minimum interactive touch target: **44 × 44 pt** on all buttons, chips, category pickers, and settlement toggles.
- Primary "Add Expense / Split" action sits in an easy thumb-reachable position without obscuring list bottom rows (apply safe bottom content inset).

---

## 5. Reusable SwiftUI Component Library (`Pocket/Components/`)

Every screen is composed from shared, documented UI primitives:

1. **`PocketCard`**: Standard elevated container (`pocketSurface`, `16pt` continuous radius, `1pt` `pocketBorder`, standard `16pt` padding).
2. **`TrueSpendBannerCard`**: Signature hero card showing **TrueSpend** vs. **Out-of-Pocket Paid** with an expandable/clear explanation pill (*"₹1,800 fronted for friends excluded from personal spend"*).
3. **`MoneyText`**: Renders `Int64` paise using `CurrencyFormatter` with `.monospacedDigit()`, semantic sign coloring, and full VoiceOver currency pronunciation.
4. **`AmountKeypadField`**: Custom integer-paise entry component that prevents floating-point input errors and supports ₹ whole-rupee + optional `.paise` entry cleanly.
5. **`BudgetProgressRow`**: Category or period budget bar with `pocketGreen` / `pocketAmber` / `pocketCoral` semantic fill, pace marker, remaining paise text, and SF Symbol status indicator.
6. **`StatusBadge`**: Accessible `Capsule()` pill combining SF Symbol + short text for `Settled`, `Pending`, `Over Budget`, `TrueSpend`, and `Offline Local Demo`.
7. **`TransactionRow`**: Unified, original row layout showing category icon badge, title, friend/group subtitle (if shared), timestamp, and right-aligned `MoneyText` (with TrueSpend share sub-label when different from paid amount).
8. **`FriendAvatarBadge`**: Circular initials or SF Symbol avatar using deterministic muted botanical-earth palette tints.
9. **`InsightCalloutCard`**: Actionable insight card with category/trend SF Symbol, concise 2-line takeaway, and optional drill-down chevron.
10. **`PocketEmptyStateView`**: Friendly offline-first empty state with SF Symbol illustration, clear message, and direct action button (including optional "Load Sample Data").

---

## 6. Motion & Accessibility Standards

- **Reduce Motion Support:** Respect `@Environment(\.accessibilityReduceMotion)`—replace spring transitions with clean cross-fades when enabled.
- **VoiceOver Grouping:** Combine composite rows (`TransactionRow`, `BudgetProgressRow`) with `.accessibilityElement(children: .combine)` and concise, natural spoken summaries (e.g., *"Dinner at Cafe Coffee Day, ₹1,200 paid, your share ₹400, Food and Dining, yesterday"*).
- **Dynamic Type Testing Matrix:** Verify all core cards and rows at default (`Large`), `XXLarge`, and `AX3` sizes without clipping or horizontal overflow.
