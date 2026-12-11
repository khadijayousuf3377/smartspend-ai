"""Financial Health Score engine: 0-100, made of 4 factors worth 25 points each."""
from dataclasses import dataclass

import numpy as np

from app.ai.finance_common import (
    balance_of, daily_series, history_days, in_window, is_essential, is_expense, total,
)

LOOKBACK_DAYS = 90


@dataclass
class Factor:
    name: str
    points: float  # 0..25
    value: float
    tip: str


@dataclass
class HealthScoreResult:
    score: int
    grade: str
    factors: list[Factor]


def _scale(value: float, worst: float, best: float) -> float:
    """Map value to 0..1, where `worst` gives 0 and `best` gives 1 (works in both directions)."""
    ratio = (value - worst) / (best - worst)
    return max(0.0, min(1.0, ratio))


def calculate(profile, transactions, today) -> HealthScoreResult:
    expenses = [t for t in transactions if is_expense(t)]
    last30 = in_window(transactions, today, 30)
    spend30 = total([t for t in last30 if is_expense(t)])
    income30 = total([t for t in last30 if not is_expense(t)])
    if income30 == 0 and profile:
        income30 = float(profile.monthly_income)

    # 1. Savings rate: saving 20% or more of income = full points.
    savings_rate = (income30 - spend30) / income30 if income30 > 0 else -1.0
    f1 = Factor("Savings rate", 25 * _scale(savings_rate, 0.0, 0.20), round(savings_rate, 3),
                "Aim to save at least 20% of your income.")

    # 2. Buffer: how many months of spending your balance covers. 3+ months = full points.
    hist = history_days(transactions, today, LOOKBACK_DAYS)
    monthly_spend = total(in_window(expenses, today, hist)) / hist * 30
    buffer_months = balance_of(profile) / monthly_spend if monthly_spend > 0 else 3.0
    f2 = Factor("Emergency buffer", 25 * _scale(buffer_months, 0.0, 3.0), round(buffer_months, 2),
                "Build a balance that covers 3 months of spending.")

    # 3. Stability: how much weekly spending jumps around (coefficient of variation).
    weeks = min(12, hist // 7)
    if weeks >= 2:
        series = daily_series(expenses, today, weeks * 7)
        weekly = [sum(series[i * 7:(i + 1) * 7]) for i in range(weeks)]
        mean = float(np.mean(weekly))
        cv = float(np.std(weekly)) / mean if mean > 0 else 0.0
        f3 = Factor("Spending stability", 25 * _scale(cv, 1.0, 0.3), round(cv, 3),
                    "Spread big purchases out instead of spending in bursts.")
    else:
        f3 = Factor("Spending stability", 12.5, 0.0, "Need 2+ weeks of history for this factor.")

    # 4. Wants vs needs: non-essential share of spending. 30% or less = full points.
    exp30 = [t for t in last30 if is_expense(t)]
    exp30_total = total(exp30)
    wants_share = 1 - total([t for t in exp30 if is_essential(t)]) / exp30_total if exp30_total > 0 else 0.0
    f4 = Factor("Wants vs needs", 25 * _scale(wants_share, 0.7, 0.3), round(wants_share, 3),
                "Keep non-essential spending under 30% of what you spend.")

    factors = [f1, f2, f3, f4]
    for f in factors:
        f.points = round(f.points, 1)
    score = round(sum(f.points for f in factors))
    grade = "Excellent" if score >= 80 else "Good" if score >= 60 else "Fair" if score >= 40 else "Poor"
    return HealthScoreResult(score=score, grade=grade, factors=factors)