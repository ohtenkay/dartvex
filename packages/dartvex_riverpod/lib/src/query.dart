import 'dart:convert';

import 'package:dartvex/dartvex.dart';
import 'package:riverpod/riverpod.dart';

import 'client.dart';

/// Creates a live provider for a query without arguments.
StreamProvider<State> queryProvider<Result, State>(
  ConvexQueryReference<NoArgs, Result> query,
  State Function(QueryResult, Result Function(dynamic), String) decode,
) => StreamProvider.autoDispose(
  (ref) => _subscribe(ref, query, query.encode(const NoArgs()), decode),
);

/// Creates live providers keyed by the encoded Convex arguments.
StreamProvider<State> Function(Args) queryFamily<Args, Result, State>(
  ConvexQueryReference<Args, Result> query,
  State Function(QueryResult, Result Function(dynamic), String) decode,
) {
  final family = StreamProvider.autoDispose.family<State, QueryArgs>(
    (ref, key) => _subscribe(ref, query, key.decode(), decode),
  );
  return (args) => family(QueryArgs(query.encode(args)));
}

Stream<State> _subscribe<Args, Result, State>(
  Ref ref,
  ConvexQueryReference<Args, Result> query,
  Map<String, dynamic> args,
  State Function(QueryResult, Result Function(dynamic), String) decode,
) {
  final subscription = ref
      .watch(convexClientProvider)
      .subscribe(query.name, args);
  ref.onDispose(subscription.cancel);
  return subscription.stream.map(
    (event) => decode(event, query.decode, query.name),
  );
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
