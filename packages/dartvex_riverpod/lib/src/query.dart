import 'dart:async';
import 'dart:convert';

import 'package:dartvex/dartvex.dart';
import 'package:riverpod/riverpod.dart';

import 'client.dart';

/// A provider that owns a Convex subscription. Invalidate it to retry.
typedef LiveQueryProvider<T> =
    NotifierProvider<Notifier<AsyncValue<T>>, AsyncValue<T>>;

/// Creates a live provider for a query without arguments.
LiveQueryProvider<T> liveQuery<T>(ConvexQueryReference<NoArgs, T> query) =>
    NotifierProvider.autoDispose(
      () => _LiveQuery(query.name, query.encode(const NoArgs()), query.decode),
    );

/// Creates live providers keyed by the encoded Convex arguments.
LiveQueryProvider<T> Function(Args) liveQueryFamily<Args, T>(
  ConvexQueryReference<Args, T> query,
) {
  final family = NotifierProvider.autoDispose
      .family<_LiveQuery<T>, AsyncValue<T>, QueryArgs>(
        (key) => _LiveQuery(query.name, key.decode(), query.decode),
      );
  return (args) => family(QueryArgs(query.encode(args)));
}

final class _LiveQuery<T> extends Notifier<AsyncValue<T>> {
  _LiveQuery(this._name, this._args, this._decode);

  final String _name;
  final Map<String, dynamic> _args;
  final T Function(dynamic) _decode;

  @override
  AsyncValue<T> build() {
    final queryRef = ref;
    try {
      final subscription = queryRef
          .watch(convexClientProvider)
          .subscribe(_name, _args);
      queryRef.onDispose(subscription.cancel);
      final listener = subscription.stream.listen(
        (event) {
          if (queryRef.mounted) state = _decodeEvent(event);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (queryRef.mounted) state = AsyncError(error, stackTrace);
        },
      );
      queryRef.onDispose(() => unawaited(listener.cancel()));
      return const AsyncLoading();
    } on Object catch (error, stackTrace) {
      return AsyncError(error, stackTrace);
    }
  }

  AsyncValue<T> _decodeEvent(QueryResult event) {
    switch (event) {
      case QueryLoading():
        return const AsyncLoading();
      case QueryError(:final message, :final data, :final logLines):
        return AsyncError(
          ConvexException(message, data: data, logLines: logLines),
          StackTrace.empty,
        );
      case QuerySuccess(:final value, :final logLines):
        try {
          return AsyncData(_decode(value));
        } on Object catch (error, stackTrace) {
          return AsyncError(
            ConvexException(
              'Failed to decode $_name result: $error',
              data: error,
              logLines: logLines,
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
