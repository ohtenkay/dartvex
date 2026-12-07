import 'package:dartvex_flutter_runtime/dartvex_flutter_runtime.dart';

/// Compatibility entry point. Flutter registers the runtime plugin directly.
class DartvexFlutterPlugin {
  /// Installs the Dartvex Apple transports.
  static void registerWith() => installCupertinoTransport();
}
