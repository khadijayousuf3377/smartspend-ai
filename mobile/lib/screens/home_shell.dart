import 'package:flutter/material.dart';

import 'dashboard_screen.dart';
import 'placeholder_screen.dart';
import 'simulator_screen.dart';
import 'transactions_screen.dart';

/// Bottom navigation with the 5 tabs from SRDS §3.4.1.
/// [_tick] increases whenever data changes so every tab reloads.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  int _tick = 0;

  void _goTo(int index) => setState(() => _index = index);
  void _changed() => setState(() => _tick++);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          DashboardScreen(onSimulate: () => _goTo(2), onChanged: _changed, refreshTick: _tick),
          TransactionsScreen(onChanged: _changed, refreshTick: _tick),
          const SimulatorScreen(),
          const PlaceholderScreen(
            title: 'Analytics',
            icon: Icons.bar_chart,
            message: 'Monthly trends and the spending forecast arrive in Module 5.',
          ),
          const PlaceholderScreen(
            title: 'AI Assistant',
            icon: Icons.chat_bubble_outline,
            message: 'Ask questions about your own spending. Arrives in Module 9.',
          ),
        ],
      ),
      // Small, fixed-size labels so "Transactions" stays on one line.
      bottomNavigationBar: MediaQuery.withNoTextScaling(
        child: NavigationBarTheme(
          data: NavigationBarTheme.of(context).copyWith(
            labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 11, letterSpacing: 0)),
          ),
          child: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _goTo,
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Dashboard'),
              NavigationDestination(
                  icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: 'Transactions'),
              NavigationDestination(icon: Icon(Icons.traffic_outlined), selectedIcon: Icon(Icons.traffic), label: 'Simulator'),
              NavigationDestination(
                  icon: Icon(Icons.bar_chart_outlined), selectedIcon: Icon(Icons.bar_chart), label: 'Analytics'),
              NavigationDestination(
                  icon: Icon(Icons.chat_bubble_outline), selectedIcon: Icon(Icons.chat_bubble), label: 'Assistant'),
            ],
          ),
        ),
      ),
    );
  }
}