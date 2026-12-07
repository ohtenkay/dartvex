import 'package:dartvex/dartvex.dart';
import 'package:riverpod/experimental/mutation.dart' show MutationTarget;
import 'package:riverpod/riverpod.dart';

import 'query.dart';

/// Two views of a single live subscription.
///
/// Watch [value] for ordinary loading, error, and data handling, or [snapshot]
/// for Convex metadata. Use [ConvexLiveQueryRetry.retry] to restart the
/// subscription.
typedef ConvexLiveQuery<T> = ({
  Provider<AsyncValue<T>> value,
  StreamProvider<ConvexLiveQuerySnapshot<T>> snapshot,
});

extension ConvexLiveQueryRetry<T> on ConvexLiveQuery<T> {
  /// Restarts the subscription shared by [ConvexLiveQuery.value] and
  /// [ConvexLiveQuery.snapshot].
  void retry(MutationTarget target) => target.container.invalidate(snapshot);
}

/// A live query event with its decoded state and Convex metadata.
final class ConvexLiveQuerySnapshot<T> {
  const ConvexLiveQuerySnapshot._(
    this.value, {
    this.fromCache = false,
    this.hasPendingWrites = false,
    this.logLines = const [],
  });

  final AsyncValue<T> value;
  final bool fromCache;
  final bool hasPendingWrites;
  final List<String> logLines;
}

/// Creates a live query binding for a reference without arguments.
ConvexLiveQuery<T> liveQuery<T>(ConvexQueryReference<NoArgs, T> query) {
  final snapshot = queryProvider(query, _decodeSnapshot<T>);
  return (
    value: Provider.autoDispose((ref) => _value(ref.watch(snapshot))),
    snapshot: snapshot,
  );
}

/// Creates live query bindings keyed by canonical Convex arguments.
ConvexLiveQuery<T> Function(Args) liveQueryFamily<Args, T>(
  ConvexQueryReference<Args, T> query,
) {
  final snapshots = queryFamily(query, _decodeSnapshot<T>);
  final values = Provider.autoDispose
      .family<AsyncValue<T>, StreamProvider<ConvexLiveQuerySnapshot<T>>>(
        (ref, snapshot) => _value(ref.watch(snapshot)),
      );
  return (args) {
    final snapshot = snapshots(args);
    return (value: values(snapshot), snapshot: snapshot);
  };
}

AsyncValue<T> _value<T>(AsyncValue<ConvexLiveQuerySnapshot<T>> snapshot) =>
    snapshot.when(
      skipLoadingOnRefresh: false,
      skipLoadingOnReload: false,
      data: (event) => event.value,
      loading: AsyncLoading<T>.new,
      error: AsyncError<T>.new,
    );

ConvexLiveQuerySnapshot<T> _decodeSnapshot<T>(
  QueryResult event,
  T Function(dynamic) decode,
  String functionName,
) {
  switch (event) {
    case QueryLoading(:final hasPendingWrites):
      return ConvexLiveQuerySnapshot._(
        AsyncLoading<T>(),
        hasPendingWrites: hasPendingWrites,
      );
    case QueryError(
      :final message,
      :final data,
      :final logLines,
      :final fromCache,
    ):
      return ConvexLiveQuerySnapshot._(
        AsyncError<T>(
          ConvexException(message, data: data, logLines: logLines),
          StackTrace.empty,
        ),
        fromCache: fromCache,
        logLines: logLines,
      );
    case QuerySuccess(
      :final value,
      :final logLines,
      :final hasPendingWrites,
      :final fromCache,
    ):
      final AsyncValue<T> decoded;
      try {
        decoded = AsyncData(decode(value));
      } on Object catch (error, stackTrace) {
        return ConvexLiveQuerySnapshot._(
          AsyncError<T>(
            ConvexException(
              'Failed to decode $functionName result: $error',
              data: error,
              logLines: logLines,
            ),
            stackTrace,
          ),
          fromCache: fromCache,
          hasPendingWrites: hasPendingWrites,
          logLines: logLines,
        );
      }
      return ConvexLiveQuerySnapshot._(
        decoded,
        fromCache: fromCache,
        hasPendingWrites: hasPendingWrites,
        logLines: logLines,
      );
  }
}
