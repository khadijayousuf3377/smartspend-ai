"""Shared helpers used by all 5 finance AI engines (health score, safe-to-spend,
rescue plan, anomaly detection, forecasting)."""
from collections import defaultdict
from datetime import date, timedelta

# Category tiers that count as "must pay" spending.
# In SmartSpend, Bills and Education are PROTECTED; everything else is FLEXIBLE.
ESSENTIAL_TIERS = {"PROTECTED"}

DEFAULT_DAYS_TO_SALARY = 30


def is_expense(tx) -> bool:
    return tx.tx_type == "EXPENSE"


def is_essential(tx) -> bool:
    """True when the expense's category tier is essential. Uncategorized = not essential."""
    return tx.category is not None and tx.category.default_tier.upper() in ESSENTIAL_TIERS


def total(txs) -> float:
    """Sum of amounts, as a float rounded to 2 decimals."""
    return round(sum(float(t.amount) for t in txs), 2)


def in_window(txs, today: date, days: int) -> list:
    """Transactions from the last `days` days (today included)."""
    start = today - timedelta(days=days - 1)
    return [t for t in txs if start <= t.tx_date <= today]


def history_days(txs, today: date, max_days: int) -> int:
    """How many days of history the user really has (1..max_days).
    A new user with 10 days of data must be averaged over 10 days, not 90."""
    if not txs:
        return 1
    first = min(t.tx_date for t in txs)
    return max(1, min(max_days, (today - first).days + 1))


def daily_series(expenses, today: date, days: int) -> list[float]:
    """Total spend per day for the last `days` days. Days with no spending are 0."""
    start = today - timedelta(days=days - 1)
    buckets: dict[date, float] = defaultdict(float)
    for t in expenses:
        if start <= t.tx_date <= today:
            buckets[t.tx_date] += float(t.amount)
    return [buckets[start + timedelta(days=i)] for i in range(days)]


def days_to_salary(profile, today: date) -> int:
    """Days until next salary. Falls back to 30 when no future salary date is set."""
    if profile and profile.next_salary_date and profile.next_salary_date > today:
        return (profile.next_salary_date - today).days
    return DEFAULT_DAYS_TO_SALARY


def balance_of(profile) -> float:
    return float(profile.current_balance) if profile else 0.0


def reserve_of(profile) -> float:
    return float(profile.emergency_reserve) if profile else 0.0