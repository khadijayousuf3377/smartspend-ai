"""Predicts spending until the next salary from the user's own history."""
import math
from dataclasses import dataclass
from datetime import date, timedelta

import numpy as np

from app.ai.finance_common import (
    balance_of, daily_series, days_to_salary, history_days, is_essential, is_expense, reserve_of, total,
)

LOOKBACK_DAYS = 90


@dataclass
class DayForecast:
    date: date
    amount: float


@dataclass
class ForecastResult:
    horizon_days: int
    method: str
    predicted_spend: float
    low: float
    high: float
    current_balance: float
    projected_balance: float
    below_reserve: bool
    daily: list[DayForecast]


def calculate(profile, transactions, today, horizon: int | None = None) -> ForecastResult:
    days = horizon or days_to_salary(profile, today)
    hist = history_days(transactions, today, LOOKBACK_DAYS)
    span = max(hist, 7)
    start = today - timedelta(days=span - 1)
    # Unusual one-time purchases are not treated as normal spending.
    normal = [t for t in transactions
              if is_expense(t) and not t.is_anomaly and start <= t.tx_date <= today]

    # Bills are spread over at least a month; other spending is daily.
    bills_per_day = total([t for t in normal if is_essential(t)]) / max(hist, 30)
    series = np.array(daily_series([t for t in normal if not is_essential(t)], today, span))

    method = "weekday_average" if hist >= 14 else "simple_average"
    daily = []
    for d in range(1, days + 1):
        day = today + timedelta(days=d)
        if method == "weekday_average":
            same = [float(a) for i, a in enumerate(series)
                    if (start + timedelta(days=i)).weekday() == day.weekday()]
            amount = float(np.mean(same))
        else:
            amount = float(series.mean())
        daily.append(DayForecast(day, round(amount + bills_per_day, 2)))

    predicted = round(sum(f.amount for f in daily), 2)
    margin = 1.28 * float(series.std()) * math.sqrt(days)
    balance = balance_of(profile)
    projected = round(balance - predicted, 2)
    return ForecastResult(
        horizon_days=days, method=method, predicted_spend=predicted,
        low=round(max(0.0, predicted - margin), 2), high=round(predicted + margin, 2),
        current_balance=round(balance, 2), projected_balance=projected,
        below_reserve=projected < reserve_of(profile), daily=daily,
    )