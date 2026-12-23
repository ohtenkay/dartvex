import 'dart:async';
import 'dart:convert';

import 'package:dartvex/dartvex.dart';
import 'package:riverpod/misc.dart' show FutureProviderFamily, Refreshable;
import 'package:riverpod/riverpod.dart';

import 'client.dart';

/// A provider that owns a Convex subscription. Unexpected closure emits an
/// [AsyncError]. Invalidate the provider to retry.
///
/// The provider's `name` is the Convex function name, so a `ProviderObserver`
/// can identify the query. Failures are [AsyncError] values: observers receive
/// them in `didUpdateProvider` or `didAddProvider`, not in `providerDidFail`.
typedef LiveQueryProvider<T> =
    NotifierProvider<Notifier<AsyncValue<T>>, AsyncValue<T>>;

/// Awaitable access to the current or next live query result.
extension LiveQueryFuture<T> on LiveQueryProvider<T> {
  /// Completes with the current value or waits for the first query result.
  /// Query failures complete the future with an error. Invalidate the live
  /// query provider to retry.
  ///
  /// Use `ref.watch(query.future)` in another provider, or retain a listener
  /// on `query.future` when awaiting it from a [ProviderContainer] outside UI.
  Refreshable<Future<T>> get future => _futureFamily<T>()(this).future;
}

// One typed adapter family per result type, keyed by live query identity.
// Each adapter is auto-disposed with its listeners; neither the query nor its
// arguments are retained by this registry.
final _futureFamilies = <Type, Object>{};

FutureProviderFamily<T, LiveQueryProvider<T>> _futureFamily<T>() =>
    _futureFamilies.putIfAbsent(
          T,
          () => FutureProvider.autoDispose.family<T, LiveQueryProvider<T>>((
            ref,
            query,
          ) {
            final result = ref.watch(query);
            if (result case AsyncError(:final error, :final stackTrace)) {
              Error.throwWithStackTrace(error, stackTrace);
            }
            return result.requireValue;
          }, retry: (_, _) => null),
        )
        as FutureProviderFamily<T, LiveQueryProvider<T>>;

/// A decoded query result and whether optimistic writes affect it.
typedef LiveQueryResult<T> = ({T value, bool hasPendingWrites});

/// Creates a live provider for a query without arguments.
LiveQueryProvider<T> liveQuery<T>(ConvexQueryReference<NoArgs, T> query) =>
    NotifierProvider.autoDispose(
      () => _LiveQuery(
        query.name,
        query.encode(const NoArgs()),
        query.decode,
        (value, _) => value,
      ),
      name: query.name,
    );

/// Creates live providers keyed by the encoded Convex arguments.
LiveQueryProvider<T> Function(Args) liveQueryFamily<Args, T>(
  ConvexQueryReference<Args, T> query,
) => _liveQueryFamily(query, (value, _) => value);

/// Creates a live provider that reports pending writes and unexpected closure.
LiveQueryProvider<LiveQueryResult<T>> liveQueryWithMetadata<T>(
  ConvexQueryReference<NoArgs, T> query,
) => liveQueryFamilyWithMetadata(query)(const NoArgs());

/// Creates live providers keyed by the encoded Convex arguments.
///
/// Successes include pending-write status. Unexpected subscription closure emits
/// an [AsyncError]. Invalidate the provider to start a new subscription.
LiveQueryProvider<LiveQueryResult<T>> Function(Args)
liveQueryFamilyWithMetadata<Args, T>(ConvexQueryReference<Args, T> query) =>
    _liveQueryFamily(
      query,
      (value, event) =>
          (value: value, hasPendingWrites: event.hasPendingWrites),
    );

LiveQueryProvider<R> Function(Args) _liveQueryFamily<Args, T, R>(
  ConvexQueryReference<Args, T> query,
  R Function(T, QuerySuccess) project,
) {
  final family = NotifierProvider.autoDispose
      .family<_LiveQuery<T, R>, AsyncValue<R>, QueryArgs>(
        (key) => _LiveQuery(query.name, key.decode(), query.decode, project),
        name: query.name,
      );
  return (args) => family(QueryArgs(query.encode(args)));
}

final class _LiveQuery<T, R> extends Notifier<AsyncValue<R>> {
  _LiveQuery(this._name, this._args, this._decode, this._project);

  final String _name;
  final Map<String, dynamic> _args;
  final T Function(dynamic) _decode;
  final R Function(T, QuerySuccess) _project;

  @override
  AsyncValue<R> build() {
    final queryRef = ref;
    try {
      final subscription = queryRef
          .watch(convexClientProvider)
          .subscribe(_name, _args);
      StreamSubscription<QueryResult>? listener;
      queryRef.onDispose(() {
        unawaited(listener?.cancel());
        subscription.cancel();
      });
      listener = subscription.stream.listen(
        (event) {
          if (queryRef.mounted) state = _decodeEvent(event);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (queryRef.mounted) state = AsyncError(error, stackTrace);
        },
        onDone: () {
          if (queryRef.mounted && !state.hasError) {
            state = AsyncError(
              ConvexException('Live query subscription closed: $_name'),
              StackTrace.current,
            );
          }
        },
      );
      return const AsyncLoading();
    } on Object catch (error, stackTrace) {
      return AsyncError(error, stackTrace);
    }
  }

  AsyncValue<R> _decodeEvent(QueryResult event) {
    switch (event) {
      case QueryLoading():
        return const AsyncLoading();
      case QueryError(:final message, :final data, :final logLines):
        return AsyncError(
          ConvexException(message, data: data, logLines: logLines),
          StackTrace.empty,
        );
      case final QuerySuccess success:
        try {
          return AsyncData(_project(_decode(success.value), success));
        } on Object catch (error, stackTrace) {
          return AsyncError(
            ConvexException(
              'Failed to decode $_name result: $error',
              data: error,
              logLines: success.logLines,
            ),
            stackTrace,
          );
        }
    }
  }
}

/// Uses Convex query identity and snapshots mutable collections at the call site.
final class QueryArgs {
  QueryArgs(Map<String, dynamic> args)
    : _key = jsonEncode(convexToCanonicalJson(args)),
      _wireArgs = convexToJson(args);

  final String _key;
  final Object? _wireArgs;

  Map<String, dynamic> decode() =>
      jsonToConvex(_wireArgs) as Map<String, dynamic>;

  @override
  bool operator ==(Object other) => other is QueryArgs && other._key == _key;

  @override
  int get hashCode => _key.hashCode;
}
