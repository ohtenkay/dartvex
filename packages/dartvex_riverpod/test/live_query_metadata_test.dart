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

  test('awaits the first result and follows later live query values', () async {
    final provider = liveQuery(_query);
    final listener = container.listen(provider.future, (_, _) {});
    final initial = listener.read();
    final events = client.streams.single;
    events.add(const QueryLoading());
    await Future<void>.delayed(Duration.zero);
    expect(container.read(provider), isA<AsyncLoading<int>>());
    events.add(const QuerySuccess(42));
    expect(await initial, 42);
    expect(await listener.read(), 42);

    events.add(const QuerySuccess(43));
    await Future<void>.delayed(Duration.zero);
    expect(await listener.read(), 43);
    expect(container.read(provider), const AsyncData(43));
    expect(client.streams, hasLength(1));

    listener.close();
    await container.pump();
    await container.pump();
    expect(client.cancellations, 1);
  });

  test('shares a subscription across equivalent family arguments', () async {
    final family = liveQueryFamily(
      ConvexQueryReference<int, int>(
        name: 'counter:get',
        encode: (id) => {'id': id},
        decode: (value) => value as int,
        decodeArgs: (args) => args['id'] as int,
        encodeResult: (value) => value,
      ),
    );
    final first = container.listen(family(1).future, (_, _) {});
    final second = container.listen(family(1).future, (_, _) {});
    final other = container.listen(family(2).future, (_, _) {});

    expect(client.streams, hasLength(2));
    client.streams.first.add(const QuerySuccess(11));
    client.streams.last.add(const QuerySuccess(22));
    expect(await first.read(), 11);
    expect(await second.read(), 11);
    expect(await other.read(), 22);
  });

  test(
    'query failures reach the future and invalidation permits retry',
    () async {
      final provider = liveQuery(_query);
      final listener = container.listen(provider.future, (_, _) {});
      final failed = expectLater(
        listener.read(),
        throwsA(
          isA<ConvexException>().having(
            (error) => error.message,
            'message',
            'Specific query failure',
          ),
        ),
      );
      client.streams.single.add(const QueryError('Specific query failure'));
      await failed;
      expect(client.streams, hasLength(1));

      container.invalidate(provider);
      final retried = listener.read();
      expect(client.streams, hasLength(2));
      client.streams.last.add(const QuerySuccess(42));
      expect(await retried, 42);
    },
  );

  test('future reports a closed subscription while loading', () async {
    final provider = liveQuery(_query);
    final listener = container.listen(provider.future, (_, _) {});
    final failed = expectLater(
      listener.read(),
      throwsA(
        isA<ConvexException>().having(
          (error) => error.message,
          'message',
          contains('Live query subscription closed'),
        ),
      ),
    );
    await client.streams.single.close();
    await failed;
  });

  test('composes metadata futures with other Riverpod providers', () async {
    final provider = liveQueryWithMetadata(_query);
    final dependent = FutureProvider<int>((ref) async {
      final result = await ref.watch(provider.future);
      return result.hasPendingWrites ? -result.value : result.value;
    });
    final listener = container.listen(dependent.future, (_, _) {});
    final events = client.streams.single;
    events.add(const QuerySuccess(42, hasPendingWrites: true));
    expect(await listener.read(), -42);
    events.add(const QuerySuccess(42));
    await Future<void>.delayed(Duration.zero);
    expect(await listener.read(), 42);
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

  test('the value-only provider can retry a closed subscription', () async {
    final provider = liveQuery(_query);
    final listener = container.listen(provider, (_, _) {});
    final events = client.streams.single;
    events.add(const QuerySuccess(42));
    await Future<void>.delayed(Duration.zero);
    expect(listener.read(), const AsyncData(42));
    await events.close();

    expect(
      listener.read().error,
      isA<ConvexException>().having(
        (error) => error.message,
        'message',
        'Live query subscription closed: counter:get',
      ),
    );

    container.invalidate(provider);
    expect(listener.read(), isA<AsyncLoading<int>>());
    client.streams.last.add(const QuerySuccess(43));
    await Future<void>.delayed(Duration.zero);
    expect(listener.read(), const AsyncData(43));
  });

  test('closure preserves a specific query error', () async {
    final listener = container.listen(liveQuery(_query), (_, _) {});
    final events = client.streams.single;
    events.add(const QueryError('Specific query failure'));
    await events.close();

    expect(
      listener.read().error,
      isA<ConvexException>().having(
        (error) => error.message,
        'message',
        'Specific query failure',
      ),
    );
  });

  test('observers can identify the failed query by function name', () async {
    final observer = _FailureObserver();
    final container = ProviderContainer.test(
      observers: [observer],
      overrides: [convexClientProvider.overrideWithValue(client)],
    );
    final family = liveQueryFamily(
      ConvexQueryReference<int, int>(
        name: 'counter:byId',
        encode: (id) => {'id': id},
        decode: (value) => value as int,
        decodeArgs: (args) => args['id'] as int,
        encodeResult: (value) => value,
      ),
    );
    container
      ..listen(liveQuery(_query), (_, _) {})
      ..listen(family(1), (_, _) {})
      ..listen(liveQueryWithMetadata(_query), (_, _) {});
    for (final events in client.streams) {
      events.add(const QueryError('failed'));
    }
    await Future<void>.delayed(Duration.zero);

    expect(observer.updates, ['counter:get', 'counter:byId', 'counter:get']);
    expect(observer.failures, 0);
  });

  test('paginated providers are named after their function', () {
    final family = paginatedQueryFamily<NoArgs, int, int>(
      ConvexPaginatedQueryReference(
        name: 'counter:page',
        encode: (_) => {},
        decodeItem: (value) => value as int,
      ),
      wrap: (_, _) => throw UnimplementedError(),
      status: (_) => ConvexPaginationStatus.exhausted,
      failure: (_, _) => 0,
    );

    expect(family(const NoArgs(), 10).name, 'counter:page');
  });
}

final class _FailureObserver extends ProviderObserver {
  final updates = <String?>[];
  int failures = 0;

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) {
    if (newValue is AsyncError) updates.add(context.provider.name);
  }

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) => failures++;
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
