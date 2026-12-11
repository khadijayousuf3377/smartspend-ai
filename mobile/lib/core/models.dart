import 'dart:math';

class AppUser {
  AppUser({required this.id, required this.fullName, required this.email, required this.role,
      required this.profileComplete});

  final String id;
  final String fullName;
  final String email;
  final String role;
  final bool profileComplete;

  String get initials {
    final parts = fullName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['user_id'] as String,
        fullName: j['full_name'] as String,
        email: j['email'] as String,
        role: j['role'] as String,
        profileComplete: j['profile_complete'] as bool? ?? false,
      );
}

class CategoryInfo {
  CategoryInfo(this.id, this.name);
  final int id;
  final String name;

  factory CategoryInfo.fromJson(Map<String, dynamic> j) =>
      CategoryInfo(j['category_id'] as int, j['name'] as String);
}

class TxItem {
  TxItem.fromJson(Map<String, dynamic> j)
      : id = j['transaction_id'] as String,
        type = j['tx_type'] as String,
        merchant = j['merchant'] as String,
        amount = j['amount'].toString(),
        date = DateTime.parse(j['tx_date'] as String),
        category = j['category'] == null ? null : CategoryInfo.fromJson(j['category'] as Map<String, dynamic>),
        source = j['category_source'] as String?,
        confidence = (j['ai_confidence'] as num?)?.toDouble(),
        needsConfirmation = j['needs_confirmation'] as bool? ?? false,
        isAnomaly = j['is_anomaly'] as bool? ?? false;

  final String id;
  final String type; // INCOME | EXPENSE
  final String merchant;
  final String amount; // decimal string from the API, e.g. "1450.00" (never parsed to double for maths)
  final DateTime date;
  final CategoryInfo? category;
  final String? source; // USER | AI | AI_FALLBACK
  final double? confidence;
  final bool needsConfirmation;
  final bool isAnomaly;

  bool get isIncome => type == 'INCOME';
}

class WalletSummary {
  WalletSummary.fromJson(Map<String, dynamic> j)
      : balance = j['current_balance'].toString(),
        monthIncome = j['month_income'].toString(),
        monthExpense = j['month_expense'].toString(),
        daysToSalary = j['days_to_salary'] as int?,
        safeToSpend = j['safe_to_spend']?.toString();

  final String balance;
  final String monthIncome;
  final String monthExpense;
  final int? daysToSalary;
  final String? safeToSpend;
}

// ---------------- AI insights (/insights/...) ----------------

/// Reads a JSON number as double (the insights API sends plain numbers).
double _d(dynamic v) => (v as num?)?.toDouble() ?? 0;

/// 1234.5 → "Rs 1,234.50"
String formatAmount(num v) => formatMoney(v.toStringAsFixed(2));

class HealthFactor {
  HealthFactor.fromJson(Map<String, dynamic> j)
      : name = j['name'] as String,
        points = _d(j['points']),
        tip = j['tip'] as String;

  final String name;
  final double points; // 0..25
  final String tip;
}

class HealthScore {
  HealthScore.fromJson(Map<String, dynamic> j)
      : score = (j['score'] as num).toInt(),
        grade = j['grade'] as String,
        factors = (j['factors'] as List).map((e) => HealthFactor.fromJson(e as Map<String, dynamic>)).toList();

  final int score; // 0..100
  final String grade; // Excellent | Good | Fair | Poor
  final List<HealthFactor> factors;
}

class SafeToSpendInfo {
  SafeToSpendInfo.fromJson(Map<String, dynamic> j)
      : safeToSpend = _d(j['safe_to_spend']),
        safePerDay = _d(j['safe_per_day']),
        daysToSalary = (j['days_to_salary'] as num).toInt(),
        reservedForEssentials = _d(j['reserved_for_essentials']);

  final double safeToSpend;
  final double safePerDay;
  final int daysToSalary;
  final double reservedForEssentials;
}

class SimulationResult {
  SimulationResult.fromJson(Map<String, dynamic> j)
      : verdict = j['verdict'] as String,
        balanceAfter = _d(j['balance_after']),
        safeAfter = _d(j['safe_to_spend_after']),
        safePerDayAfter = _d(j['safe_per_day_after']),
        message = j['message'] as String;

  final String verdict; // SAFE | CAUTION | UNSAFE
  final double balanceAfter;
  final double safeAfter;
  final double safePerDayAfter;
  final String message;
}

class RescueStep {
  RescueStep.fromJson(Map<String, dynamic> j)
      : category = j['category'] as String,
        spentLast30 = _d(j['spent_last_30_days']),
        cut = _d(j['suggested_cut']),
        message = j['message'] as String;

  final String category;
  final double spentLast30;
  final double cut;
  final String message;
}

class RescuePlan {
  RescuePlan.fromJson(Map<String, dynamic> j)
      : needsRescue = j['needs_rescue'] as bool,
        shortfall = _d(j['shortfall']),
        dailyLimit = _d(j['daily_limit']),
        covered = j['covered'] as bool,
        summary = j['summary'] as String,
        steps = (j['steps'] as List).map((e) => RescueStep.fromJson(e as Map<String, dynamic>)).toList();

  final bool needsRescue;
  final double shortfall;
  final double dailyLimit;
  final bool covered;
  final String summary;
  final List<RescueStep> steps;
}

class ForecastInfo {
  ForecastInfo.fromJson(Map<String, dynamic> j)
      : horizonDays = (j['horizon_days'] as num).toInt(),
        predictedSpend = _d(j['predicted_spend']),
        low = _d(j['low']),
        high = _d(j['high']),
        projectedBalance = _d(j['projected_balance']),
        belowReserve = j['below_reserve'] as bool;

  final int horizonDays;
  final double predictedSpend;
  final double low;
  final double high;
  final double projectedBalance;
  final bool belowReserve;
}

/// Random UUID v4 used as client_ref: one per form, so a double tap or a retry can never
/// create the same transaction twice (backend answers 409).
String newClientRef() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// "48250.00" → "Rs 48,250.00"
String formatMoney(String amount, {bool withSign = false, bool negative = false}) {
  final parts = amount.split('.');
  final whole = parts[0].replaceAll('-', '');
  final out = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) out.write(',');
    out.write(whole[i]);
  }
  final cents = parts.length > 1 ? '.${parts[1].padRight(2, '0')}' : '';
  final sign = withSign ? (negative ? '−' : '+') : '';
  return '${sign}Rs $out$cents';
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
