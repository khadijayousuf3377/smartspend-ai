"""Safe-to-Spend engine + "Can I afford this?" simulator.

safe_to_spend = balance - emergency_reserve - (money needed for essentials until salary)
"""
from dataclasses import dataclass

from app.ai.finance_common import (
    balance_of, days_to_salary, history_days, in_window, is_essential, is_expense, reserve_of, total,
)

LOOKBACK_DAYS = 90


@dataclass
class SafeToSpendResult:
    current_balance: float
    emergency_reserve: float
    days_to_salary: int
    reserved_for_essentials: float
    safe_to_spend: float
    safe_per_day: float


@dataclass
class SimulationResult:
    amount: float
    verdict: str  # SAFE | CAUTION | UNSAFE
    balance_after: float
    safe_to_spend_after: float
    safe_per_day_after: float
    message: str


def calculate(profile, transactions, today) -> SafeToSpendResult:
    balance = balance_of(profile)
    reserve = reserve_of(profile)
    days = days_to_salary(profile, today)

    # Average daily essential spending, learned from the user's own history.
    hist = history_days(transactions, today, LOOKBACK_DAYS)
    essentials = [t for t in in_window(transactions, today, hist) if is_expense(t) and is_essential(t)]
    # Skip unusual purchases; spread bills over at least a month.
    essential_per_day = total([t for t in essentials if not t.is_anomaly]) / max(hist, 30)

    reserved = round(essential_per_day * days, 2)
    safe = max(0.0, round(balance - reserve - reserved, 2))
    return SafeToSpendResult(
        current_balance=round(balance, 2),
        emergency_reserve=round(reserve, 2),
        days_to_salary=days,
        reserved_for_essentials=reserved,
        safe_to_spend=safe,
        safe_per_day=round(safe / days, 2),
    )


def simulate(sts: SafeToSpendResult, amount: float) -> SimulationResult:
    """What happens if the user spends `amount` today?"""
    balance_after = round(sts.current_balance - amount, 2)
    safe_after = round(sts.safe_to_spend - amount, 2)

    if balance_after < sts.emergency_reserve:
        verdict = "UNSAFE"
        message = "This purchase would dip into your emergency reserve."
    elif safe_after < 0:
        verdict = "CAUTION"
        message = "You can pay for it, but it uses money you need for essentials before salary."
    else:
        verdict = "SAFE"
        message = f"Safe. You'd still have {safe_after / sts.days_to_salary:.0f} per day until salary."

    safe_after = max(0.0, safe_after)
    return SimulationResult(
        amount=round(amount, 2),
        verdict=verdict,
        balance_after=balance_after,
        safe_to_spend_after=safe_after,
        safe_per_day_after=round(safe_after / sts.days_to_salary, 2),
        message=message,
    )