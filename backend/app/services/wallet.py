"""Income/expense recording with atomic balance updates (FR-04, FR-05, FR-06, FR-09)."""
from datetime import date
from decimal import Decimal
from uuid import UUID

from sqlalchemy import delete, func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.ai.categorization import get_categorizer
from app.core import clock
from app.core.config import settings
from app.core.errors import AppError
from app.models import Category, CategoryOverride, Transaction, User, WalletProfile
from app.schemas import (
    ExpenseIn, IncomeIn, TxCategory, TxOut, TxPage, WalletSummaryOut,
)


def tx_out(tx: Transaction) -> TxOut:
    return TxOut(
        transaction_id=tx.transaction_id,
        tx_type=tx.tx_type,
        merchant=tx.merchant,
        amount=tx.amount,
        tx_date=tx.tx_date,
        category=TxCategory(category_id=tx.category.category_id, name=tx.category.name) if tx.category else None,
        category_source=tx.category_source,
        ai_confidence=float(tx.ai_confidence) if tx.ai_confidence is not None else None,
        is_manual_override=tx.is_manual_override,
        needs_confirmation=tx.category_source == "AI_FALLBACK" and not tx.is_manual_override,
        is_anomaly=tx.is_anomaly,
        created_at=tx.created_at,
    )


def _active_category(db: Session, category_id: int) -> Category:
    cat = db.get(Category, category_id)
    if cat is None or not cat.is_active:
        raise AppError(400, "INVALID_CATEGORY", "This category does not exist or is inactive.",
                       {"category_id": "Invalid category"})
    return cat


def _common_checks(db: Session, user: User, data: IncomeIn | ExpenseIn) -> None:
    if data.tx_date > clock.today():
        raise AppError(400, "FUTURE_DATE", "Transaction date cannot be in the future.", {"tx_date": "Future date"})
    if data.amount > settings.max_txn_amount:
        raise AppError(400, "AMOUNT_TOO_LARGE", f"Amount cannot exceed {settings.max_txn_amount}.",
                       {"amount": "Too large"})
    dup = db.scalar(select(Transaction.transaction_id).where(
        Transaction.user_id == user.user_id, Transaction.client_ref == data.client_ref))
    if dup:
        raise AppError(409, "DUPLICATE_SUBMISSION", "This transaction was already recorded.")


def _lock_profile(db: Session, user: User) -> WalletProfile:
    # Row lock: concurrent requests for the same wallet run one after another
    # populate_existing: re-read the balance after acquiring the lock, never trust a cached value
    return db.scalar(
        select(WalletProfile).where(WalletProfile.user_id == user.user_id)
        .with_for_update().execution_options(populate_existing=True)
    )


def _save(db: Session, tx: Transaction) -> TxOut:
    db.add(tx)
    try:
        db.commit()
    except IntegrityError:  # same client_ref raced past the pre-check
        db.rollback()
        raise AppError(409, "DUPLICATE_SUBMISSION", "This transaction was already recorded.")
    db.refresh(tx)
    return tx_out(tx)


def add_income(db: Session, user: User, data: IncomeIn) -> TxOut:
    _common_checks(db, user, data)
    profile = _lock_profile(db, user)
    profile.current_balance = profile.current_balance + data.amount
    tx = Transaction(user_id=user.user_id, tx_type="INCOME", merchant=data.merchant, amount=data.amount,
                     tx_date=data.tx_date, client_ref=data.client_ref)
    return _save(db, tx)


def add_expense(db: Session, user: User, data: ExpenseIn) -> TxOut:
    _common_checks(db, user, data)
    if data.category_id is not None:
        category = _active_category(db, data.category_id)
        source, confidence = "USER", None
    else:
        pred = get_categorizer().predict(data.merchant)
        category = db.scalar(select(Category).where(Category.name == pred.category))
        if category is None or not category.is_active:  # predicted category disabled by admin
            category = db.scalar(select(Category).where(Category.name == "Other"))
            source = "AI_FALLBACK"
        else:
            source = "AI_FALLBACK" if pred.is_fallback else "AI"
        confidence = Decimal(str(pred.confidence))

    profile = _lock_profile(db, user)
    if data.amount > profile.current_balance:
        db.rollback()
        raise AppError(400, "INSUFFICIENT_BALANCE",
                       f"Not enough balance. Available: {profile.current_balance}.", {"amount": "Exceeds balance"})
    profile.current_balance = profile.current_balance - data.amount
    tx = Transaction(user_id=user.user_id, tx_type="EXPENSE", merchant=data.merchant, amount=data.amount,
                     tx_date=data.tx_date, client_ref=data.client_ref, category_id=category.category_id,
                     category_source=source, ai_confidence=confidence)
    return _save(db, tx)


