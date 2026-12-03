# PhishGuard

Explainable phishing, scam-message, phone-number, PDF, and transaction-fraud detection platform powered by **FastAPI**, **XGBoost**, **SHAP**, and **SQLite**, featuring a **dark slidable Glassmorphism web console** and a companion **SwiftUI** client.

---

## Features

- **URL & Domain Scanner (`POST /api/check`)**
  - Extracts 28 lexical, domain-structure, homoglyph (IDN/punycode + Cyrillic/Greek lookalikes), typosquatting/edit-distance, and brand-impersonation features (`URL_VERSION = 5`).
  - Combines an **XGBoost** classifier + **SHAP** top-factor explanations with deterministic security rules and trusted-domain allowlisting.
  - Checks community threat feeds every 6 hours (`openphish.com/feed.txt` and `Phishing.Database/phishing-links-NEW-today.txt`, plus `urlhaus-api.abuse.ch` when `URLHAUS_KEY` is set).
  - Optional **Deep Scan Mode**: live DNS resolution, SSRF-safe public IP checks, SSL certificate age/validation, RDAP & WHOIS domain age, redirect chain & HTML form/password/title inspection, plus optional Google Safe Browsing (`GSB_API_KEY`) and VirusTotal (`VT_API_KEY`) lookups.

- **Phone Number Risk Analyzer (`POST /api/check` / `POST /api/text`)**
  - Parses standalone numbers, `tel:` / `sms:` URIs, and `wa.me` / WhatsApp links using `phonenumbers` (validity, line type such as VoIP/premium-rate/shared-cost, carrier, region, repeating/sequential digit runs, and Indian `140`-series telemarketing detection).
  - Recognizes official emergency/cybercrime helplines (`112`, `100`, `1930`, `911`, `999`, `000`, etc.) and generates Google & Truecaller OSINT lookup links.
  - Supports optional Veriphone API verification (`VERIPHONE_KEY`).

- **SMS & Email Inspector (`POST /api/text`)**
  - Scores urgency/pressure phrases, credential requests (`OTP`, `PIN`, `CVV`, `password`, `Aadhaar`, `PAN card`), threats, prize bait, excessive uppercase/punctuation, and scans extracted links and phone numbers in the message.

- **PDF Threat Scanner (`POST /api/pdf`)**
  - Inspects uploaded PDFs with `pypdf` for embedded URIs, page text URLs, annotation `/A -> /URI` actions, and risky structural tags (`/JS`, `/OpenAction`, `/Launch`, `/EmbeddedFile`).

- **Transaction Fraud Engine (`POST /api/txn`)**
  - Evaluates 9 behavioral/transaction features (`amount`, `hour`, `is_new_device`, `is_foreign`, `merchant_risk`, `txns_last_hour`, `distance_from_home_km`, `account_age_days`, `amount_vs_avg`) using XGBoost + SHAP explanations.

- **Feedback Loop & Live Retraining (`POST /api/feedback`, `POST /api/retrain`)**
  - Stores scan history and user corrections (`It's Bad` / `It's Safe`) in SQLite (`checks.db`).
  - Retrains the `url` or `txn` XGBoost model with `5x` sample weight on feedback rows (minimum 5 corrections) and reports before/after test-set FPR and recall.

- **Dark Slidable Glassmorphism UI (`index.html`) & SwiftUI App (`PhishGuardSwift/`)**
  - **4 Horizontally Slidable Workspaces:** `01 · Links & PDF`, `02 · SMS & Email`, `03 · Transaction`, and `04 · Analytics` with swipe/trackpad scrolling, `‹` / `›` navigation buttons, progress dots, and `←` / `→` keyboard shortcuts.
  - **Dark Phishing Background Album (`assets/`):** 4 cross-fading dark artworks (`album_1_links.png` – `album_4_analytics.png`) synced to the active section.
  - **Live UX & Graphical Analytics:** 5-second live telemetry sync, real-time typing heuristic previews, KPI cards, interactive **Risk Trajectory** SVG/Canvas chart, **Verdict Breakdown** donut chart, **Algorithm Benchmark** comparison bars (`Logistic Regression`, `Random Forest`, `XGBoost`), channel volume mix, `2×2` confusion matrix heatmaps, and a filterable audit stream.

---

## Project Structure

