import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/workspace_repository.dart';
import 'data/workspace_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the device will not give the app its own storage, the book still opens
  // and still adds up - it just cannot be kept. The store reports that and the
  // track screen shows it, rather than the app refusing to start.
  WorkspaceRepository repository;
  try {
    repository = WorkspaceRepository(await SharedPreferences.getInstance());
  } on Exception {
    repository = WorkspaceRepository.unavailable();
  }

  runApp(VaTimesheetApp(store: WorkspaceStore(repository)));
}

class VaTimesheetApp extends StatefulWidget {
  const VaTimesheetApp({required this.store, super.key});

  final WorkspaceStore store;

  @override
  State<VaTimesheetApp> createState() => _VaTimesheetAppState();
}

class _VaTimesheetAppState extends State<VaTimesheetApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.store.dispose();
    super.dispose();
  }

  /// The only two things the app can honestly observe about whether someone is
  /// at work: whether this window is in front, and whether it has been touched.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        widget.store.noteInteraction(fromBackground: true);
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
      case AppLifecycleState.detached:
        widget.store.noteBackgrounded();
    }
  }

  @override
  Widget build(BuildContext context) {
    return WorkspaceScope(
      notifier: widget.store,
      child: Listener(
        // Every tap tells the running timer that someone is still here. A
        // listener on the whole app rather than a callback on each button, so
        // a screen added later cannot forget to report.
        onPointerDown: (_) => widget.store.noteInteraction(),
        child: MaterialApp(
          title: 'VA Timesheet',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: const HomeScreen(),
        ),
      ),
    );
  }
}
