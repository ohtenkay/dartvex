import 'dart:async';

import 'package:dartvex/dartvex.dart';
import 'package:dartvex_riverpod/dartvex_riverpod.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

void main() {
  late _RecordingClient transport;
  late ConvexClientWithAuth<String> authClient;
  late ProviderContainer container;
  late ConvexMutationBinding<int, int> mutation;

  setUp(() {
    transport = _RecordingClient();
    authClient = transport.withAuth(_AuthProvider());
    container = ProviderContainer(
      overrides: [convexClientProvider.overrideWithValue(authClient)],
    );
    mutation =
        ConvexMutationDefinition(
          const ConvexMutationReference<int, int>(
            name: 'settings:setValue',
            encode: _encodeValue,
            decode: _decodeValue,
          ),
        ).bind(
          Object(),
          mode: ConvexMutationMode.latest,
          optimisticUpdate: (_, value) => transport.optimisticValues.add(value),
        );
    addTearDown(() async {
      container.dispose();
      authClient.dispose();
      await transport.close();
    });
  });

  test(
    'coalesces pending writes and applies optimism through the auth client',
    () async {
      final first = mutation.run(container, 1);
      final superseded = expectLater(
        mutation.run(container, 2),
        throwsA(isA<MutationSupersededException>()),
      );
      final latest = mutation.run(container, 3);

      expect(transport.sentValues, [1]);
      expect(transport.optimisticValues, [1, 2, 3]);
      await superseded;

      transport.responses.removeAt(0).complete(1);
      expect(await first, 1);
      expect(transport.sentValues, [1, 3]);
      transport.responses.removeAt(0).complete(3);
      expect(await latest, 3);
    },
  );

  test('sends a queued write after the last UI listener closes', () async {
    final listener = container.listen(mutation.state, (_, _) {});
    final first = mutation.run(container, 1);
    final latest = expectLater(mutation.run(container, 2), completion(2));

    listener.close();
    await container.pump();
    expect(transport.sentValues, [1]);

    transport.responses.removeAt(0).complete(1);
    expect(await first, 1);
    expect(transport.sentValues, [1, 2]);
    transport.responses.removeAt(0).complete(2);
    await latest;
  });

  test('drops an unsent write when the auth identity changes', () async {
    final first = mutation.run(container, 1);
    final cancelled = expectLater(
      mutation.run(container, 2),
      throwsA(isA<MutationCancelledException>()),
    );

    final previousIdentity = authClient.queryIdentityGeneration;
    await authClient.clearAuth();
    expect(authClient.queryIdentityGeneration, isNot(previousIdentity));

    transport.responses.removeAt(0).complete(1);
    expect(await first, 1);
    await cancelled;
    expect(transport.sentValues, [1]);
  });
}

Map<String, dynamic> _encodeValue(int value) => {'value': value};
int _decodeValue(dynamic value) => value as int;

class _RecordingClient extends ConvexClient {
  _RecordingClient()
    : super(
        'https://test.convex.cloud',
        config: const ConvexClientConfig(connectImmediately: false),
      );

  final sentValues = <int>[];
  final optimisticValues = <int>[];
  final responses = <Completer<int>>[];

  @override
  Future<dynamic> mutate(
    String name, [
    Map<String, dynamic> args = const {},
    OptimisticUpdate? optimisticUpdate,
  ]) {
    sentValues.add(args['value'] as int);
    final response = Completer<int>();
    responses.add(response);
    return response.future;
  }
}

class _AuthProvider extends AuthProvider<String> {
  @override
  String extractIdToken(String authResult) => authResult;

  @override
  Future<String> login({required void Function(String?) onIdToken}) =>
      throw UnimplementedError();

  @override
  Future<String> loginFromCache({required void Function(String?) onIdToken}) =>
      throw UnimplementedError();

  @override
  Future<void> logout() async {}
}
