import 'package:dartvex/dartvex.dart' as convex;
import 'package:riverpod/experimental/mutation.dart';
import 'package:riverpod/misc.dart' show ProviderListenable;
import 'package:riverpod/riverpod.dart';

import 'client.dart';
import 'latest_mutation.dart';

/// Controls how overlapping writes for a mutation key are handled.
enum ConvexMutationMode {
  /// Rejects overlapping calls.
  single,

  /// Sends every call immediately, tracking the most recent call's state.
  concurrent,

  /// Keeps one write in flight and coalesces unsent replacement writes.
  latest,
}

/// Creates keyed bindings that share mutation state within a provider container.
final class ConvexMutationDefinition<Args, Result> {
  ConvexMutationDefinition(this._reference);

  final convex.ConvexMutationReference<Args, Result> _reference;

  late final _mutation = Mutation<Result>(label: _reference.name);

  late final _latest = NotifierProvider.autoDispose
      .family<_LatestMutation<Result>, MutationState<Result>, Object>(
        (_) => _LatestMutation(_reference.name),
      );

  /// Creates a binding for one form or item. Watch its state while using
  /// [ConvexMutationMode.latest] so the queue follows the form's lifecycle.
  ConvexMutationBinding<Args, Result> bind(
    Object key, {
    ConvexMutationMode mode = ConvexMutationMode.single,
    convex.TypedOptimisticUpdate<Args>? optimisticUpdate,
  }) {
    if (mode == ConvexMutationMode.latest) {
      final provider = _latest(key);
      return ConvexMutationBinding._(provider, (target, args) async {
        final container = target.container;
        // Reading the state surfaces initialization errors before using the queue.
        container.read(provider);
        final session = container.read(provider.notifier);
        return _runMutation(
          target,
          session.mutation,
          _reference,
          args,
          single: false,
          optimisticUpdate: optimisticUpdate,
          latest: session.queue,
        );
      });
    }

    final mutation = _mutation(key);
    return ConvexMutationBinding._(
      mutation,
      (target, args) => _runMutation(
        target,
        mutation,
        _reference,
        args,
        single: mode == ConvexMutationMode.single,
        optimisticUpdate: optimisticUpdate,
      ),
    );
  }
}

final class _LatestMutation<Result> extends Notifier<MutationState<Result>> {
  _LatestMutation(this.label);

  final String label;
  late Mutation<Result> mutation;
  late LatestMutationQueue<Result> queue;

  @override
  MutationState<Result> build() {
    final client = ref.watch(convexClientProvider);
    if (client is! convex.ConvexOptimisticMutationClient) {
      throw StateError(
        'Latest mutations require a client that supports replaceable '
        'optimistic updates and tracks auth identity changes.',
      );
    }
    final activeQueue = queue = LatestMutationQueue<Result>(client);
    mutation = Mutation<Result>(label: label);
    // Riverpod also calls onCancel when a mounted form goes offscreen.
    ref.onDispose(activeQueue.dispose);
    ref.listen(mutation, (_, next) => state = next);
    return ref.read(mutation);
  }
}

/// State and typed execution for one keyed mutation.
final class ConvexMutationBinding<Args, Result> {
  const ConvexMutationBinding._(this.state, this._run);

  final ProviderListenable<MutationState<Result>> state;
  final Future<Result> Function(MutationTarget, Args) _run;

  Future<Result> run(MutationTarget target, Args args) => _run(target, args);
}

extension ConvexMutationState<Result> on MutationState<Result> {
  /// The recorded mutation error, if any.
  Object? get errorOrNull => switch (this) {
    MutationError(:final error) => error,
    _ => null,
  };
}

Future<Result> _runMutation<Args, Result>(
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