```text
phishyfree/
├── app.py                     # FastAPI backend, ML training/SHAP engine, feed loader & SQLite store
├── index.html                 # Dark slidable Glassmorphism web UI + SVG analytics dashboard
├── assets/
│   ├── album_1_links.png      # Background art: Hook Mesh
│   ├── album_2_sms.png        # Background art: Intercepted Streams
│   ├── album_3_txn.png        # Background art: Fraud Radar
│   └── album_4_analytics.png  # Background art: SOC Horizon
├── PhishGuardSwift/           # Cross-platform SwiftUI client (macOS 13+ / iOS 16+)
│   ├── Package.swift
│   ├── UX_DESIGN.md
│   └── Sources/PhishGuardApp/
│       ├── APIClient.swift
│       ├── GlassTheme.swift
│       ├── Models.swift
│       ├── PhishGuardApp.swift
│       ├── ResultCardView.swift
│       └── ScannerViews.swift
├── models/                    # Auto-generated XGBoost models & train/val/test splits
├── checks.db                  # SQLite database for scan logs and user feedback
└── top-1m.csv                 # Domain ranking dataset
```

---

## Installation & Running

### 1. Python Backend + Web Console

Install the Python dependencies:

```bash
pip install fastapi uvicorn pydantic numpy pandas scikit-learn xgboost joblib shap python-multipart pypdf phonenumbers python-whois
```

Start the server:

```bash
python app.py
```

On first run, `app.py` trains and caches the `url` and `txn` models under `models/`, then serves the UI and API at:

- **Web Console:** `http://127.0.0.1:8000`
- **API Docs (Swagger):** `http://127.0.0.1:8000/docs`

### 2. Optional Environment Variables & Data Files

| Variable | Purpose | Default |
| --- | --- | --- |
| `FEEDS` | Set `0` to disable background threat feed downloads | `1` |
| `DEFAULT_REGION` | Default phone number parsing region | `IN` |
| `URLHAUS_KEY` | abuse.ch Auth-Key for URLhaus recent feed & deep lookup | unset |
| `GSB_API_KEY` | Google Safe Browsing API key (Deep Scan) | unset |
| `VT_API_KEY` | VirusTotal API v3 key (Deep Scan) | unset |
| `VERIPHONE_KEY` | Veriphone API key for phone verification (Deep Scan) | unset |

Optional local files under `data/` (automatically loaded if present):
- `data/urls.csv` (`url`, `label` columns to train on custom URL data instead of synthetic URLs)
- `data/top_domains.txt` (adds up to first 10,000 domains to `TRUSTED`)
- `data/blocklist.txt` (newline-separated URLs/domains added to `BLOCKLIST`)
- `data/scam_numbers.txt` (newline-separated reported scam phone numbers)

### 3. SwiftUI Client (macOS / iOS)

1. Start the backend (`python app.py`).
2. Open `PhishGuardSwift/Package.swift` in Xcode on macOS (`macOS 13+` / `iOS 16+`) and run the `PhishGuardApp` target.
3. On a physical iOS device, run the backend on your LAN (`uvicorn app:app --host 0.0.0.0 --port 8000`) and update the endpoint via **API: Config** in the app header.

---

## API Endpoints

| Method | Endpoint | Description |
| --- | --- | --- |
| `GET` | `/` | Serves the dark slidable Glassmorphism web UI (`index.html`) |
| `GET` | `/assets/{file}` | Serves phishing background album artwork |
| `POST` | `/api/check` | Scans a list of URLs or phone numbers (`{ "urls": [...], "deep": false }`) |
| `POST` | `/api/text` | Scans SMS/email text plus any embedded links and phone numbers |
| `POST` | `/api/pdf` | Uploads a `.pdf` file (`multipart/form-data`) and scans links & PDF flags |
| `POST` | `/api/txn` | Evaluates a 9-field financial transaction with SHAP explanations |
| `POST` | `/api/feedback` | Saves user feedback (`label`: `1` bad, `0` safe) for a check ID |
| `POST` | `/api/retrain` | Retrains `"url"` or `"txn"` model incorporating saved feedback |
| `GET` | `/api/recent` | Returns recent checks (`?n=25`) |
| `GET` | `/api/stats` | Returns verdict counts, held-out metrics, model benchmarks, and feedback counts |
