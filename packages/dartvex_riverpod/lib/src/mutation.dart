import 'package:dartvex/dartvex.dart' as convex;
import 'package:riverpod/experimental/mutation.dart';
import 'package:riverpod/riverpod.dart';
import 'package:riverpod/misc.dart' show ProviderFamily;

import 'latest_mutation.dart';
import 'client.dart';

ProviderFamily<Binding, Object> latestMutationProvider<Args, Result, Binding>(
  convex.ConvexMutationReference<Args, Result> reference,
  Binding Function(Mutation<Result>, LatestMutationQueue<Result>) bind,
) => Provider.autoDispose.family<Binding, Object>((ref, key) {
  final client = ref.watch(convexClientProvider);
  if (client is! convex.ConvexClient) {
    throw StateError(
      'Latest mutations require a ConvexClient to manage optimistic updates.',
    );
  }
  final queue = LatestMutationQueue<Result>(client);
  ref.onCancel(queue.cancelPending);
  ref.onDispose(queue.dispose);
  return bind(Mutation<Result>(label: reference.name), queue);
});

Future<Result> runMutation<Args, Result>(
  MutationTarget target,
  Mutation<Result> mutation,
  convex.ConvexMutationReference<Args, Result> reference,
  Args args, {
  required bool single,
  convex.TypedOptimisticUpdate<Args>? optimisticUpdate,
  LatestMutationQueue<Result>? latest,
}) async {
  if (latest != null) {
    final client = target.container.read(convexClientProvider);
    if (!identical(client, latest.client)) {
      throw const MutationCancelledException();
    }
    return latest.submit(
      prepare: () {
        final encoded =
            convex.jsonToConvex(convex.convexToJson(reference.encode(args)))
                as Map<String, dynamic>;
        return () => _mutate(client, reference, encoded);
      },
      optimisticUpdate: optimisticUpdate == null
          ? null
          : convex.bindTypedOptimisticUpdate(optimisticUpdate, args),
      track: (drain) => mutation.run(target, (_) => drain()),
    );
  }
  if (single && target.container.read(mutation) is MutationPending<Result>) {
    throw StateError('Mutation "${reference.name}" is already running.');
  }
  return mutation.run(target, (transaction) async {
    final client = transaction.get(convexClientProvider);
    return _mutate(
      client,
      reference,
      reference.encode(args),
      optimisticUpdate == null
          ? null
          : convex.bindTypedOptimisticUpdate(optimisticUpdate, args),
    );
  });
}

Future<Result> _mutate<Args, Result>(
  convex.ConvexFunctionCaller client,
  convex.ConvexMutationReference<Args, Result> reference,
  Map<String, dynamic> args, [
  convex.OptimisticUpdate? optimisticUpdate,
]) async {
  final raw = await client.mutate(reference.name, args, optimisticUpdate);
  try {
    return reference.decode(raw);
  } on Object catch (error, stackTrace) {
    Error.throwWithStackTrace(
      MutationResultDecodeException(reference.name, error),
      stackTrace,
    );
  }
}

/// A mutation succeeded on the server, but its response failed to decode.
final class MutationResultDecodeException implements Exception {
  const MutationResultDecodeException(this.functionName, this.cause);

  final String functionName;
  final Object cause;

  @override
  String toString() =>
      'Mutation "$functionName" succeeded, but its result '
      'could not be decoded: $cause';
}
