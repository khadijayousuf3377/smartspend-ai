"""Endpoints for the 5 finance AI modules."""
from datetime import date, timedelta

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.ai import anomaly, forecast, health_score, rescue_plan, safe_to_spend
from app.core.db import get_db
from app.deps import require_user
from app.models import Transaction, User
from app.schemas import In, PositiveMoney, TxOut
from app.services import wallet
from app.services.insights_data import get_profile, get_transactions

router = APIRouter(prefix="/insights", tags=["insights"])

HISTORY_DAYS = 90
SCAN_DAYS = 30


class SimulateIn(In):
    amount: PositiveMoney


def _load(db: Session, user: User):
    today = date.today()
    return today, get_profile(db, user), get_transactions(db, user, HISTORY_DAYS, today)


@router.get("/health-score")
def get_health_score(user: User = Depends(require_user), db: Session = Depends(get_db)):
    today, profile, txs = _load(db, user)
    return health_score.calculate(profile, txs, today)


@router.get("/safe-to-spend")
def get_safe_to_spend(user: User = Depends(require_user), db: Session = Depends(get_db)):
    today, profile, txs = _load(db, user)
    return safe_to_spend.calculate(profile, txs, today)


@router.post("/safe-to-spend/simulate")
def simulate_purchase(data: SimulateIn, user: User = Depends(require_user), db: Session = Depends(get_db)):
    today, profile, txs = _load(db, user)
    sts = safe_to_spend.calculate(profile, txs, today)
    return safe_to_spend.simulate(sts, float(data.amount))


@router.get("/forecast")
def get_forecast(days: int | None = Query(None, ge=1, le=60),
                 user: User = Depends(require_user), db: Session = Depends(get_db)):
    today, profile, txs = _load(db, user)
    return forecast.calculate(profile, txs, today, days)


@router.get("/rescue-plan")
def get_rescue_plan(planned_purchase: float = Query(0, ge=0, le=1_000_000_000),
                    user: User = Depends(require_user), db: Session = Depends(get_db)):
    today, profile, txs = _load(db, user)
    fc = forecast.calculate(profile, txs, today)
    return rescue_plan.build(profile, txs, today, fc, planned_purchase)


@router.post("/anomalies/scan")
def scan_anomalies(user: User = Depends(require_user), db: Session = Depends(get_db)):
    """Re-check the last 30 days of expenses and save is_anomaly / anomaly_score."""
    today, _, txs = _load(db, user)
    cutoff = today - timedelta(days=SCAN_DAYS - 1)
    scanned, flagged = 0, []
    for tx in txs:
        if tx.tx_type != "EXPENSE" or tx.tx_date < cutoff:
            continue
        # Judge against earlier entries, including ones from the same day.
        history = [t for t in txs if (t.tx_date, t.created_at) < (tx.tx_date, tx.created_at)]
        result = anomaly.check(history, float(tx.amount), tx.category_id, tx.tx_date)
        tx.is_anomaly = result.is_anomaly
        tx.anomaly_score = result.score
        scanned += 1
        if result.is_anomaly:
            flagged.append({"transaction_id": tx.transaction_id, "merchant": tx.merchant,
                            "amount": float(tx.amount), "tx_date": tx.tx_date,
                            "score": result.score, "method": result.method, "reason": result.reason})
    db.commit()
    return {"scanned": scanned, "flagged": flagged}


@router.get("/anomalies", response_model=list[TxOut])
def list_anomalies(user: User = Depends(require_user), db: Session = Depends(get_db)):
    stmt = (select(Transaction)
            .where(Transaction.user_id == user.user_id, Transaction.is_anomaly.is_(True))
            .order_by(Transaction.tx_date.desc()).limit(50))
    return [wallet.tx_out(t) for t in db.scalars(stmt).all()]