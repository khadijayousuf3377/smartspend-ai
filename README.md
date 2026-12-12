---
title: SmartSpend
sdk: docker
app_port: 7860
---

# SmartSpend AI

**A simulated digital wallet with AI spending coaching.** Final Year Project, COMSATS University Islamabad, Wah Campus.

SmartSpend lets a user record income and expenses in a practice wallet (no real money, no bank connection). It categorizes each expense automatically, and it is being extended to score spending health, answer "Can I buy it?" before a purchase, and suggest a rescue plan when a purchase doesn't fit the budget.

> Simulated wallet only: it does not connect to real banks, move real money, or give investment or tax advice.

## Architecture

```
Flutter app (Android)  â”€â”€HTTPS/JSONâ”€â”€â–¶  FastAPI backend  â”€â”€SQLâ”€â”€â–¶  Supabase PostgreSQL
                                            â”‚
                                            â””â”€â”€ AI adapters (categorizer, with rule-based fallback)
```

| Layer | Tech |
|---|---|
| Mobile | Flutter (Material 3, Android 8.0+ / API 26), provider, flutter_secure_storage |
| Backend | Python 3.11, FastAPI, Pydantic v2, SQLAlchemy 2, Alembic, JWT + bcrypt |
| Database | Supabase PostgreSQL (row-level security on every table) |
| ML | scikit-learn (TF-IDF + Logistic Regression categorizer); planned: DistilBERT, Isolation Forest, LSTM |
| Hosting | Backend on Render: https://smartspend-jc57.onrender.com ([Swagger docs](https://smartspend-jc57.onrender.com/docs)) |

## Features

**Working now (30% milestone)**
- Register, log in, log out; JWT stored in the Android Keystore; role-based access (USER / ADMIN)
- Wallet setup: monthly income, emergency reserve, salary date
- Add income and expenses; live balance; searchable, filterable transaction history
- AI expense categorization (Food, Transport, Shopping, Bills, Education, Other), with "You set" overrides
- Admin view: user list
- The app wakes the free-tier cloud server automatically and shows a "Waking up the serverâ€¦" screen

**Planned**
- Spending Health Score (0â€“100) with explanation
- Pre-purchase simulator ("Can I buy it?": Green / Yellow / Red)
- Rescue Plan that trims only flexible budgets, never bills or the emergency reserve
- Unusual-transaction detection, spending forecasts, an in-app assistant, admin analytics

Progress by step is tracked in [TRACK.md](TRACK.md).

## Try the app

Download or build the release APK (see below) and install it on an Android phone (8.0 or newer). It talks to the cloud backend over HTTPS, so it works on Wi-Fi or mobile data.

The backend runs on Render's free tier, which sleeps when idle. **The first launch can take up to a minute** while the server wakes up.

## Run it yourself

Full step-by-step guide: [docs/guides/RUN_30_PERCENT.md](docs/guides/RUN_30_PERCENT.md). Short version (Windows PowerShell):

**Backend**
```powershell
cd backend
py -3.11 -m venv .venv; .\.venv\Scripts\Activate.ps1
pip install -r requirements.txt
copy .env.example .env          # then fill in your Supabase URLs, JWT secret, admin account
alembic upgrade head
python -m scripts.seed_admin
uvicorn app.main:app --reload --host 0.0.0.0 --port 8000   # http://localhost:8000/docs
pytest -q                       # uses the separate TEST database only
```

**Mobile app**
```powershell
cd mobile
flutter pub get
flutter test
flutter run                                                     # uses the cloud backend
flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000     # emulator + local backend
flutter build apk --release     # -> build\app\outputs\flutter-apk\app-release.apk
```
In the app, âš™ **Server address** switches between the cloud server and a local laptop.

**ML (categorizer)**
```powershell
pip install -r ml\requirements.txt
python ml\src\train_categorizer.py   # run from the repo root; writes ml\models\categorizer_tfidf_lr_v1.joblib + report
```
Results compared with the baselines: [docs/ml_reports/categorization_baselines.md](docs/ml_reports/categorization_baselines.md).

## Repository layout

```
backend/   FastAPI app (routers â†’ services â†’ models/schemas), Alembic migrations, tests
mobile/    Flutter app (smartspend_mobile)
ml/        training code, merchant data, trained models
docs/      guides, ML reports, test logs (one per step)
PLAN.md    condensed project specification
TRACK.md   step-by-step progress
```

## Testing

- Backend: integration tests against the real FastAPI app and a separate Supabase test project (normal, boundary, invalid input, auth, cross-user isolation and duplicate cases).
- Mobile: `flutter test` unit tests (validators, server address, network retry and wake-up rules).
- Results for each step are recorded in [docs/test_logs/](docs/test_logs/).

## Team

- Hamza Rauf: app, API, database
- Kafayat Ullah: AI and logic

## Credits

- Brand font **Lemon Milk** by Marsnev (free for personal and educational use); body font Inter.
- Transaction data: Kaggle *personal-finance-data* (ramyapintchy).
