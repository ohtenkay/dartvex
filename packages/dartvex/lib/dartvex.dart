/// Pure Dart client APIs for communicating with a Convex deployment.
library;

export 'src/auth/auth_client.dart' show ConvexAuthClient;
export 'src/auth/auth_manager.dart' show AuthHandle, AuthTokenFetcher;
export 'src/auth/auth_provider.dart' show AuthProvider, AuthSessionEndedError;
export 'src/auth/auth_state.dart'
    show AuthAuthenticated, AuthLoading, AuthState, AuthUnauthenticated;
export 'src/auth/client_with_auth.dart' show ConvexClientWithAuth;
export 'src/client.dart'
    show
        ConnectionState,
        ConnectionStatus,
        ConvexClient,
        ConvexFunctionCaller,
        ConvexOptimisticMutationClient,
        ConvexSubscription,
        QueryError,
        QueryLoading,
        QueryResult,
        QuerySuccess;
export 'src/config.dart'
    show
        ConvexClientConfig,
        WebSocketAdapterFactory,
        convexSyncApiVersion,
        dartvexVersion;
export 'src/exceptions.dart'
    show
        ConvexException,
        ConvexFileUploadException,
        ConvexFileUploadCancelledException,
        ConvexStorageException;
export 'src/logging.dart' show DartvexLogEvent, DartvexLogger, DartvexLogLevel;
export 'src/mutation.dart' show ConvexMutationReference, NoArgs;
export 'src/query.dart'
    show ConvexQueryReference, ConvexPaginatedQueryReference;
export 'src/storage.dart' show ConvexStorage, ConvexUploadRequest;
export 'src/upload_operation.dart'
    show
        ConvexUpload,
        ConvexUploadSnapshot,
        ConvexUploadStatus,
        ConvexUploadRetry;
export 'src/sync/optimistic_updates.dart'
    show
        OptimisticLocalStore,
        OptimisticQueryEntry,
        OptimisticUpdate,
        OptimisticUpdateHandle;
export 'src/sync/paginated_query.dart'
    show
        ConvexPaginatedQuery,
        ConvexPaginatedResult,
        ConvexPaginationStatus,
        PageInitialResultReader,
        PageSubscriber,
        PageSubscription;
export 'src/sync/remote_query_set.dart'
    show
        StoredQueryError,
        StoredQueryLoading,
        StoredQueryResult,
        StoredQuerySuccess;
export 'src/transport/connectivity.dart' show ConnectivitySignal;
export 'src/watch.dart' show ConvexWatch;
export 'src/transport/http_factory.dart'
    show createDefaultHttpClient, defaultHttpClientFactory;
export 'src/transport/ws_factory.dart'
    show createDefaultWebSocketAdapter, defaultWebSocketAdapterOverride;
export 'src/transport/ws_interface.dart'
    show WebSocketAdapter, WebSocketCloseEvent;
export 'src/transport/ws_manager.dart'
    show TransitionMetrics, TransitionMetricsCallback;
export 'src/typed_optimistic_update.dart'
    show
        TypedOptimisticLocalStore,
        TypedOptimisticQueryEntry,
        TypedOptimisticUpdate,
        bindTypedOptimisticUpdate;
export 'src/values/json_codec.dart'
    show
        ConvexCommitTsPlaceholder,
        convexInt64,
        convexToCanonicalJson,
        convexToJson,
        jsonToConvex;
