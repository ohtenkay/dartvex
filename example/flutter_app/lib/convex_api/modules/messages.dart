// GENERATED CODE - DO NOT MODIFY BY HAND.
// ignore_for_file: type=lint, unused_element, unused_import, unused_local_variable

import '../runtime.dart';
import '../schema.dart';

import 'package:dartvex/dartvex.dart';

class MessagesApi {
  const MessagesApi(this._client);

  final ConvexFunctionCaller _client;

  Future<double> clearPrivate({OptimisticUpdate? optimisticUpdate}) async {
    final raw$ = await _client.mutate(
      'messages:clearPrivate',
      const <String, dynamic>{},
      optimisticUpdate,
    );
    return expectDouble(raw$, label: 'ClearPrivateResult');
  }

  ConvexMutationReference<NoArgs, double> get clearPrivateMutation =>
      clearPrivateMutationReference;

  Future<double> clearPublicMessages({
    OptimisticUpdate? optimisticUpdate,
  }) async {
    final raw$ = await _client.mutate(
      'messages:clearPublicMessages',
      const <String, dynamic>{},
      optimisticUpdate,
    );
    return expectDouble(raw$, label: 'ClearPublicMessagesResult');
  }

  ConvexMutationReference<NoArgs, double> get clearPublicMessagesMutation =>
      clearPublicMessagesMutationReference;

  Future<double> countPublic() async {
    final raw$ = await _client.query(
      'messages:countPublic',
      const <String, dynamic>{},
    );
    return expectDouble(raw$, label: 'CountPublicResult');
  }

  TypedConvexSubscription<double> countPublicSubscribe() {
    final subscription$ = _client.subscribe(
      'messages:countPublic',
      const <String, dynamic>{},
    );
    return TypedConvexSubscription<double>(
      subscription$,
      subscription$.stream.map(
        (event$) => typedQueryResult<double>(
          event$,
          (raw$) => expectDouble(raw$, label: 'CountPublicResult'),
          'messages:countPublic',
        ),
      ),
    );
  }

  ConvexQueryReference<NoArgs, double> get countPublicQuery =>
      countPublicQueryReference;

  Future<Null> failingSend({
    required String author,
    required String text,
    OptimisticUpdate? optimisticUpdate,
  }) async {
    await _client.mutate(
      'messages:failingSend',
      _encodeFailingSendArgs((author: author, text: text)),
      optimisticUpdate,
    );
    return null;
  }

  ConvexMutationReference<FailingSendArgs, void> get failingSendMutation =>
      failingSendMutationReference;

  Future<List<ListPrivateResultItem>> listPrivate() async {
    final raw$ = await _client.query(
      'messages:listPrivate',
      const <String, dynamic>{},
    );
    return expectList(
      raw$,
      label: 'ListPrivateResult',
    ).map((item) => _decodeListPrivateResultItem(item)).toList();
  }

  TypedConvexSubscription<List<ListPrivateResultItem>> listPrivateSubscribe() {
    final subscription$ = _client.subscribe(
      'messages:listPrivate',
      const <String, dynamic>{},
    );
    return TypedConvexSubscription<List<ListPrivateResultItem>>(
      subscription$,
      subscription$.stream.map(
        (event$) => typedQueryResult<List<ListPrivateResultItem>>(
          event$,
          (raw$) => expectList(
            raw$,
            label: 'ListPrivateResult',
          ).map((item) => _decodeListPrivateResultItem(item)).toList(),
          'messages:listPrivate',
        ),
      ),
    );
  }

  ConvexQueryReference<NoArgs, List<ListPrivateResultItem>>
  get listPrivateQuery => listPrivateQueryReference;

  Future<List<ListPublicResultItem>> listPublic() async {
    final raw$ = await _client.query(
      'messages:listPublic',
      const <String, dynamic>{},
    );
    return expectList(
      raw$,
      label: 'ListPublicResult',
    ).map((item) => _decodeListPublicResultItem(item)).toList();
  }

  TypedConvexSubscription<List<ListPublicResultItem>> listPublicSubscribe() {
    final subscription$ = _client.subscribe(
      'messages:listPublic',
      const <String, dynamic>{},
    );
    return TypedConvexSubscription<List<ListPublicResultItem>>(
      subscription$,
      subscription$.stream.map(
        (event$) => typedQueryResult<List<ListPublicResultItem>>(
          event$,
          (raw$) => expectList(
            raw$,
            label: 'ListPublicResult',
          ).map((item) => _decodeListPublicResultItem(item)).toList(),
          'messages:listPublic',
        ),
      ),
    );
  }

