/// Flutter platform adapters for the Dartvex client.
library;

export 'src/connectivity.dart' show ConnectivityPlusSignal;
export 'src/live_query_refresh.dart' show LiveQueryRefresh;
export 'src/plugin.dart' show DartvexFlutterRuntimePlugin;
export 'src/transport/cupertino_web_socket_adapter_stub.dart'
    if (dart.library.io) 'src/transport/cupertino_web_socket_adapter.dart'
    show installCupertinoTransport;