def _escape_like(q: str) -> str:
    return q.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


def list_transactions(db: Session, user: User, *, q: str | None, tx_type: str | None,
                      category_id: int | None, date_from: date | None, date_to: date | None,
                      page: int, page_size: int) -> TxPage:
    if date_from and date_to and date_from > date_to:
        raise AppError(400, "INVALID_RANGE", "date_from must be on or before date_to.")
    conds = [Transaction.user_id == user.user_id]
    if q and q.strip():
        conds.append(Transaction.merchant.ilike(f"%{_escape_like(q.strip())}%", escape="\\"))
    if tx_type:
        conds.append(Transaction.tx_type == tx_type)
    if category_id is not None:
        conds.append(Transaction.category_id == category_id)
    if date_from:
        conds.append(Transaction.tx_date >= date_from)
    if date_to:
        conds.append(Transaction.tx_date <= date_to)
    total = db.scalar(select(func.count()).select_from(Transaction).where(*conds))
    rows = db.scalars(
        select(Transaction).where(*conds)
        .order_by(Transaction.tx_date.desc(), Transaction.created_at.desc())
        .offset((page - 1) * page_size).limit(page_size)
    ).all()
    return TxPage(items=[tx_out(t) for t in rows], total=total or 0, page=page, page_size=page_size)


def get_own_transaction(db: Session, user: User, transaction_id: UUID) -> Transaction:
    tx = db.get(Transaction, transaction_id)
    if tx is None or tx.user_id != user.user_id:  # never reveal that another user's record exists
        raise AppError(404, "NOT_FOUND", "Transaction not found.")
    return tx


def override_category(db: Session, user: User, transaction_id: UUID, category_id: int) -> TxOut:
    tx = get_own_transaction(db, user, transaction_id)
    if tx.tx_type != "EXPENSE":
        raise AppError(400, "NOT_AN_EXPENSE", "Only expenses have categories.")
    new_cat = _active_category(db, category_id)
    db.add(CategoryOverride(
        transaction_id=tx.transaction_id, user_id=user.user_id, old_category_id=tx.category_id,
        new_category_id=new_cat.category_id,
        model_name=None if tx.category_source == "USER" else get_categorizer().name,
        ai_confidence=tx.ai_confidence,
    ))
    tx.category_id = new_cat.category_id
    tx.category_source = "USER"
    tx.is_manual_override = True
    db.commit()
    db.refresh(tx)
    return tx_out(tx)


def delete_expense(db: Session, user: User, transaction_id: UUID) -> None:
    """Delete an expense and give its amount back to the wallet balance."""
    tx = get_own_transaction(db, user, transaction_id)
    if tx.tx_type != "EXPENSE":
        raise AppError(400, "NOT_AN_EXPENSE", "Only expenses can be deleted.")
    profile = _lock_profile(db, user)
    profile.current_balance = profile.current_balance + tx.amount
    db.execute(delete(CategoryOverride).where(CategoryOverride.transaction_id == tx.transaction_id))
    db.delete(tx)
    db.commit()


def summary(db: Session, user: User) -> WalletSummaryOut:
    p = user.profile
    db.refresh(p)
    today = clock.today()
    month_start = today.replace(day=1)
    sums = dict(db.execute(
        select(Transaction.tx_type, func.coalesce(func.sum(Transaction.amount), 0))
        .where(Transaction.user_id == user.user_id, Transaction.tx_date >= month_start,
               Transaction.tx_date <= today)
        .group_by(Transaction.tx_type)
    ).all())
    days = (p.next_salary_date - today).days if p.next_salary_date else None
    return WalletSummaryOut(
        current_balance=p.current_balance,
        monthly_income=p.monthly_income,
        emergency_reserve=p.emergency_reserve,
        next_salary_date=p.next_salary_date,
        days_to_salary=days,
        month_income=Decimal(sums.get("INCOME", 0)),
        month_expense=Decimal(sums.get("EXPENSE", 0)),
    )