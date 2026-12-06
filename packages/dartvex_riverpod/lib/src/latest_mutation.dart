import 'dart:async';
import 'dart:collection';

import 'package:dartvex/dartvex.dart' as convex;

/// An unsent replacement was superseded by a newer submission.
final class MutationSupersededException implements Exception {
  const MutationSupersededException();

  @override
  String toString() => 'Mutation invocation superseded by a newer value.';
}

/// The form or auth identity owning this queued write was released.
final class MutationCancelledException implements Exception {
  const MutationCancelledException();

  @override
  String toString() => 'Queued mutation cancelled.';
}

/// Keeps one write in flight and the newest unsent replacement.
final class LatestMutationQueue<Result> {
  LatestMutationQueue(this.client);

  final convex.ConvexClient client;
  _WriteBatch<Result>? _batch;
  bool _disposed = false;

  Future<Result> submit({
    required Future<Result> Function() Function() prepare,
    required convex.OptimisticUpdate? optimisticUpdate,
    required Future<Result> Function(Future<Result> Function()) track,
  }) {
    if (_batch case final batch? when !_isCurrent(batch)) {
      _release(batch);
    }
    if (_disposed) return Future.error(const MutationCancelledException());

    final batch = _batch ??= _WriteBatch(client.queryIdentityGeneration);
    final revision = batch.revision;
    final write = _Write(prepare, optimisticUpdate);
    batch.submissions.add(write);
    // Applying an overlay can synchronously notify a listener that submits
    // again. Drain those submissions in order before starting another write.
    if (batch.preparing) return write.completer.future;
    _prepare(batch);
    if (!_isCurrent(batch)) {
      if (identical(_batch, batch)) _release(batch);
    } else if (!batch.started) {
      if (batch.pending != null) {
        batch.started = true;
        _track(batch, track).ignore();
      } else {
        final reportFailure = batch.revision == revision;
        _release(batch);
        if (reportFailure) track(() => write.completer.future).ignore();
      }
    }
    return write.completer.future;
  }

  void _prepare(_WriteBatch<Result> batch) {
    batch.preparing = true;
    try {
      while (_isCurrent(batch) && batch.submissions.isNotEmpty) {
        final write = batch.submissions.removeFirst();
        final revision = batch.revision;
        try {
          write.send = write.prepare();
          _applyOverlay(batch, write.update, revision);
          if (!_isCurrent(batch) || revision != batch.revision) {
            throw const MutationCancelledException();
          }
          batch.pending?.completer.completeError(
            const MutationSupersededException(),
          );
          batch.pending = write;
        } on Object catch (error, stackTrace) {
          write.completer.completeError(error, stackTrace);
        }
      }
    } finally {
      batch.preparing = false;
    }
  }

  void _applyOverlay(
    _WriteBatch<Result> batch,
    convex.OptimisticUpdate? update,
    int revision,
  ) {
    final previous = batch.overlay;
    if (update == null) {
      batch.overlay = null;
      previous?.dispose();
    } else if (previous != null) {
      previous.replace(update);
    } else {
      final created = client.createOptimisticUpdate(update);
      if (_isCurrent(batch) && revision == batch.revision) {
        batch.overlay = created;
      } else {
        created.dispose();
      }
    }
  }

  Future<void> _track(
    _WriteBatch<Result> batch,
    Future<Result> Function(Future<Result> Function()) track,
  ) async {
    try {
      await track(() => _drain(batch));
    } on Object {
      // A tracker can fail before invoking the drain, for example if the
      // container has already been disposed.
      if (identical(_batch, batch)) _release(batch);
    }
  }

  Future<Result> _drain(_WriteBatch<Result> batch) async {
    try {
      while (_isCurrent(batch) && batch.pending != null) {
        final write = batch.pending!;
        batch.pending = null;
        try {
          final result = await write.send();
          write.completer.complete(result);
          if (_isCurrent(batch) && batch.pending == null) return result;
        } on Object catch (error, stackTrace) {
          write.completer.completeError(error, stackTrace);
          if (_isCurrent(batch) && batch.pending == null) rethrow;
        }
      }
      throw const MutationCancelledException();
    } finally {
      if (identical(_batch, batch)) _release(batch);
    }
  }

  bool _isCurrent(_WriteBatch<Result> batch) =>
      identical(_batch, batch) &&
      batch.identity == client.queryIdentityGeneration;

  /// Drops unsent work as soon as the form loses its last listener.
  void cancelPending() {
    if (_batch case final batch?) _cancelPending(batch);
  }

  void dispose() {
    _disposed = true;
    if (_batch case final batch?) _release(batch);
  }

  void _release(_WriteBatch<Result> batch) {
    _batch = null;
    _cancelPending(batch);
  }

  void _cancelPending(_WriteBatch<Result> batch) {
    batch.revision++;
    batch.pending?.completer.completeError(const MutationCancelledException());
    batch.pending = null;
    while (batch.submissions.isNotEmpty) {
      batch.submissions.removeFirst().completer.completeError(
        const MutationCancelledException(),
      );
    }
    final overlay = batch.overlay;
    batch.overlay = null;
    overlay?.dispose();
  }
}

final class _WriteBatch<Result> {
  _WriteBatch(this.identity);

  final int identity;
  final submissions = Queue<_Write<Result>>();
  _Write<Result>? pending;
  convex.OptimisticUpdateHandle? overlay;
  bool preparing = false;
  bool started = false;
  int revision = 0;
}

final class _Write<Result> {
  _Write(this.prepare, this.update) {
    completer.future.ignore();
  }

  final Future<Result> Function() Function() prepare;
  late final Future<Result> Function() send;
  final convex.OptimisticUpdate? update;
  final completer = Completer<Result>();
}
