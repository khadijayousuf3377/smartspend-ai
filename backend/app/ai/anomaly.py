"""Unusual-transaction detection.

Two layers:
1. Rule (always): robust z-score of the amount vs the user's usual amount in that category.
2. ML (30+ past expenses): scikit-learn IsolationForest on [log(amount), weekday].
"""
import math
from dataclasses import dataclass

import numpy as np
from sklearn.ensemble import IsolationForest

from app.ai.finance_common import is_expense

MIN_HISTORY = 5       # fewer past expenses than this → can't judge
ML_MIN_HISTORY = 30   # enough data to train IsolationForest
Z_LIMIT = 3.5         # standard cut-off for robust z-scores


@dataclass
class AnomalyResult:
    is_anomaly: bool
    score: float
    method: str
    reason: str


def _features(amount: float, tx_date) -> list[float]:
    return [math.log1p(amount), tx_date.weekday()]


def check(history, amount: float, category_id: int | None, tx_date) -> AnomalyResult:
    expenses = [t for t in history if is_expense(t)]
    same_cat = [float(t.amount) for t in expenses if t.category_id == category_id]
    base = same_cat if len(same_cat) >= MIN_HISTORY else [float(t.amount) for t in expenses]
    if len(base) < MIN_HISTORY:
        return AnomalyResult(False, 0.0, "none", "Not enough history yet.")

    # Robust z-score uses median + MAD, so one old outlier can't hide a new one.
    arr = np.array(base)
    median = float(np.median(arr))
    mad = float(np.median(np.abs(arr - median))) or max(median * 0.1, 1.0)
    z = 0.6745 * (amount - median) / mad
    rule_flag = z > Z_LIMIT

    if len(expenses) >= ML_MIN_HISTORY:
        X = np.array([_features(float(t.amount), t.tx_date) for t in expenses])
        model = IsolationForest(n_estimators=100, contamination="auto", random_state=42).fit(X)
        x = [_features(amount, tx_date)]
        ml_flag = model.predict(x)[0] == -1
        score = float(-model.score_samples(x)[0])  # higher = more unusual
        flag = rule_flag or (ml_flag and amount > median)  # only flag unusually HIGH spending
        method = "isolation_forest+rule"
    else:
        flag, score, method = rule_flag, z, "rule"

    reason = (f"{amount:.0f} is about {amount / median:.1f}x your usual {median:.0f}." if flag and median > 0
              else "Looks normal.")
    return AnomalyResult(bool(flag), round(score, 4), method, reason)
