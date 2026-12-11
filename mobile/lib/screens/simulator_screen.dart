import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// Pre-Purchase Simulator ("Can I buy it?") + Rescue Plan, powered by the backend AI:
///   POST /insights/safe-to-spend/simulate   → SAFE / CAUTION / UNSAFE verdict
///   GET  /insights/rescue-plan?planned_purchase=X → cuts to protect the emergency reserve
class SimulatorScreen extends StatefulWidget {
  const SimulatorScreen({super.key});

  @override
  State<SimulatorScreen> createState() => _SimulatorScreenState();
}

class _SimulatorScreenState extends State<SimulatorScreen> {
  final _item = TextEditingController();
  final _amount = TextEditingController();

  SimulationResult? _result;
  RescuePlan? _plan;
  String? _error;
  bool _loading = false;
  String? _planStatus; // null | 'accepted' | 'declined'

  @override
  void dispose() {
    _item.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    FocusScope.of(context).unfocus();
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _error = 'Enter an amount greater than 0.');
      return;
    }
    final api = context.read<Session>().api;
    final amountText = amount.toStringAsFixed(2);
    setState(() {
      _loading = true;
      _error = null;
      _plan = null;
      _planStatus = null;
    });
    try {
      final sim = SimulationResult.fromJson(
          await api.post('/insights/safe-to-spend/simulate', {'amount': amountText}) as Map<String, dynamic>);
      RescuePlan? plan;
      if (sim.verdict != 'SAFE') {
        plan = RescuePlan.fromJson(await api.get('/insights/rescue-plan',
            query: {'planned_purchase': amountText}) as Map<String, dynamic>);
      }
      if (!mounted) return;
      setState(() {
        _result = sim;
        _plan = plan;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _resolvePlan(String status) {
    setState(() => _planStatus = status);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(status == 'accepted'
          ? 'Rescue Plan accepted. Stick to the daily limit until salary.'
          : 'Rescue Plan declined.'),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Text('Can I buy it?', style: AppTheme.heading(26)),
          const SizedBox(height: 12),
          AppCard(
            radius: 18,
            child: Column(
              children: [
                TextField(
                  controller: _item,
                  decoration: const InputDecoration(labelText: 'What do you want to buy?'),
                  textInputAction: TextInputAction.next,
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _amount,
                  decoration: const InputDecoration(labelText: 'Price (Rs)'),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onSubmitted: (_) => _check(),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: _loading ? null : _check,
                    child: _loading
                        ? const SizedBox(
                            width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('Check'),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: AppColors.red)),
          ],
          if (r != null) ...[
            const SizedBox(height: 12),
            _DecisionCard(
              result: r,
              item: _item.text.trim().isEmpty ? 'This purchase' : _item.text.trim(),
            ),
          ],
          if (_plan != null) ...[
            const SizedBox(height: 12),
            _RescuePlanCard(plan: _plan!, status: _planStatus, onResolve: _resolvePlan),
          ],
        ],
      ),
    );
  }
}

class _DecisionCard extends StatelessWidget {
  const _DecisionCard({required this.result, required this.item});

  final SimulationResult result;
  final String item;

  @override
  Widget build(BuildContext context) {
    // Map the backend verdict to colours, icon and title.
    final (Color fg, Color bg, Color border, Color badge, IconData icon, String title) =
        switch (result.verdict) {
      'SAFE' => (const Color(0xFF166534), const Color(0xFFF0FDF4), const Color(0xFFBBF7D0),
          AppColors.green, Icons.check, 'Green light: safe to buy'),
      'CAUTION' => (const Color(0xFF854D0E), const Color(0xFFFEFCE8), const Color(0xFFFDE68A),
          const Color(0xFFCA8A04), Icons.priority_high, 'Yellow: affordable, but careful'),
      _ => (const Color(0xFF991B1B), const Color(0xFFFEF2F2), const Color(0xFFFECACA),
          AppColors.red, Icons.close, 'Red light: not safe right now'),
    };

    return AppCard(
      radius: 18,
      color: bg,
      border: Border.all(color: border),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(radius: 15, backgroundColor: badge, child: Icon(icon, size: 18, color: Colors.white)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: fg)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('$item: ${result.message}', style: TextStyle(fontSize: 13, height: 1.45, color: fg)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: _InfoBox(label: 'Balance after', value: formatAmount(result.balanceAfter))),
              const SizedBox(width: 8),
              Expanded(
                  child: _InfoBox(
                      label: 'Safe per day after', value: formatAmount(result.safePerDayAfter), color: badge)),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoBox extends StatelessWidget {
  const _InfoBox({required this.label, required this.value, this.color = AppColors.text});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: AppColors.muted)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color)),
          ),
        ],
      ),
    );
  }
}

class _RescuePlanCard extends StatelessWidget {
  const _RescuePlanCard({required this.plan, required this.status, required this.onResolve});

  final RescuePlan plan;
  final String? status;
  final void Function(String) onResolve;

  @override
  Widget build(BuildContext context) {
    if (!plan.needsRescue) {
      return AppCard(
        child: Text('No rescue needed: your emergency reserve stays safe. '
            'Daily limit until salary: ${formatAmount(plan.dailyLimit)}.'),
      );
    }
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('SmartSpend Rescue Plan', style: AppTheme.heading(18)),
          const SizedBox(height: 4),
          Text('Cover the ${formatAmount(plan.shortfall)} gap by trimming flexible spending, largest first.',
              style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          const SizedBox(height: 12),
          for (final s in plan.steps)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.category, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        Text('${formatAmount(s.spentLast30)} spent in last 30 days',
                            style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                      ],
                    ),
                  ),
                  Text('−${formatAmount(s.cut)}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.warning)),
                ],
              ),
            ),
          Text(plan.summary, style: const TextStyle(fontSize: 13)),
          const SizedBox(height: 8),
          Text('Daily limit until salary: ${formatAmount(plan.dailyLimit)}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: const Color(0xFFECFDF5), borderRadius: BorderRadius.circular(12)),
            child: const Row(
              children: [
                Icon(Icons.shield_outlined, size: 18, color: Color(0xFF15803D)),
                SizedBox(width: 8),
                Expanded(
                  child: Text('Untouched: Bills, Education and your emergency reserve.',
                      style: TextStyle(fontSize: 12, color: Color(0xFF14532D))),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (status == null)
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: OutlinedButton(onPressed: () => onResolve('declined'), child: const Text('Decline')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton(onPressed: () => onResolve('accepted'), child: const Text('Accept plan')),
                  ),
                ),
              ],
            )
          else
            Text(status == 'accepted' ? 'Plan accepted' : 'Plan declined',
                style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.primary)),
        ],
      ),
    );
  }
}
