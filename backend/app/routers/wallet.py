from datetime import date
from typing import Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.ai.categorization import get_categorizer
from app.core.db import get_db
from app.deps import get_current_user, require_user
from app.models import Category, User
from app.schemas import (
    CategorizeIn, CategorizeOut, CategoryOut, CategoryPatchIn, ExpenseIn, IncomeIn, TxCategory, TxOut,
    TxPage, WalletSummaryOut,
)
from app.services import wallet

router = APIRouter(tags=["wallet"])


@router.get("/categories", response_model=list[CategoryOut])
def categories(_: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return db.scalars(select(Category).where(Category.is_active).order_by(Category.category_id)).all()


@router.get("/wallet/summary", response_model=WalletSummaryOut)
def wallet_summary(user: User = Depends(require_user), db: Session = Depends(get_db)):
    return wallet.summary(db, user)


@router.post("/transactions/income", response_model=TxOut, status_code=201)
def add_income(data: IncomeIn, user: User = Depends(require_user), db: Session = Depends(get_db)):
    return wallet.add_income(db, user, data)


@router.post("/transactions/expense", response_model=TxOut, status_code=201)
def add_expense(data: ExpenseIn, user: User = Depends(require_user), db: Session = Depends(get_db)):
    return wallet.add_expense(db, user, data)


@router.get("/transactions", response_model=TxPage)
def list_transactions(
    q: str | None = Query(None, max_length=100),
    tx_type: Literal["INCOME", "EXPENSE"] | None = None,
    category_id: int | None = None,
    date_from: date | None = None,
    date_to: date | None = None,
    page: int = Query(1, ge=1, le=10_000),
    page_size: int = Query(20, ge=1, le=100),
    user: User = Depends(require_user),
    db: Session = Depends(get_db),
):
    return wallet.list_transactions(db, user, q=q, tx_type=tx_type, category_id=category_id,
                                    date_from=date_from, date_to=date_to, page=page, page_size=page_size)


@router.get("/transactions/{transaction_id}", response_model=TxOut)
def get_transaction(transaction_id: UUID, user: User = Depends(require_user), db: Session = Depends(get_db)):
    return wallet.tx_out(wallet.get_own_transaction(db, user, transaction_id))


@router.patch("/transactions/{transaction_id}/category", response_model=TxOut)
def patch_category(transaction_id: UUID, data: CategoryPatchIn,
                   user: User = Depends(require_user), db: Session = Depends(get_db)):
    return wallet.override_category(db, user, transaction_id, data.category_id)


@router.post("/transactions/{transaction_id}/delete")
def delete_expense(transaction_id: UUID, user: User = Depends(require_user), db: Session = Depends(get_db)):
    """Delete one of the user's expenses and refund its amount to the balance."""
    wallet.delete_expense(db, user, transaction_id)
    return {"deleted": True}


@router.post("/ai/categorize", response_model=CategorizeOut)
def categorize_preview(data: CategorizeIn, _: User = Depends(require_user), db: Session = Depends(get_db)):
    """Preview the AI category while the user types (nothing is saved)."""
    pred = get_categorizer().predict(data.merchant)
    cat = db.scalar(select(Category).where(Category.name == pred.category))
    return CategorizeOut(category=TxCategory(category_id=cat.category_id, name=cat.name),
                         confidence=pred.confidence, model_name=pred.model_name, is_fallback=pred.is_fallback)