import 'dart:async';

import 'package:dartvex/dartvex.dart';
import 'package:dartvex_riverpod/dartvex_riverpod.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

void main() {
  late _QueryClient client;
  late ProviderContainer container;

  setUp(() {
    client = _QueryClient();
    container = ProviderContainer.test(
      overrides: [convexClientProvider.overrideWithValue(client)],
    );
  });

  test(
    'reports confirmation even when the decoded value is unchanged',
    () async {
      final family = liveQueryFamilyWithMetadata(
        ConvexQueryReference<int, int>(
          name: 'counter:get',
          encode: (id) => {'id': id},
          decode: (value) => value as int,
          decodeArgs: (args) => args['id'] as int,
          encodeResult: (value) => value,
        ),
      );
      final results = <LiveQueryResult<int>>[];
      container.listen(family(1), (_, next) {
        if (next case AsyncData(:final value)) results.add(value);
      });
      final events = client.streams.single;
      events
        ..add(const QuerySuccess(42, hasPendingWrites: true))
        ..add(const QuerySuccess(42));
      await events.close();

      expect(results, [
        (value: 42, hasPendingWrites: true),
        (value: 42, hasPendingWrites: false),
      ]);
    },
  );

  test(
    'reports closure and starts a new subscription on invalidation',
    () async {
      final provider = liveQueryWithMetadata(_query);
      final listener = container.listen(provider, (_, _) {});
      await client.streams.single.close();

      expect(
        listener.read().error,
        isA<ConvexException>().having(
          (error) => error.message,
          'message',
          contains('Live query subscription closed: counter:get'),
        ),
      );

      container.invalidate(provider);
      expect(listener.read(), isA<AsyncLoading<LiveQueryResult<int>>>());
      expect(client.cancellations, 1);
      expect(client.streams, hasLength(2));

      listener.close();
      await container.pump();
      expect(client.cancellations, 2);
    },
  );

  test('the value-only provider retains its data on closure', () async {
    final listener = container.listen(liveQuery(_query), (_, _) {});
    final events = client.streams.single;
    events.add(const QuerySuccess(42));
    await events.close();

    expect(listener.read(), const AsyncData(42));
  });
}

final _query = ConvexQueryReference<NoArgs, int>(
  name: 'counter:get',
  encode: (_) => {},
  decode: (value) => value as int,
  decodeArgs: (_) => const NoArgs(),
  encodeResult: (value) => value,
);

class _QueryClient implements ConvexFunctionCaller {
  final streams = <StreamController<QueryResult>>[];
  int cancellations = 0;

  @override
  ConvexSubscription subscribe(
    String name, [
    Map<String, dynamic> args = const {},
  ]) {
    final events = StreamController<QueryResult>();
    streams.add(events);
    return ConvexSubscription(
      stream: events.stream,
      onCancel: () async {
        cancellations++;
        await events.close();
      },
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
