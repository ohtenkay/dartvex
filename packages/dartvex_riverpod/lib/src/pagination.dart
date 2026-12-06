import 'dart:async';

import 'package:dartvex/dartvex.dart';
import 'package:riverpod/riverpod.dart';

import 'client.dart';
import 'query.dart';

typedef PaginatedQueryProvider<State> =
    NotifierProvider<PaginatedQueryController<State>, State>;

/// Connects the generated typed query handle to the pagination controller.
typedef PaginatedQuerySource<State> = ({
  State Function() current,
  Stream<State> stream,
});

/// Builds a family keyed by encoded Convex filters and page size.
PaginatedQueryProvider<State> Function(Args, int)
paginatedQueryFamily<Args, Item, State>(
  ConvexPaginatedQueryReference<Args, Item> query, {
  required PaginatedQuerySource<State> Function(
    ConvexPaginatedQuery,
    Item Function(dynamic),
  )
  wrap,
  required ConvexPaginationStatus Function(State) status,
  required State Function(Object error, State? previous) failure,
}) {
  final family = NotifierProvider.autoDispose
      .family<
        PaginatedQueryController<State>,
        State,
        ({QueryArgs args, int pageSize})
      >(
        (key) => PaginatedQueryController._(
          (client) => client.paginatedQuery(
            query.name,
            key.args.decode(),
            pageSize: key.pageSize,
          ),
          (queryHandle) => wrap(queryHandle, query.decodeItem),
          status,
          failure,
        ),
      );
  return (args, pageSize) =>
      family((args: QueryArgs(query.encode(args)), pageSize: pageSize));
}

/// Owns the live handle and its subscription for one family member.
final class PaginatedQueryController<State> extends Notifier<State> {
  PaginatedQueryController._(
    this._open,
    this._wrap,
    this._status,
    this._failure,
  );

  final ConvexPaginatedQuery Function(ConvexFunctionCaller) _open;
  final PaginatedQuerySource<State> Function(ConvexPaginatedQuery) _wrap;
  final ConvexPaginationStatus Function(State) _status;
  final State Function(Object, State?) _failure;
  Ref? _activeRef;
  ConvexPaginatedQuery? _query;

  @override
  State build() {
    final queryRef = ref;
    final client = queryRef.watch(convexClientProvider);
    _activeRef = queryRef;
    queryRef.onDispose(() {
      _activeRef = null;
      _query = null;
    });

    final ConvexPaginatedQuery query;
    try {
      query = _open(client);
    } on Object catch (error) {
      return _failure(error, null);
    }
    _query = query;
    queryRef.onDispose(query.cancel);
    final typed = _wrap(query);

    void publish(State snapshot) {
      // Dartvex can emit synchronously from a scroll callback during layout.
      scheduleMicrotask(() {
        if (identical(_query, query) && queryRef.mounted) {
          state = snapshot;
        }
      });
    }

    final subscription = typed.stream.listen(
      publish,
      onError: (Object error, StackTrace _) =>
          publish(_failure(error, typed.current())),
    );
    queryRef.onDispose(() => unawaited(subscription.cancel()));
    return typed.current();
  }

  /// Loads another page when the current one is ready and has a cursor.
  void loadMore() {
    if (_query case final query?
        when _status(state) == ConvexPaginationStatus.canLoadMore) {
      query.loadMore();
    }
  }

  /// Restarts only a failed query.
  void retry() {
    if (_activeRef != null && _status(state) == ConvexPaginationStatus.error) {
      reset();
    }
  }

  /// Releases the current pages and starts again from the first page.
  void reset() => _activeRef?.invalidateSelf();
}
