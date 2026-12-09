import 'package:dartvex_flutter_runtime/dartvex_flutter_runtime.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('reschedules at the latest deadline', (tester) async {
    final refreshes = <double>[];
    late final LiveQueryRefresh query;
    query = LiveQueryRefresh(
      onRefresh: () => refreshes.add(query.timestamp),
      now: tester.binding.clock.now,
    );
    addTearDown(query.dispose);
    final startedAt = query.timestamp;

    query.schedule(startedAt + 100);
    query.schedule(startedAt + 200);
    await tester.pump(const Duration(milliseconds: 100));
    expect(refreshes, isEmpty);
    await tester.pump(const Duration(milliseconds: 100));
    expect(refreshes, [startedAt + 200]);

    query.schedule(startedAt + 200);
    await tester.pump(Duration.zero);
    expect(refreshes, [startedAt + 200]);
  });

  testWidgets('catches up when the query result arrives late', (tester) async {
    var refreshes = 0;
    final query = LiveQueryRefresh(
      onRefresh: () => refreshes++,
      now: tester.binding.clock.now,
    );
    addTearDown(query.dispose);
    final deadline = query.timestamp + 100;
    await tester.pump(const Duration(milliseconds: 150));

    query.schedule(deadline);
    expect(refreshes, 0);
    await tester.pump(Duration.zero);
    expect(refreshes, 1);
    expect(query.timestamp, greaterThan(deadline));
  });

  testWidgets('refreshes on resume when a deadline passed during suspension', (
    tester,
  ) async {
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    var elapsedWhileSuspended = Duration.zero;
    var refreshes = 0;
    final query = LiveQueryRefresh(
      onRefresh: () => refreshes++,
      now: () => binding.clock.now().add(elapsedWhileSuspended),
    );
    addTearDown(query.dispose);
    query.schedule(query.timestamp + 100);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(refreshes, 0);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    elapsedWhileSuspended = const Duration(milliseconds: 150);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(refreshes, 1);
    await tester.pump(const Duration(milliseconds: 100));
    expect(refreshes, 1);
  });

  testWidgets('can refresh on every resume and advance within the same ms', (
    tester,
  ) async {
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    final refreshes = <double>[];
    late final LiveQueryRefresh query;
    query = LiveQueryRefresh(
      onRefresh: () => refreshes.add(query.timestamp),
      refreshOnResume: true,
      now: binding.clock.now,
    );
    addTearDown(query.dispose);
    final startedAt = query.timestamp;

    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    query.refresh();
    expect(refreshes, [startedAt + 1, startedAt + 2]);
  });

  testWidgets('disposal cancels the timer and stops app resume refreshes', (
    tester,
  ) async {
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    var refreshes = 0;
    final query = LiveQueryRefresh(
      onRefresh: () => refreshes++,
      refreshOnResume: true,
      now: binding.clock.now,
    );
    query.schedule(query.timestamp + 100);

    query.dispose();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 100));
    expect(refreshes, 0);
  });
}
