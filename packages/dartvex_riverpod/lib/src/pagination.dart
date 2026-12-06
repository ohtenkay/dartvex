import 'dart:async';

import 'package:dartvex/dartvex.dart';
import 'package:riverpod/misc.dart' show ProviderListenable;
import 'package:riverpod/riverpod.dart';

import 'client.dart';
import 'query.dart';

typedef PaginatedQueryProvider<State> =
    NotifierProvider<PaginatedQueryController<State>, State>;

/// Common pagination metadata for a typed query result.
abstract interface class PaginatedQueryState {
  ConvexPaginationStatus get status;
  bool get isDone;
  Object? get error;
  bool get hasPendingWrites;
}

/// Watches two independently paginated providers with shared controls.
///
/// Pass `ref.watch` so the group follows both providers' lifecycles. Each
/// result retains its own item type and cursor.
PaginatedQueryGroup<First, Second> watchPaginatedQueryGroup<
  First extends PaginatedQueryState,
  Second extends PaginatedQueryState
>(
  T Function<T>(ProviderListenable<T>) watch,
  PaginatedQueryProvider<First> first,
  PaginatedQueryProvider<Second> second,
) => PaginatedQueryGroup._(
  watch(first),
  watch(second),
  watch(first.notifier),
  watch(second.notifier),
);

/// Results and controls for two independently paginated queries.
final class PaginatedQueryGroup<
  First extends PaginatedQueryState,
  Second extends PaginatedQueryState
> {
  PaginatedQueryGroup._(
    this.first,
    this.second,
    this._firstController,
    this._secondController,
  ) : _firstRef = _firstController._activeRef,
      _secondRef = _secondController._activeRef;

  final First first;
  final Second second;
  final PaginatedQueryController<First> _firstController;
  final PaginatedQueryController<Second> _secondController;
  final Ref? _firstRef;
  final Ref? _secondRef;

  /// Whether either query is loading its first or an additional page.
  bool get isLoading => _isLoading(first.status) || _isLoading(second.status);

  bool get hasPendingWrites =>
      first.hasPendingWrites || second.hasPendingWrites;
  bool get isDone => first.isDone && second.isDone;
  bool get hasMore => !isDone;
  Object? get error => first.error ?? second.error;
  List<Object> get errors => List.unmodifiable([?first.error, ?second.error]);

  /// Advances each query that is ready for another page.
  void loadMore() => _forEach((controller) => controller.loadMore());

  /// Restarts failed queries from page one.
  void retry() => _forEach((controller) => controller.retry());

  /// Discards both queries' loaded pages and restarts them from page one.
  void reset() => _forEach((controller) => controller.reset());

  void _forEach(
    void Function(PaginatedQueryController<PaginatedQueryState>) act,
  ) {
    if (_firstRef != null &&
        identical(_firstRef, _firstController._activeRef)) {
      act(_firstController);
    }
    if (_secondRef != null &&
        identical(_secondRef, _secondController._activeRef)) {
      act(_secondController);
    }
  }

  static bool _isLoading(ConvexPaginationStatus status) =>
      status == ConvexPaginationStatus.loadingFirstPage ||
      status == ConvexPaginationStatus.loadingMore;
}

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
