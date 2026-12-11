import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/models.dart';
import '../core/session.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'add_transaction_screen.dart';
import 'category_sheet.dart';

/// Live history (FR-06) with server-side search and filters, AI tags and override (FR-09).
class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key, required this.onChanged, required this.refreshTick});

  final VoidCallback onChanged;
  final int refreshTick;

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  static const _pageSize = 20;
  final List<TxItem> _items = [];
  List<CategoryInfo> _categories = [];
  String _query = '';
  String _filter = 'All'; // All | Income | Expense
  int _page = 1;
  int _total = 0;
  bool _loading = true;
  String? _error;
  Timer? _debounce;
  int _request = 0; // ignores answers to outdated searches

  @override
  void initState() {
    super.initState();
    _loadCategories();
    _reload();
  }

  @override
  void didUpdateWidget(TransactionsScreen old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) _reload();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final list = await context.read<Session>().api.get('/categories') as List;
      if (mounted) {
        setState(() => _categories = list.map((e) => CategoryInfo.fromJson(e as Map<String, dynamic>)).toList());
      }
    } on ApiException catch (_) {}
  }

  Future<void> _reload() async {
    _page = 1;
    _items.clear();
    await _fetch();
  }

  Future<void> _fetch() async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    final query = <String, String>{'page': '$_page', 'page_size': '$_pageSize'};
    if (_query.trim().isNotEmpty) query['q'] = _query.trim();
    if (_filter != 'All') query['tx_type'] = _filter.toUpperCase();
    try {
      final res = await context.read<Session>().api.get('/transactions', query: query) as Map<String, dynamic>;
      if (!mounted || request != _request) return;
      setState(() {
        _items.addAll((res['items'] as List).map((e) => TxItem.fromJson(e as Map<String, dynamic>)));
        _total = res['total'] as int;
      });
    } on ApiException catch (e) {
      if (mounted && request == _request) setState(() => _error = e.message);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _override(TxItem tx) async {
    final chosen = await showCategorySheet(context, _categories, tx.category?.id, tx.merchant);
    if (chosen == null || !mounted) return;
    try {
      await context.read<Session>().api.patch('/transactions/${tx.id}/category', {'category_id': chosen});
      widget.onChanged();
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _delete(TxItem tx) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this expense?'),
        content: Text('${tx.merchant} (${formatMoney(tx.amount)}) will be removed and the amount returned to your balance.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete', style: TextStyle(color: AppColors.red))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<Session>().api.post('/transactions/${tx.id}/delete', {});
      widget.onChanged(); // every tab reloads, so the AI insights update too
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _add() async {
    final income = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.add), title: const Text('Add income'), onTap: () => Navigator.pop(ctx, true)),
          ListTile(leading: const Icon(Icons.remove), title: const Text('Add expense'), onTap: () => Navigator.pop(ctx, false)),
        ]),
      ),
    );
    if (income == null || !mounted) return;
    final saved = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => AddTransactionScreen(income: income)));
    if (saved == true) widget.onChanged();
  }

  String _dayLabel(DateTime d) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(DateTime(d.year, d.month, d.day)).inDays;
    if (diff == 0) return 'TODAY';
    if (diff == 1) return 'YESTERDAY';
    return isoDate(d);
  }

  @override
  Widget build(BuildContext context) {
    // group consecutive items by day (list is already sorted newest first)
    final groups = <String, List<TxItem>>{};
    for (final t in _items) {
      groups.putIfAbsent(_dayLabel(t.date), () => []).add(t);
    }

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: _reload,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          children: [
            Row(
              children: [
                Expanded(child: Text('Transactions', style: AppTheme.heading(26))),
                IconButton.filled(tooltip: 'Add transaction', onPressed: _add, icon: const Icon(Icons.add)),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              onChanged: (v) {
                _query = v;
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), _reload);
              },
              decoration: InputDecoration(
                hintText: 'Search merchant',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                contentPadding: EdgeInsets.zero,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: AppColors.border)),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final f in ['All', 'Income', 'Expense'])
                  ChoiceChip(
                    label: Text(f),
                    selected: _filter == f,
                    onSelected: (_) {
                      setState(() => _filter = f);
                      _reload();
                    },
                  ),
              ],
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Row(children: [
                  Expanded(child: Text(_error!, style: const TextStyle(color: AppColors.red))),
                  TextButton(onPressed: _reload, child: const Text('Retry')),
                ]),
              ),
            if (!_loading && _error == null && _items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Text(
                    _query.isEmpty && _filter == 'All'
                        ? 'No transactions yet. Tap + to add one.'
                        : 'No transactions match your search.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.muted, fontSize: 15)),
              ),
            for (final entry in groups.entries) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 14, 0, 8),
                child: Text(entry.key,
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.5, color: AppColors.muted)),
              ),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                radius: 18,
                child: Column(
                  children: [
                    for (final (i, tx) in entry.value.indexed) ...[
                      if (i > 0) const Divider(height: 1, color: AppColors.divider),
                      _TxRow(tx: tx, onTagTap: () => _override(tx), onDelete: () => _delete(tx)),
                    ],
                  ],
                ),
              ),
            ],
            if (_loading)
              const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            if (!_loading && _items.length < _total)
              TextButton(
                onPressed: () {
                  _page++;
                  _fetch();
                },
                child: Text('Load more (${_total - _items.length} left)'),
              ),
            if (_items.isNotEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text('Tap a category tag to correct it',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.muted)),
              ),
          ],
        ),
      ),
    );
  }
}

class _TxRow extends StatelessWidget {
  const _TxRow({required this.tx, required this.onTagTap, required this.onDelete});
  final TxItem tx;
  final VoidCallback onTagTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final catName = tx.isIncome ? 'Income' : (tx.category?.name ?? 'Other');
    final style = CategoryStyle.of(catName);
    final pct = ((tx.confidence ?? 0) * 100).round();
    final tags = <Widget>[
      if (tx.isIncome)
        const Text('Income', style: TextStyle(fontSize: 12, color: AppColors.muted))
      else if (tx.needsConfirmation)
        TagChip('Other · Confirm category', fg: const Color(0xFF374151), bg: const Color(0xFFE5E7EB), onTap: onTagTap)
      else if (tx.source == 'AI')
        TagChip('AI · $catName $pct%', fg: AppColors.primaryDark, bg: AppColors.primarySoft, onTap: onTagTap)
      else
        TagChip('You set · $catName', fg: const Color(0xFF1E3A8A), bg: const Color(0xFFDBEAFE), onTap: onTagTap),
      if (tx.isAnomaly) const TagChip('Unusual amount', fg: Color(0xFF9A3412), bg: Color(0xFFFFEDD5)),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          InitialAvatar(tx.isIncome ? '+' : catName[0], fg: style.fg, bg: style.bg),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tx.merchant,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, children: tags),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(formatMoney(tx.amount, withSign: true, negative: !tx.isIncome),
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: tx.isIncome ? const Color(0xFF15803D) : AppColors.text)),
          if (!tx.isIncome)
            IconButton(
              tooltip: 'Delete expense',
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.muted),
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }
}