  ConvexQueryReference<NoArgs, List<ListPublicResultItem>>
  get listPublicQuery => listPublicQueryReference;

  TypedConvexPaginatedQuery<PaginatePublicPageItem> paginatePublic({
    int pageSize = 20,
  }) {
    return TypedConvexPaginatedQuery<PaginatePublicPageItem>(
      _client.paginatedQuery(
        'messages:paginatePublic',
        const <String, dynamic>{},
        pageSize: pageSize,
      ),
      (dynamic raw) => _decodePaginatePublicPageItem(raw),
    );
  }

  ConvexPaginatedQueryReference<NoArgs, PaginatePublicPageItem>
  get paginatePublicPaginatedQuery => paginatePublicPaginatedQueryReference;

  Future<double> seedPublic({OptimisticUpdate? optimisticUpdate}) async {
    final raw$ = await _client.mutate(
      'messages:seedPublic',
      const <String, dynamic>{},
      optimisticUpdate,
    );
    return expectDouble(raw$, label: 'SeedPublicResult');
  }

  ConvexMutationReference<NoArgs, double> get seedPublicMutation =>
      seedPublicMutationReference;

  Future<PrivateMessagesId> sendPrivate({
    Optional<String> author = const Optional.absent(),
    required String text,
    OptimisticUpdate? optimisticUpdate,
  }) async {
    final raw$ = await _client.mutate(
      'messages:sendPrivate',
      _encodeSendPrivateArgs((author: author, text: text)),
      optimisticUpdate,
    );
    return PrivateMessagesId(expectString(raw$, label: 'SendPrivateResult'));
  }

  ConvexMutationReference<SendPrivateArgs, PrivateMessagesId>
  get sendPrivateMutation => sendPrivateMutationReference;

  Future<PublicMessagesId> sendPublic({
    required String author,
    required String text,
    OptimisticUpdate? optimisticUpdate,
  }) async {
    final raw$ = await _client.mutate(
      'messages:sendPublic',
      _encodeSendPublicArgs((author: author, text: text)),
      optimisticUpdate,
    );
    return PublicMessagesId(expectString(raw$, label: 'SendPublicResult'));
  }

  ConvexMutationReference<SendPublicArgs, PublicMessagesId>
  get sendPublicMutation => sendPublicMutationReference;
}

typedef FailingSendArgs = ({String author, String text});

Map<String, dynamic> _encodeFailingSendArgs(FailingSendArgs value$) {
  final (author: author, text: text) = value$;
  return <String, dynamic>{'author': author, 'text': text};
}

FailingSendArgs _decodeFailingSendArgs(dynamic raw) {
  final map = expectMap(raw, label: 'FailingSendArgs');
  if (!map.containsKey('author')) {
    throw FormatException(
      'Missing required field "author" for FailingSendArgs',
    );
  }
  if (!map.containsKey('text')) {
    throw FormatException('Missing required field "text" for FailingSendArgs');
  }
  return (
    author: expectString(map['author'], label: 'FailingSendArgsAuthor'),
    text: expectString(map['text'], label: 'FailingSendArgsText'),
  );
}

typedef ListPrivateResultItem = ({
  double creationTime,
  PrivateMessagesId id,
  String author,
  String text,
  String tokenIdentifier,
});

Map<String, dynamic> _encodeListPrivateResultItem(
  ListPrivateResultItem value$,
) {
  final (
    creationTime: creationTime,
    id: id,
    author: author,
    text: text,
    tokenIdentifier: tokenIdentifier,
  ) = value$;
  return <String, dynamic>{
    '_creationTime': creationTime,
    '_id': id.value,
    'author': author,
    'text': text,
    'tokenIdentifier': tokenIdentifier,
  };
}

ListPrivateResultItem _decodeListPrivateResultItem(dynamic raw) {
  final map = expectMap(raw, label: 'ListPrivateResultItem');
  if (!map.containsKey('_creationTime')) {
    throw FormatException(
      'Missing required field "_creationTime" for ListPrivateResultItem',
    );
  }
  if (!map.containsKey('_id')) {
    throw FormatException(
      'Missing required field "_id" for ListPrivateResultItem',
    );
  }
  if (!map.containsKey('author')) {
    throw FormatException(
      'Missing required field "author" for ListPrivateResultItem',
    );
  }
  if (!map.containsKey('text')) {
    throw FormatException(
      'Missing required field "text" for ListPrivateResultItem',
    );
  }
  if (!map.containsKey('tokenIdentifier')) {
    throw FormatException(
      'Missing required field "tokenIdentifier" for ListPrivateResultItem',
    );
  }
  return (
    creationTime: expectDouble(
      map['_creationTime'],
      label: 'ListPrivateResultItemCreationTime',
    ),
    id: PrivateMessagesId(
      expectString(map['_id'], label: 'ListPrivateResultItemId'),
    ),
    author: expectString(map['author'], label: 'ListPrivateResultItemAuthor'),
    text: expectString(map['text'], label: 'ListPrivateResultItemText'),
    tokenIdentifier: expectString(
      map['tokenIdentifier'],
      label: 'ListPrivateResultItemTokenIdentifier',
    ),
  );
}

