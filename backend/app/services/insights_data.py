"""Database loading for the insights engines (engines themselves never touch the DB)."""
from datetime import date, timedelta

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import Transaction, User, WalletProfile


def get_profile(db: Session, user: User) -> WalletProfile | None:
    return db.scalar(select(WalletProfile).where(WalletProfile.user_id == user.user_id))


def get_transactions(db: Session, user: User, days: int, today: date) -> list[Transaction]:
    start = today - timedelta(days=days - 1)
    stmt = (select(Transaction)
            .where(Transaction.user_id == user.user_id,
                   Transaction.tx_date >= start,
                   Transaction.tx_date <= today)
            .order_by(Transaction.tx_date))
    return list(db.scalars(stmt).all())
