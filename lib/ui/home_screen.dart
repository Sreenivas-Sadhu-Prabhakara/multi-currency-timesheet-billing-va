import 'package:flutter/material.dart';

import 'app_scope.dart';
import 'income_tab.dart';
import 'invoices_tab.dart';
import 'payouts_tab.dart';
import 'settings_screen.dart';
import 'track_tab.dart';
import 'widgets.dart';

/// The four things the job is: track the hours, bill them, record what
/// arrived, and be able to show the pesos.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  static const List<String> _titles = [
    'Track',
    'Invoices',
    'Money in',
    'Income (PHP)',
  ];

  @override
  Widget build(BuildContext context) {
    final store = WorkspaceScope.of(context);
    final session = store.session;

    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_tab]),
        actions: [
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => const SettingsScreen(),
              ),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
        bottom: session == null
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(
                  minHeight: 2,
                  value: null,
                  backgroundColor: Theme.of(context).colorScheme.surface,
                ),
              ),
      ),
      body: Centred(
        child: switch (_tab) {
          0 => const TrackTab(),
          1 => const InvoicesTab(),
          2 => const PayoutsTab(),
          _ => const IncomeTab(),
        },
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.timer_outlined),
            selectedIcon: Icon(Icons.timer),
            label: 'Track',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Invoices',
          ),
          NavigationDestination(
            icon: Icon(Icons.south_east_outlined),
            selectedIcon: Icon(Icons.south_east),
            label: 'Money in',
          ),
          NavigationDestination(
            icon: Icon(Icons.account_balance_outlined),
            selectedIcon: Icon(Icons.account_balance),
            label: 'Income',
          ),
        ],
      ),
    );
  }
}