typedef ListPublicResultItem = ({
  double creationTime,
  PublicMessagesId id,
  String author,
  String text,
});

Map<String, dynamic> _encodeListPublicResultItem(ListPublicResultItem value$) {
  final (creationTime: creationTime, id: id, author: author, text: text) =
      value$;
  return <String, dynamic>{
    '_creationTime': creationTime,
    '_id': id.value,
    'author': author,
    'text': text,
  };
}

ListPublicResultItem _decodeListPublicResultItem(dynamic raw) {
  final map = expectMap(raw, label: 'ListPublicResultItem');
  if (!map.containsKey('_creationTime')) {
    throw FormatException(
      'Missing required field "_creationTime" for ListPublicResultItem',
    );
  }
  if (!map.containsKey('_id')) {
    throw FormatException(
      'Missing required field "_id" for ListPublicResultItem',
    );
  }
  if (!map.containsKey('author')) {
    throw FormatException(
      'Missing required field "author" for ListPublicResultItem',
    );
  }
  if (!map.containsKey('text')) {
    throw FormatException(
      'Missing required field "text" for ListPublicResultItem',
    );
  }
  return (
    creationTime: expectDouble(
      map['_creationTime'],
      label: 'ListPublicResultItemCreationTime',
    ),
    id: PublicMessagesId(
      expectString(map['_id'], label: 'ListPublicResultItemId'),
    ),
    author: expectString(map['author'], label: 'ListPublicResultItemAuthor'),
    text: expectString(map['text'], label: 'ListPublicResultItemText'),
  );
}

typedef PaginatePublicPageItem = ({
  double creationTime,
  PublicMessagesId id,
  String author,
  String text,
});

Map<String, dynamic> _encodePaginatePublicPageItem(
  PaginatePublicPageItem value$,
) {
  final (creationTime: creationTime, id: id, author: author, text: text) =
      value$;
  return <String, dynamic>{
    '_creationTime': creationTime,
    '_id': id.value,
    'author': author,
    'text': text,
  };
}

PaginatePublicPageItem _decodePaginatePublicPageItem(dynamic raw) {
  final map = expectMap(raw, label: 'PaginatePublicPageItem');
  if (!map.containsKey('_creationTime')) {
    throw FormatException(
      'Missing required field "_creationTime" for PaginatePublicPageItem',
    );
  }
  if (!map.containsKey('_id')) {
    throw FormatException(
      'Missing required field "_id" for PaginatePublicPageItem',
    );
  }
  if (!map.containsKey('author')) {
    throw FormatException(
      'Missing required field "author" for PaginatePublicPageItem',
    );
  }
  if (!map.containsKey('text')) {
    throw FormatException(
      'Missing required field "text" for PaginatePublicPageItem',
    );
  }
  return (
    creationTime: expectDouble(
      map['_creationTime'],
      label: 'PaginatePublicPageItemCreationTime',
    ),
    id: PublicMessagesId(
      expectString(map['_id'], label: 'PaginatePublicPageItemId'),
    ),
    author: expectString(map['author'], label: 'PaginatePublicPageItemAuthor'),
    text: expectString(map['text'], label: 'PaginatePublicPageItemText'),
  );
}

typedef SendPrivateArgs = ({Optional<String> author, String text});

Map<String, dynamic> _encodeSendPrivateArgs(SendPrivateArgs value$) {
  final (author: author, text: text) = value$;
  return <String, dynamic>{
    if (author.isDefined) 'author': author.value,
    'text': text,
  };
}

SendPrivateArgs _decodeSendPrivateArgs(dynamic raw) {
  final map = expectMap(raw, label: 'SendPrivateArgs');
  if (!map.containsKey('text')) {
    throw FormatException('Missing required field "text" for SendPrivateArgs');
  }
  return (
    author: map.containsKey('author')
        ? Optional.of(
            expectString(map['author'], label: 'SendPrivateArgsAuthor'),
          )
        : const Optional.absent(),
    text: expectString(map['text'], label: 'SendPrivateArgsText'),
  );
}

