import 'package:dartvex/dartvex.dart';
import 'package:riverpod/riverpod.dart';

/// Override with the application's authenticated Convex client.
final convexClientProvider = Provider<ConvexFunctionCaller>((ref) {
  throw StateError(
    'Override convexClientProvider with an authenticated Convex client.',
  );
});
