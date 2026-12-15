import 'package:flutter/widgets.dart';

import '../data/workspace_store.dart';

/// Hands the book down the widget tree and rebuilds the screens above it when
/// anything changes - including once a second while a timer runs.
///
/// One small [InheritedNotifier] instead of a state-management package: the app
/// has exactly one piece of shared state, and a dependency that has to be
/// justified in the README should buy more than this.
class WorkspaceScope extends InheritedNotifier<WorkspaceStore> {
  const WorkspaceScope({
    required WorkspaceStore super.notifier,
    required super.child,
    super.key,
  });

  static WorkspaceStore of(BuildContext context) {
    final store = context
        .dependOnInheritedWidgetOfExactType<WorkspaceScope>()
        ?.notifier;
    assert(store != null, 'No WorkspaceScope above this widget');
    return store!;
  }

  /// For callbacks that only need to act, not rebuild.
  static WorkspaceStore read(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<WorkspaceScope>();
    assert(scope?.notifier != null, 'No WorkspaceScope above this widget');
    return scope!.notifier!;
  }
}