typedef SendPublicArgs = ({String author, String text});

Map<String, dynamic> _encodeSendPublicArgs(SendPublicArgs value$) {
  final (author: author, text: text) = value$;
  return <String, dynamic>{'author': author, 'text': text};
}

SendPublicArgs _decodeSendPublicArgs(dynamic raw) {
  final map = expectMap(raw, label: 'SendPublicArgs');
  if (!map.containsKey('author')) {
    throw FormatException('Missing required field "author" for SendPublicArgs');
  }
  if (!map.containsKey('text')) {
    throw FormatException('Missing required field "text" for SendPublicArgs');
  }
  return (
    author: expectString(map['author'], label: 'SendPublicArgsAuthor'),
    text: expectString(map['text'], label: 'SendPublicArgsText'),
  );
}

final ConvexMutationReference<NoArgs, double> clearPrivateMutationReference =
    ConvexMutationReference(
      name: 'messages:clearPrivate',
      encode: (args) => const <String, dynamic>{},
      decode: (raw) => expectDouble(raw, label: 'ClearPrivateResult'),
    );

final ConvexMutationReference<NoArgs, double>
clearPublicMessagesMutationReference = ConvexMutationReference(
  name: 'messages:clearPublicMessages',
  encode: (args) => const <String, dynamic>{},
  decode: (raw) => expectDouble(raw, label: 'ClearPublicMessagesResult'),
);

final ConvexQueryReference<NoArgs, double> countPublicQueryReference =
    ConvexQueryReference(
      name: 'messages:countPublic',
      encode: (args) => const <String, dynamic>{},
      decodeArgs: (raw) => const NoArgs(),
      decode: (raw) => expectDouble(raw, label: 'CountPublicResult'),
      encodeResult: (value) => value,
    );

final ConvexMutationReference<FailingSendArgs, void>
failingSendMutationReference = ConvexMutationReference(
  name: 'messages:failingSend',
  encode: (args) => _encodeFailingSendArgs(args),
  decode: (raw) => null,
);

final ConvexQueryReference<NoArgs, List<ListPrivateResultItem>>
listPrivateQueryReference = ConvexQueryReference(
  name: 'messages:listPrivate',
  encode: (args) => const <String, dynamic>{},
  decodeArgs: (raw) => const NoArgs(),
  decode: (raw) => expectList(
    raw,
    label: 'ListPrivateResult',
  ).map((item) => _decodeListPrivateResultItem(item)).toList(),
  encodeResult: (value) =>
      value.map((item) => _encodeListPrivateResultItem(item)).toList(),
);

final ConvexQueryReference<NoArgs, List<ListPublicResultItem>>
listPublicQueryReference = ConvexQueryReference(
  name: 'messages:listPublic',
  encode: (args) => const <String, dynamic>{},
  decodeArgs: (raw) => const NoArgs(),
  decode: (raw) => expectList(
    raw,
    label: 'ListPublicResult',
  ).map((item) => _decodeListPublicResultItem(item)).toList(),
  encodeResult: (value) =>
      value.map((item) => _encodeListPublicResultItem(item)).toList(),
);

final ConvexPaginatedQueryReference<NoArgs, PaginatePublicPageItem>
paginatePublicPaginatedQueryReference = ConvexPaginatedQueryReference(
  name: 'messages:paginatePublic',
  encode: (args) => const <String, dynamic>{},
  decodeItem: (raw) => _decodePaginatePublicPageItem(raw),
);

final ConvexMutationReference<NoArgs, double> seedPublicMutationReference =
    ConvexMutationReference(
      name: 'messages:seedPublic',
      encode: (args) => const <String, dynamic>{},
      decode: (raw) => expectDouble(raw, label: 'SeedPublicResult'),
    );

final ConvexMutationReference<SendPrivateArgs, PrivateMessagesId>
sendPrivateMutationReference = ConvexMutationReference(
  name: 'messages:sendPrivate',
  encode: (args) => _encodeSendPrivateArgs(args),
  decode: (raw) =>
      PrivateMessagesId(expectString(raw, label: 'SendPrivateResult')),
);

final ConvexMutationReference<SendPublicArgs, PublicMessagesId>
sendPublicMutationReference = ConvexMutationReference(
  name: 'messages:sendPublic',
  encode: (args) => _encodeSendPublicArgs(args),
  decode: (raw) =>
      PublicMessagesId(expectString(raw, label: 'SendPublicResult')),
);
