"""Rescue Plan engine: when the forecast says the balance will fall below the
emergency reserve before salary, suggest cuts in non-essential categories."""
from collections import defaultdict
from dataclasses import dataclass, field

from app.ai.finance_common import (
    balance_of, history_days, in_window, is_essential, is_expense, reserve_of,
)
from app.ai.forecast import ForecastResult

MAX_CUT_SHARE = 0.5  # never ask the user to cut more than half of a category


@dataclass
class RescueStep:
    category: str
    spent_last_30_days: float
    suggested_cut: float
    message: str


@dataclass
class RescuePlan:
    needs_rescue: bool
    shortfall: float
    projected_balance: float
    daily_limit: float
    covered: bool
    summary: str
    steps: list[RescueStep] = field(default_factory=list)


def build(profile, transactions, today, forecast: ForecastResult, planned_purchase: float = 0.0) -> RescuePlan:
    """planned_purchase: amount the user wants to spend today (from the simulator), 0 if none."""
    reserve = reserve_of(profile)
    days = forecast.horizon_days
    balance = balance_of(profile) - planned_purchase
    projected = round(forecast.projected_balance - planned_purchase, 2)
    # Max spend per day so the balance lands exactly on the reserve at salary day.
    daily_limit = round(max(0.0, (balance - reserve) / days), 2)
    shortfall = round(max(0.0, reserve - projected), 2)

    if shortfall == 0:
        return RescuePlan(False, 0.0, projected, daily_limit, True,
                          "You're on track. No rescue needed.")

    # Non-essential spending per category; unusual one-time purchases can't be "cut".
    by_category: dict[str, float] = defaultdict(float)
    for t in in_window(transactions, today, 30):
        if is_expense(t) and not is_essential(t) and not t.is_anomaly:
            by_category[t.category.name if t.category else "Uncategorized"] += float(t.amount)

    span = max(history_days(transactions, today, 30), 7)
    steps, remaining = [], shortfall
    for name, spent in sorted(by_category.items(), key=lambda kv: kv[1], reverse=True):
        if remaining <= 0:
            break
        expected_until_salary = spent / span * days
        cut = round(min(expected_until_salary * MAX_CUT_SHARE, remaining), 2)
        if cut <= 0:
            continue
        steps.append(RescueStep(name, round(spent, 2), cut,
                                f"Cut {name} by {cut:.0f} until salary (about {cut / days:.0f} per day)."))
        remaining = round(remaining - cut, 2)

    covered = remaining <= 0
    summary = ("Follow these cuts to keep your emergency reserve safe." if covered else
               f"Cuts alone leave you {remaining:.0f} short. Delay a bill or add income.")
    return RescuePlan(True, shortfall, projected, daily_limit, covered, summary, steps)