import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'add_transaction_screen.dart';
import 'profile_screen.dart';

/// Live dashboard: balance, this month's totals, days to salary, latest transactions,
/// plus the AI insights: Safe-to-Spend, Health Score, Forecast and unusual-transaction flags.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.onSimulate, required this.onChanged, required this.refreshTick});

  final VoidCallback onSimulate;
  final VoidCallback onChanged; // tells the shell that data changed (other tabs reload)
  final int refreshTick;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  WalletSummary? _summary;
  List<TxItem> _recent = [];
  SafeToSpendInfo? _sts;
  HealthScore? _health;
  ForecastInfo? _forecast;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(DashboardScreen old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) _load();
  }

  Future<void> _load() async {
    final api = context.read<Session>().api;
    try {
      // 1. Re-check recent expenses for unusual spending (updates is_anomaly in the DB).
      try {
        await api.post('/insights/anomalies/scan', {});
      } on ApiException {
        // Not critical: the dashboard still loads without fresh anomaly flags.
      }
      // 2. Load wallet data and AI insights at the same time.
      final results = await Future.wait([
        api.get('/wallet/summary'),
        api.get('/transactions', query: {'page_size': '3'}),
        api.get('/insights/safe-to-spend'),
        api.get('/insights/health-score'),
        api.get('/insights/forecast'),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = WalletSummary.fromJson(results[0] as Map<String, dynamic>);
        _recent = ((results[1] as Map)['items'] as List)
            .map((e) => TxItem.fromJson(e as Map<String, dynamic>))
            .toList();
        _sts = SafeToSpendInfo.fromJson(results[2] as Map<String, dynamic>);
        _health = HealthScore.fromJson(results[3] as Map<String, dynamic>);
        _forecast = ForecastInfo.fromJson(results[4] as Map<String, dynamic>);
        _error = null;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _add(bool income) async {
    final saved = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => AddTransactionScreen(income: income)));
    if (saved == true) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<Session>().user;
    final s = _summary;
    final hour = DateTime.now().hour;
    final greeting = hour < 12 ? 'Good morning,' : (hour < 17 ? 'Good afternoon,' : 'Good evening,');

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Row(
              children: [
                InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () async {
                    final changed = await Navigator.of(context)
                        .push<bool>(MaterialPageRoute(builder: (_) => const ProfileScreen()));
                    if (changed == true) widget.onChanged();
                  },
                  child: CircleAvatar(
                    radius: 22,
                    backgroundColor: AppColors.primarySoft,
                    child: Text(user?.initials ?? '?',
                        style: const TextStyle(color: AppColors.primaryDark, fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(greeting, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
                      Text(user?.fullName.split(' ').first ?? '',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_error != null)
              AppCard(
                color: const Color(0xFFFEF2F2),
                child: Row(children: [
                  const Icon(Icons.cloud_off, color: AppColors.red),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_error!)),
                  TextButton(onPressed: _load, child: const Text('Retry')),
                ]),
              ),
            if (_loading && s == null)
              const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
            if (s != null) ...[
              AppCard(
                color: AppColors.dark,
                radius: 22,
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Wallet balance', style: TextStyle(fontSize: 13, color: AppColors.onDarkMuted)),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(formatMoney(s.balance), style: AppTheme.heading(34, color: Colors.white)),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: _DarkTile(
                            label: 'Safe-to-Spend',
                            value: _sts == null ? '—' : formatAmount(_sts!.safeToSpend),
                            sub: _sts == null ? null : '${formatAmount(_sts!.safePerDay)} / day',
                            valueColor: AppColors.accent,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _DarkTile(
                            label: 'Next salary',
                            value: s.daysToSalary == null
                                ? 'Not set'
                                : s.daysToSalary == 0
                                    ? 'Today'
                                    : 'in ${s.daysToSalary} day${s.daysToSalary == 1 ? '' : 's'}',
                            valueColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: _MonthTile(label: 'In this month', value: formatMoney(s.monthIncome), color: const Color(0xFF15803D))),
                  const SizedBox(width: 10),
                  Expanded(child: _MonthTile(label: 'Out this month', value: formatMoney(s.monthExpense), color: AppColors.text)),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: _QuickAction(icon: Icons.add, label: 'Add income', onTap: () => _add(true))),
                const SizedBox(width: 10),
                Expanded(child: _QuickAction(icon: Icons.add, label: 'Add expense', onTap: () => _add(false))),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickAction(
                      icon: Icons.task_alt, label: 'Can I buy it?', primary: true, onTap: widget.onSimulate),
                ),
              ],
            ),
            if (_health != null) ...[
              const SizedBox(height: 14),
              _HealthCard(health: _health!, income: s?.monthIncome ?? '0', spent: s?.monthExpense ?? '0'),
            ],
            if (_forecast != null) ...[
              const SizedBox(height: 14),
              _ForecastCard(forecast: _forecast!),
            ],
            const SizedBox(height: 14),
            AppCard(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Latest activity', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  if (_recent.isEmpty && !_loading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
                      child: Text('No transactions yet. Add your income first.',
                          style: TextStyle(color: AppColors.muted)),
                    ),
                  for (final t in _recent)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: InitialAvatar(t.isIncome ? '+' : (t.category?.name ?? 'O')[0],
                          fg: CategoryStyle.of(t.isIncome ? 'Income' : t.category?.name ?? 'Other').fg,
                          bg: CategoryStyle.of(t.isIncome ? 'Income' : t.category?.name ?? 'Other').bg),
                      title: Text(t.merchant, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: t.isAnomaly
                          ? Text('${t.category?.name ?? ''} · Unusual spending',
                              style: const TextStyle(color: AppColors.red, fontWeight: FontWeight.w600))
                          : Text(t.isIncome ? 'Income' : t.category?.name ?? ''),
                      trailing: Text(formatMoney(t.amount, withSign: true, negative: !t.isIncome),
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: t.isIncome ? const Color(0xFF15803D) : AppColors.text)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HealthCard extends StatelessWidget {
  const _HealthCard({required this.health, required this.income, required this.spent});
  final HealthScore health;
  final String income;
  final String spent;

  Color get _color => health.score >= 80
      ? AppColors.green
      : health.score >= 60
          ? AppColors.primary
          : health.score >= 40
              ? const Color(0xFFCA8A04)
              : AppColors.red;

  @override
  Widget build(BuildContext context) {
    // Show the tip of the weakest factor: the one thing that would help most.
    final weakest = health.factors.reduce((a, b) => a.points <= b.points ? a : b);
    final inc = double.tryParse(income.toString()) ?? 0;
    final out = double.tryParse(spent.toString()) ?? 0;
    final saved = inc > 0 ? ((inc - out) / inc * 100).round() : 0;
    return AppCard(
      child: Row(
        children: [
          SizedBox(
            width: 84,
            height: 56,
            child: CustomPaint(
              painter: _GaugePainter(health.score / 100, _color),
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Text('${health.score}', style: AppTheme.heading(22, color: AppColors.text)),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Spending Health Score',
                    style: TextStyle(fontSize: 13, color: AppColors.muted)),
                Text(health.grade,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _color)),
                const SizedBox(height: 2),
                Text(weakest.tip, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                const SizedBox(height: 4),
                Text('Saving $saved% of income this month · ${formatMoney(spent)} spent',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _color)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(this.value, this.color);
  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(6, 6, size.width - 12, (size.height - 6) * 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..color = Colors.black12;
    canvas.drawArc(rect, 3.14159, 3.14159, false, base);
    final fill = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(rect, 3.14159, 3.14159 * value.clamp(0.0, 1.0), false, fill);
  }

  @override
  bool shouldRepaint(_GaugePainter old) => old.value != value || old.color != color;
}

class _ForecastCard extends StatelessWidget {
  const _ForecastCard({required this.forecast});
  final ForecastInfo forecast;

  @override
  Widget build(BuildContext context) {
    final f = forecast;
    return AppCard(
      child: Row(
        children: [
          Icon(f.belowReserve ? Icons.warning_amber_rounded : Icons.trending_up,
              color: f.belowReserve ? AppColors.red : AppColors.primary, size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Next ${f.horizonDays} days forecast',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text('Expected spend: ${formatAmount(f.predictedSpend)}',
                    style: const TextStyle(fontSize: 13)),
                Text('Likely range: ${formatAmount(f.low)} – ${formatAmount(f.high)}',
                    style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                Text(
                  f.projectedBalance < 0
                      ? 'Warning: you may run out of money, short by ${formatAmount(f.projectedBalance.abs())}.'
                      : f.belowReserve
                          ? 'Warning: only ${formatAmount(f.projectedBalance)} may be left, below your reserve.'
                          : 'Balance at salary day: about ${formatAmount(f.projectedBalance)}.',
                  style: TextStyle(fontSize: 12, color: f.belowReserve ? AppColors.red : AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DarkTile extends StatelessWidget {
  const _DarkTile({required this.label, required this.value, required this.valueColor, this.sub});
  final String label;
  final String value;
  final String? sub;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: AppColors.darkCard, borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: AppColors.onDarkMuted)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: valueColor)),
          ),
          if (sub != null) Text(sub!, style: const TextStyle(fontSize: 11, color: AppColors.onDarkMuted)),
        ],
      ),
    );
  }
}

class _MonthTile extends StatelessWidget {
  const _MonthTile({required this.label, required this.value, required this.color});
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color)),
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.onTap, this.primary = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final fg = primary ? Colors.white : AppColors.text;
    return Material(
      color: primary ? AppColors.primary : Colors.white,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Column(
            children: [
              Icon(icon, color: primary ? Colors.white : AppColors.primary),
              const SizedBox(height: 6),
              Text(label,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}