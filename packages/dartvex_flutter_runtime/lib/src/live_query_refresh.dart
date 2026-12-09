import 'dart:async';

import 'package:flutter/widgets.dart';

/// Refreshes a live Convex query at a server-provided deadline.
///
/// Pass [timestamp] as a query argument and call [schedule] with the deadline
/// from each result. The refresh callback should rebuild or resubscribe with
/// the updated argument, since Convex identifies queries by name and arguments.
///
/// Create one instance per query consumer and call [dispose] when the consumer
/// is torn down.
final class LiveQueryRefresh {
  /// Creates a scheduler after the Flutter binding has been initialized.
  ///
  /// [onRefresh] runs after the timestamp advances. By default, resuming the
  /// app refreshes only when the deadline has passed. Set [refreshOnResume]
  /// to also refresh on resume when there is no deadline or it is still ahead.
  ///
  /// [now] defaults to the system clock and can be supplied for testing.
  LiveQueryRefresh({
    required VoidCallback onRefresh,
    bool refreshOnResume = false,
    DateTime Function()? now,
  }) : _onRefresh = onRefresh,
       _refreshOnResume = refreshOnResume,
       _now = now ?? DateTime.now {
    _timestamp = _nowMs;
    _lifecycle = AppLifecycleListener(onResume: _resume);
  }

  final VoidCallback _onRefresh;
  final bool _refreshOnResume;
  final DateTime Function() _now;
  late final AppLifecycleListener _lifecycle;
  late int _timestamp;
  Timer? _timer;
  int? _deadline;
  bool _disposed = false;

  int get _nowMs => _now().millisecondsSinceEpoch;

  /// The current query argument, in milliseconds since the Unix epoch.
  double get timestamp => _timestamp.toDouble();

  /// Replaces the pending deadline with one returned by the query.
  ///
  /// [nextRefreshAt] is in milliseconds since the Unix epoch. A deadline
  /// already covered by the query's timestamp is ignored. If a result arrives
  /// after its deadline, a refresh is queued for the next event-loop turn.
  void schedule(double nextRefreshAt) {
    if (_disposed) return;
    final deadline = nextRefreshAt.ceil();
    if (deadline <= _timestamp || deadline == _deadline) return;
    _deadline = deadline;
    _armTimer();
  }

  void _armTimer() {
    _timer?.cancel();
    final deadline = _deadline;
    if (deadline == null) return;
    _timer = Timer(Duration(milliseconds: deadline - _nowMs), _checkDeadline);
  }

  void _checkDeadline() {
    final deadline = _deadline;
    if (deadline == null) return;
    if (_nowMs >= deadline) {
      refresh();
    } else {
      _armTimer();
    }
  }

  void _resume() {
    if (_refreshOnResume) {
      refresh();
    } else {
      _checkDeadline();
    }
  }

  /// Advances the query argument and calls the refresh callback immediately.
  ///
  /// The previous deadline is canceled. Schedule the next deadline when the
  /// refreshed query returns.
  void refresh() {
    if (_disposed) return;
    _timer?.cancel();
    _timer = null;
    _deadline = null;
    final now = _nowMs;
    _timestamp = now > _timestamp ? now : _timestamp + 1;
    _onRefresh();
  }

  /// Cancels the pending refresh and stops listening for app resume events.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _lifecycle.dispose();
  }
}
