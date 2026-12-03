# PhishGuard — Dark Slidable Glassmorphism & Phishing Album UX

Both the live web UI ([`index.html`](../index.html)) and the SwiftUI client ([`PhishGuardSwift`](Package.swift)) feature a **dark obsidian & subtle crimson-rose Glassmorphism** design with **horizontally slidable sections** and a **4-track phishing-themed background album**.

## 1. Horizontally Slidable Sections
- Instead of hiding tabs inside a single static view, all four workspaces (**01 Links & PDF**, **02 SMS & Email**, **03 Transaction**, **04 Analytics**) live in a smooth horizontal carousel:
  - **Web ([`index.html`](../index.html)):** CSS `scroll-snap-type: x mandatory` track with `‹` / `›` slide controls, progress indicator dots, dock pills, trackpad/touch swipe, and `←` / `→` keyboard navigation.
  - **SwiftUI ([`PhishGuardApp.swift`](Sources/PhishGuardApp/PhishGuardApp.swift)):** Paged horizontal `TabView` on iOS / `ScrollViewReader` horizontal carousel on macOS with synced progress indicators.

## 2. Dark Phishing-Themed Background Album (`assets/`)
- Four atmospheric dark artworks served at `/assets/...` by [`app.py`](../app.py):
  1. `album_1_links.png` — Phishing Hook & Node Mesh
  2. `album_2_sms.png` — Intercepted Crimson Data Streams
  3. `album_3_txn.png` — Obsidian Fraud Radar Vault
  4. `album_4_analytics.png` — SOC Threat Telemetry Horizon
- Sliding between sections smoothly cross-fades the background album artwork behind the frosted dark glass scrim, with an interactive album cycle pill.

## 3. Dark Theme & Graphical Analytics
- **Dark Obsidian Glass:** Deep `#06070C` backdrop with frosted dark cards (`rgba(18, 20, 31, 0.72)`), specular highlights, crisp `#F8FAFC` text, and crimson-rose accents (`#E11D48` / `#FB7185`).
- **Graphical Analytics:** KPI strip, interactive Risk Trajectory area/line chart, Verdict Breakdown donut chart, Algorithm Benchmark bars, Channel mix bars, and `2×2` Confusion Matrix heatmaps.
