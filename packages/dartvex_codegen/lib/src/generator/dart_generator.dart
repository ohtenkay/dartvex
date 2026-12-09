import 'package:dart_style/dart_style.dart';

import '../spec/function_spec.dart';
import '../spec/schema_spec.dart';
import '../types/schema_type_registry.dart';
import '../types/tagged_union_registry.dart';
import '../types/type_mapper.dart';
import '../types/union_metadata.dart';
import 'imports.dart';
import 'naming.dart';
import 'string_literals.dart';

/// File header added to every generated Dart binding.
const generatedFileHeader = '// GENERATED CODE - DO NOT MODIFY BY HAND.';

/// Analyzer suppressions emitted below the header of every generated file.
///
/// Generated bindings legitimately contain members a given consumer never
/// references (every object type ships both an encode and a decode helper,
/// and every module imports the shared runtime and schema), and consumers'
/// lint sets vary; without this line `dart analyze` fails on unused-element
/// warnings in projects that do not exclude the generated directory.
const generatedFileIgnores =
    '// ignore_for_file: type=lint, unused_element, unused_import, '
    'unused_local_variable';

/// Result of a single code generation pass.
class GeneratedOutput {
  /// Creates generated output metadata.
  const GeneratedOutput({required this.files, required this.warnings});

  /// Generated file contents keyed by relative output path.
  final Map<String, String> files;

  /// Non-fatal warnings emitted while generating types or modules.
  final List<String> warnings;
}

/// Thrown when generated Dart source cannot be emitted safely.
class GenerationException implements Exception {
  /// Creates a generation error.
  GenerationException(this.message);

  /// Human-readable failure details.
  final String message;

  @override
  String toString() => message;
}

/// Generates typed Dart API bindings from a Convex function spec.
class DartGenerator {
  /// Creates a generator with optional naming overrides and client import path.
  DartGenerator({
    Naming? naming,
    this.clientImport = 'package:dartvex/dartvex.dart',
    this.schema,
    this.discriminator = 'kind',
    this.generateFlutterWidgets = false,
    this.generateRiverpod = false,
    this.generateRiverpodMutations = false,
  }) : _naming = naming ?? const Naming();

  final Naming _naming;

  /// The import used for the generated runtime client dependency in modules.
  final String clientImport;
  static const _riverpodImport =
      'package:dartvex_riverpod/dartvex_riverpod.dart';

  /// Optional Convex schema used to discover reusable union types.
  final SchemaSpec? schema;

  /// Required string-literal field used by discriminated object unions.
  final String discriminator;

  /// Whether to emit typed Flutter query and mutation widgets.
  final bool generateFlutterWidgets;

  /// Whether to emit Riverpod providers for live and paginated queries.
  final bool generateRiverpod;

  /// Whether to emit bindings for Riverpod's experimental mutations.
  final bool generateRiverpodMutations;

  SchemaTypeRegistry? _schemaTypes;
  UnionMetadataRegistry? _unionMetadata;
  Set<String> _externalTypeNames = const <String>{};

  /// Generates the runtime, API modules, and schema types for [spec].
  GeneratedOutput generate(FunctionsSpec spec) {
    final warnings = <String>[...spec.warnings, ...?schema?.warnings];
    _schemaTypes =
        schema == null
            ? null
            : SchemaTypeRegistry.fromSchema(
              schema!,
              discriminator: discriminator,
              naming: _naming,
            );
    _unionMetadata = UnionMetadataRegistry(
      schema?.unionMetadata ?? const [],
      discriminator: discriminator,
      naming: _naming,
    );
    final root = _buildTree(spec, warnings);
    final tableIdClassNames = _resolveTableIdClassNames(
      _collectTableNames(root),
    );
    final taggedUnions = TaggedUnionRegistry(
      [
        for (final function in spec.publicFunctions) ...[
          if (function.args is ConvexObjectType) function.args,
          function.returns,
        ],
        for (final sharedType
            in _schemaTypes?.types ?? const <SharedSchemaType>[])
          sharedType.type,
      ],
      discriminator: discriminator,
      naming: _naming,
      schemaTypes: _schemaTypes,
    );
    final files = <String, String>{};
    final riverpodPaths = <String>[];
    final riverpodMutationPaths = <String>[];

    files['runtime.dart'] = _formatOrThrow(_buildRuntimeFile(), 'runtime.dart');

    final sharedTypes = _renderSharedTypes(
      tableIdClassNames,
      taggedUnions,
      warnings,
    );
    if (sharedTypes != null) {
      files['types.dart'] = _formatOrThrow(sharedTypes, 'types.dart');
    }

    for (final node in _flattenNodes(root)) {
      final isRoot = node.pathSegments.isEmpty;
      final filePath = isRoot ? 'api.dart' : _moduleFilePath(node);
      final typeContext = TypeRenderContext(
        naming: _naming,
        tableIdClassNames: tableIdClassNames,
        schemaTypes: _schemaTypes,
        unionMetadata: _unionMetadata,
        discriminator: discriminator,
        externalTypeNames: _externalTypeNames,
        taggedUnions: taggedUnions,
      );
      final riverpodDeclarations = <String>[];
      final riverpodMutationDeclarations = <String>[];
      files[filePath] = _formatOrThrow(
        _renderNode(
          node,
          isRoot: isRoot,
          typeContext: typeContext,
          riverpodDeclarations: riverpodDeclarations,
          riverpodMutationDeclarations: riverpodMutationDeclarations,
        ),
        filePath,
      );
      if (riverpodDeclarations.isNotEmpty) {
        final providerPath =
            isRoot
                ? 'riverpod/root.dart'
                : 'riverpod/queries/${node.pathSegments.join('/')}.dart';
        files[providerPath] = _formatOrThrow(
          _renderRiverpodModule(
            providerPath,
            filePath,
            riverpodDeclarations,
            usesTypedData: typeContext.usesTypedData,
          ),
          providerPath,
        );
        riverpodPaths.add(providerPath.substring('riverpod/'.length));
      }
      if (riverpodMutationDeclarations.isNotEmpty) {
        final mutationPath =
            isRoot
                ? 'riverpod/mutation_root.dart'
                : 'riverpod/mutations/${node.pathSegments.join('/')}.dart';
        files[mutationPath] = _formatOrThrow(
          _renderRiverpodModule(
            mutationPath,
            filePath,
            riverpodMutationDeclarations,
            usesTypedData: typeContext.usesTypedData,
            mutations: true,
          ),
          mutationPath,
        );
        riverpodMutationPaths.add(mutationPath.substring('riverpod/'.length));
      }
      if (generateFlutterWidgets &&
          node.functions.any(
            (function) =>
                function.functionType == 'Mutation' ||
                function.functionType == 'Query',
          )) {
        final widgetPath = _widgetFilePath(node);
        files[widgetPath] = _formatOrThrow(
          _renderFlutterWidgets(node, typeContext),
          widgetPath,
        );
      }
      warnings.addAll(typeContext.warnings.toSet());
    }

    final widgetPaths =
        files.keys.where((file) => file.startsWith('widgets/')).toList();
    if (widgetPaths.isNotEmpty) {
      files['widgets.dart'] = _formatOrThrow(
        '$generatedFileHeader\n$generatedFileIgnores\n\n'
            '${widgetPaths.map((file) => "export '$file';").join('\n')}\n',
        'widgets.dart',
      );
    }

    if (generateRiverpod) {
      files['riverpod/bindings.dart'] = _formatOrThrow(
        _renderRiverpodBindings(),
        'riverpod/bindings.dart',
      );
      files['riverpod/providers.dart'] = _formatOrThrow(
        '$generatedFileHeader\n$generatedFileIgnores\n\n'
            "export '$_riverpodImport' show LiveQueryProvider, convexClientProvider;\n"
            "export 'bindings.dart' show convexApiProvider, "
            "PaginatedQueryController, PaginatedQueryProvider;\n"
            '${riverpodPaths.map((file) => "export '$file';").join('\n')}\n',
        'riverpod/providers.dart',
      );
    }
    if (generateRiverpodMutations) {
      files['riverpod/mutations.dart'] = _formatOrThrow(
        '$generatedFileHeader\n$generatedFileIgnores\n\n'
            "export '$_riverpodImport' show convexClientProvider, "
            "ConvexMutationMode, ConvexMutationState, "
            "MutationResultDecodeException, MutationCancelledException, "
            "MutationSupersededException;\n"
            '${riverpodMutationPaths.map((file) => "export '$file';").join('\n')}\n',
        'riverpod/mutations.dart',
      );
    }

    files['schema.dart'] = _formatOrThrow(
      _buildSchemaFile(tableIdClassNames),
      'schema.dart',
    );
    return GeneratedOutput(files: files, warnings: warnings);
  }

  String? _renderSharedTypes(
    Map<String, String> tableIdClassNames,
    TaggedUnionRegistry taggedUnions,
    List<String> warnings,
  ) {
    final schemaTypes = _schemaTypes?.types ?? const <SharedSchemaType>[];
    final endpointUnions = taggedUnions.types;
    if (schemaTypes.isEmpty && endpointUnions.isEmpty) {
      _externalTypeNames = const <String>{};
      return null;
    }
    final context = TypeRenderContext(
      naming: _naming,
      discriminator: discriminator,
      emitCodecs: endpointUnions.isNotEmpty,
      taggedUnions: taggedUnions,
      renderSharedTaggedUnions: true,
      tableIdClassNames: tableIdClassNames,
      schemaTypes: _schemaTypes,
      unionMetadata: _unionMetadata,
    );
    final mapper = TypeMapper(naming: _naming);
    for (final sharedType in schemaTypes) {
      mapper.mapType(
        sharedType.type,
        suggestedName: sharedType.name,
        context: context,
        fieldName: sharedType.fieldName,
        skipSharedType: true,
      );
    }
    for (final sharedUnion in endpointUnions) {
      mapper.mapType(
        ConvexUnionType([
          for (final member in sharedUnion.union.members) member.object,
        ]),
        suggestedName: sharedUnion.name,
        context: context,
        skipSharedType: true,
      );
    }
    warnings.addAll(context.warnings.toSet());
    _externalTypeNames = context.declarationNames;

    final imports =
        ImportManager()
          ..add('./runtime.dart')
          ..add('./schema.dart');
    if (context.usesTypedData) {
      imports.add('dart:typed_data');
    }
    return '${StringBuffer()
      ..writeln(generatedFileHeader)
      ..writeln(generatedFileIgnores)
      ..writeln()
      ..writeln(imports.render())
      ..writeln()
      ..writeln(context.renderDefinitions())}';
  }

  _ModuleNode _buildTree(FunctionsSpec spec, List<String> warnings) {
    final root = _ModuleNode(pathSegments: const <String>[]);
    final publicFunctions =
        spec.publicFunctions.toList()
          ..sort((left, right) => left.identifier.compareTo(right.identifier));

    for (final baseFunction in spec.functions) {
      if (baseFunction is HttpFunctionSpec) {
        warnings.add(
          'Skipping HTTP action ${baseFunction.method} ${baseFunction.path}; '
          'this generator currently targets queries, mutations, and actions.',
        );
      }
    }

    for (final function in publicFunctions) {
      var node = root;
      for (final segment in function.modulePathSegments) {
        _validateModulePathSegment(segment, function.identifier);
        node = node.children.putIfAbsent(
          segment,
          () => _ModuleNode(
            pathSegments: <String>[...node.pathSegments, segment],
          ),
        );
      }
      node.functions.add(function);
    }

    _validateGeneratedMembers(root);
    return root;
  }

  void _validateGeneratedMembers(_ModuleNode root) {
    final riverpodNames = <String, String>{};
    for (final node in _flattenNodes(root)) {
      final members = <String, String>{};
      final className = _naming.moduleClassName(node.pathSegments);

      void addMember(String memberName, String description) {
        final existing = members[memberName];
        if (existing != null) {
          throw NamingException(
            'Generated member name collision in $className: "$memberName" '
            'is used by $existing and $description. Rename one of the '
            'Convex functions or modules.',
          );
        }
        members[memberName] = description;
      }

      for (final child in node.children.values) {
        addMember(
          _naming.moduleGetterName(child.pathSegments.last),
          'module "${child.pathSegments.join('/')}"',
        );
      }
      for (final function in node.functions) {
        final methodName = _naming.methodName(function.functionName);
        addMember(methodName, 'function "${function.identifier}"');
        if (function.functionType == 'Mutation') {
          addMember(
            '${methodName}Mutation',
            'typed mutation reference for "${function.identifier}"',
          );
        }
        final pagination = _detectPagination(function);
        if (function.functionType == 'Query' && pagination == null) {
          addMember(
            '${methodName}Query',
            'typed query reference for "${function.identifier}"',
          );
        }
        if (pagination != null) {
          addMember(
            '${methodName}PaginatedQuery',
            'typed paginated query reference for "${function.identifier}"',
          );
        }
        // Paginated queries emit a single wrapper method, no Subscribe
        // helper; reserving one would reject names that never collide.
        if (function.functionType == 'Query' && pagination == null) {
          addMember(
            '${methodName}Subscribe',
            'subscription helper for "${function.identifier}"',
          );
        }
        final riverpodName = switch (function.functionType) {
          'Query' when generateRiverpod => _riverpodProviderName(
            node,
            methodName,
            paginated: pagination != null,
          ),
          'Mutation' when generateRiverpodMutations => _riverpodMutationName(
            node,
            methodName,
          ),
          _ => null,
        };
        if (riverpodName case final name?) {
          final existing = riverpodNames[name];
          if (existing != null) {
            throw NamingException(
              'Generated Riverpod provider name collision: "$name" is used '
              'by "$existing" and "${function.identifier}". Rename one of '
              'the Convex functions or modules.',
            );
          }
          riverpodNames[name] = function.identifier;
        }
      }
    }
  }

  /// Collects every table referenced by a `v.id(...)` in the public functions
  /// under [root].
  ///
  /// This is a pure walk over the validators: it does not map types, so it
  /// cannot disagree with the renderer about generated type names. Record
  /// keys are skipped because id-typed keys are generated as plain `String`
  /// map keys and never reference an ID class.
  Set<String> _collectTableNames(_ModuleNode root) {
    final tables = <String>{};
    void visit(ConvexType type) {
      switch (type) {
        case ConvexIdType(:final tableName):
          tables.add(tableName);
        case ConvexArrayType(:final value):
          visit(value);
        case ConvexRecordType(:final values):
          visit(values.fieldType);
        case ConvexObjectType(:final value):
          for (final field in value.values) {
            visit(field.fieldType);
          }
        case ConvexUnionType(:final value):
          value.forEach(visit);
        case ConvexAnyType() ||
            ConvexBooleanType() ||
            ConvexStringType() ||
            ConvexNumberType() ||
            ConvexNullType() ||
            ConvexBigIntType() ||
            ConvexCommitTsType() ||
            ConvexFunctionHandleType() ||
            ConvexBytesType() ||
            ConvexLiteralType():
          break;
      }
    }

    for (final sharedType
        in _schemaTypes?.types ?? const <SharedSchemaType>[]) {
      visit(sharedType.type);
    }

    for (final node in _flattenNodes(root)) {
      for (final function in node.functions) {
        visit(function.returns);
        visit(function.args);
      }
    }
    return tables;
  }

  /// Assigns each table its generated `ConvexTableId` subclass name.
  ///
  /// System tables (`_storage`, `_scheduled_functions`) normally keep their
  /// short names (`StorageId`). When one sanitizes to the same class name as
  /// a user table (`storage`), the system table gets a `System` prefix
  /// (`SystemStorageId`) since system tables cannot be renamed. Any other
  /// collision throws a [NamingException].
  Map<String, String> _resolveTableIdClassNames(Set<String> tables) {
    final sortedTables = tables.toList()..sort();
    final byDefaultName = <String, List<String>>{};
    for (final table in sortedTables) {
      (byDefaultName['${_naming.typeName(table)}Id'] ??= <String>[]).add(table);
    }
    final result = <String, String>{};
    for (final table in sortedTables) {
      final defaultName = '${_naming.typeName(table)}Id';
      final group = byDefaultName[defaultName]!;
      final collidesWithUserTable =
          group.length > 1 &&
          table.startsWith('_') &&
          group.any((other) => !other.startsWith('_'));
      result[table] =
          collidesWithUserTable
              ? 'System${_naming.typeName(table)}Id'
              : defaultName;
    }

    final tableByClass = <String, String>{};
    for (final table in sortedTables) {
      final typeName = result[table]!;
      final existingTable = tableByClass[typeName];
      if (existingTable != null) {
        throw NamingException(
          'Generated table ID class name collision: "$typeName" is used by '
          'tables "$existingTable" and "$table". Rename one of the Convex '
          'tables.',
        );
      }
      tableByClass[typeName] = table;
    }
    return result;
  }

  Iterable<_ModuleNode> _flattenNodes(_ModuleNode root) sync* {
    yield root;
    final children =
        root.children.values.toList()..sort(
          (left, right) => left.pathSegments
              .join('/')
              .compareTo(right.pathSegments.join('/')),
        );
    for (final child in children) {
      yield* _flattenNodes(child);
    }
  }

  String _renderNode(
    _ModuleNode node, {
    required bool isRoot,
    required TypeRenderContext typeContext,
    required List<String> riverpodDeclarations,
    required List<String> riverpodMutationDeclarations,
  }) {
    final filePath = isRoot ? 'api.dart' : _moduleFilePath(node);
    final imports =
        ImportManager()
          ..add(clientImport)
          ..add(
            _naming.relativeImport(
              fromFile: filePath,
              targetFile: 'runtime.dart',
            ),
          )
          ..add(
            _naming.relativeImport(
              fromFile: filePath,
              targetFile: 'schema.dart',
            ),
          );

    final childNodes =
        node.children.values.toList()..sort(
          (left, right) =>
              left.pathSegments.last.compareTo(right.pathSegments.last),
        );
    for (final child in childNodes) {
      final target = _moduleFilePath(child);
      imports.add(
        _naming.relativeImport(fromFile: filePath, targetFile: target),
      );
    }

    final rendered = [
      for (final function in node.functions)
        _renderFunction(function, node: node, context: typeContext),
    ];
    riverpodDeclarations.addAll(
      rendered.map((function) => function.riverpodProvider).nonNulls,
    );
    riverpodMutationDeclarations.addAll(
      rendered.map((function) => function.riverpodMutation).nonNulls,
    );
    final methods = [for (final function in rendered) function.methods];

    if (typeContext.usesTypedData) {
      imports.add('dart:typed_data');
    }
    if (typeContext.usedSharedTypeNames.isNotEmpty) {
      imports.add(
        _naming.relativeImport(fromFile: filePath, targetFile: 'types.dart'),
      );
    }

    final buffer =
        StringBuffer()
          ..writeln(generatedFileHeader)
          ..writeln(generatedFileIgnores)
          ..writeln()
          ..writeln(imports.render())
          ..writeln();

    if (isRoot) {
      buffer
        ..writeln("export 'runtime.dart';")
        ..writeln("export 'schema.dart';");
      if (_externalTypeNames.isNotEmpty) {
        buffer.writeln("export 'types.dart';");
      }
      buffer.writeln();
    }

    final className = _naming.moduleClassName(node.pathSegments);
    buffer
      ..writeln('class $className {')
      ..writeln('  const $className(this._client);')
      ..writeln()
      ..writeln('  final ConvexFunctionCaller _client;')
      ..writeln();

    for (final child in childNodes) {
      final childClass = _naming.moduleClassName(child.pathSegments);
      final getterName = _naming.moduleGetterName(child.pathSegments.last);
      buffer.writeln('  $childClass get $getterName => $childClass(_client);');
    }
    if (childNodes.isNotEmpty && methods.isNotEmpty) {
      buffer.writeln();
    }
    for (final method in methods) {
      buffer
        ..writeln(_indent(method.trimRight(), 2))
        ..writeln();
    }
    buffer.writeln('}');

    final definitions = typeContext.renderDefinitions();
    if (definitions.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln(definitions);
    }
    for (final function in rendered) {
      if (function.helpers.isNotEmpty) {
        buffer
          ..writeln()
          ..writeln(function.helpers);
      }
    }
    return '${buffer.toString().trimRight()}\n';
  }

  _RenderedFunction _renderFunction(
    FunctionSpec function, {
    required _ModuleNode node,
    required TypeRenderContext context,
  }) {
    final pagination = _detectPagination(
      function,
      onSkip: context.warnings.add,
    );
    if (pagination != null) {
      return _renderPaginatedQuery(
        function,
        pagination,
        node: node,
        context: context,
      );
    }

    final mapper = TypeMapper(naming: _naming);
    final functionPrefix = _naming.typeName(function.functionName);
    final resultType = mapper.mapType(
      function.returns,
      suggestedName: '${functionPrefix}Result',
      context: context,
    );

    final argsType = function.args;
    final methodName = _naming.methodName(function.functionName);
    final operation = switch (function.functionType) {
      'Query' => 'query',
      'Mutation' => 'mutate',
      'Action' => 'action',
      _ =>
        throw GenerationException(
          'Unsupported function type "${function.functionType}" for '
          '${function.identifier}.',
        ),
    };
    final isMutation = function.functionType == 'Mutation';

    final methodBuffer = StringBuffer();
    var requestArgsExpression = 'const <String, dynamic>{}';
    var referenceArgsType = 'NoArgs';
    var referenceEncodeExpression = 'const <String, dynamic>{}';
    var referenceDecodeArgsExpression = 'const NoArgs()';
    final namedParameters = <String>[];
    final positionalParameters = <String>[];
    final argNames = <String>{};

    if (argsType is ConvexObjectType && argsType.value.isNotEmpty) {
      final argsObject = mapper.mapType(
        argsType,
        suggestedName: '${functionPrefix}Args',
        context: context,
      );
      final fieldNames = mapper.resolveObjectFieldNames(
        argsType.value.keys,
        ownerName: '${functionPrefix}Args',
      );
      final recordAssignments = <String>[];
      for (final entry in argsType.value.entries) {
        final fieldName = fieldNames[entry.key]!;
        argNames.add(fieldName);
        final mappedField = mapper.mapType(
          entry.value.fieldType,
          suggestedName:
              '${functionPrefix}Args'
              '${mapper.fieldTypeSuffix(entry.key, fieldName)}',
          context: context,
          fieldName: entry.key,
        );
        if (entry.value.optional) {
          namedParameters.add(
            'Optional<${mappedField.annotation}> '
            '$fieldName = const Optional.absent()',
          );
        } else {
          namedParameters.add('required ${mappedField.annotation} $fieldName');
        }
        recordAssignments.add('$fieldName: $fieldName');
      }
      requestArgsExpression = argsObject.encode(
        '(${recordAssignments.join(', ')})',
      );
      referenceArgsType = argsObject.annotation;
      referenceEncodeExpression = argsObject.encode('args');
      referenceDecodeArgsExpression = argsObject.decode('raw');
    } else if (argsType is ConvexObjectType && argsType.value.isEmpty) {
      // No arguments.
    } else {
      if (argsType is! ConvexAnyType) {
        // Convex accepts any validator for `args` (for example a union of
        // objects or a record). Such shapes have no named-parameter form, so
        // they take the same untyped map as an unvalidated function.
        context.warnings.add(
          'Function "${function.identifier}" has a non-object top-level args '
          'validator (${argsType.type}); generated with an untyped '
          'Map<String, dynamic> argument.',
        );
      }
      positionalParameters.add(
        'Map<String, dynamic> args = const <String, dynamic>{}',
      );
      requestArgsExpression = 'args';
      argNames.add('args');
      referenceArgsType = 'Map<String, dynamic>';
      referenceEncodeExpression = 'args';
      referenceDecodeArgsExpression = 'raw';
    }

    var optimisticArgument = '';
    var optimisticParameter = '';
    if (isMutation) {
      if (argNames.contains('optimisticUpdate')) {
        context.warnings.add(
          'Function "${function.identifier}" has an argument that collides '
          'with the generated "optimisticUpdate" parameter; generated without '
          'optimistic update support.',
        );
      } else {
        // Optimistic updates are forwarded positionally, matching
        // ConvexClient.mutate(name, [args, optimisticUpdate]).
        optimisticArgument = ', optimisticUpdate';
        optimisticParameter = 'OptimisticUpdate? optimisticUpdate';
      }
    }

    String renderSignature({required bool includeOptimistic}) {
      final optimistic = <String>[
        if (includeOptimistic && optimisticParameter.isNotEmpty)
          optimisticParameter,
      ];
      if (positionalParameters.isNotEmpty) {
        final positional = <String>[...positionalParameters, ...optimistic];
        return '[${positional.join(', ')}]';
      }
      final named = <String>[...namedParameters, ...optimistic];
      return named.isEmpty ? '' : '{${named.join(', ')}}';
    }

    final functionNameLiteral = dartSingleQuotedString(
      function.convexFunctionName,
    );

    // Generated locals carry a `$` suffix: sanitized Convex argument names can
    // never contain `$`, so a user argument named `raw`, `subscription`, or
    // `query` cannot collide with (and shadow) a generated local.
    methodBuffer
      ..write('Future<${resultType.annotation}> $methodName(')
      ..write(renderSignature(includeOptimistic: true))
      ..writeln(') async {');
    final decodeExpression = resultType.decode(r'raw$');
    final call =
        '_client.$operation($functionNameLiteral, '
        '$requestArgsExpression$optimisticArgument)';
    if (decodeExpression == 'null') {
      // A `v.null()` return needs no decode; skip the binding so the
      // generated method does not hold an unused local.
      methodBuffer
        ..writeln('  await $call;')
        ..writeln('  return null;')
        ..writeln('}');
    } else {
      methodBuffer
        ..writeln('  final raw\$ = await $call;')
        ..writeln('  return $decodeExpression;')
        ..writeln('}');
    }

    if (function.functionType == 'Query') {
      final annotation = resultType.annotation;
      // Decoding happens inside typedQueryResult (runtime.dart), which turns
      // a decode failure into a TypedQueryError instead of a stream error.
      methodBuffer
        ..writeln()
        ..write('TypedConvexSubscription<$annotation> ${methodName}Subscribe(')
        ..write(renderSignature(includeOptimistic: false))
        ..writeln(') {')
        ..writeln(
          '  final subscription\$ = _client.subscribe('
          '$functionNameLiteral, $requestArgsExpression);',
        )
        ..writeln('  return TypedConvexSubscription<$annotation>(')
        ..writeln('    subscription\$,')
        ..writeln('    subscription\$.stream.map(')
        ..writeln(
          '      (event\$) => typedQueryResult<$annotation>(event\$, '
          '(raw\$) => $decodeExpression, $functionNameLiteral),',
        )
        ..writeln('    ),')
        ..writeln('  );')
        ..writeln('}');
    }

    final helperBuffer = StringBuffer();
    if (function.functionType == 'Query') {
      final referenceName = '${methodName}QueryReference';
      methodBuffer
        ..writeln()
        ..writeln(
          'ConvexQueryReference<$referenceArgsType, '
          '${resultType.annotation}> get ${methodName}Query =>',
        )
        ..writeln('    $referenceName;');
      helperBuffer
        ..writeln(
          'final ConvexQueryReference<$referenceArgsType, '
          '${resultType.annotation}> $referenceName = ConvexQueryReference(',
        )
        ..writeln(
          '      name: ${dartSingleQuotedString(function.convexFunctionName)},',
        )
        ..writeln('      encode: (args) => $referenceEncodeExpression,')
        ..writeln('      decodeArgs: (raw) => $referenceDecodeArgsExpression,')
        ..writeln('      decode: (raw) => ${resultType.decode('raw')},')
        ..writeln(
          '      encodeResult: (value) => ${resultType.encode('value')},',
        )
        ..writeln('    );');
    }

    String? riverpodMutation;
    if (isMutation) {
      final mutationResultType =
          resultType.annotation == 'Null' ? 'void' : resultType.annotation;
      final referenceName = '${methodName}MutationReference';
      methodBuffer
        ..writeln()
        ..writeln(
          'ConvexMutationReference<$referenceArgsType, '
          '$mutationResultType> get ${methodName}Mutation =>',
        )
        ..writeln('    $referenceName;');
      helperBuffer
        ..writeln(
          'final ConvexMutationReference<$referenceArgsType, '
          '$mutationResultType> $referenceName = ConvexMutationReference(',
        )
        ..writeln(
          '      name: ${dartSingleQuotedString(function.convexFunctionName)},',
        )
        ..writeln('      encode: (args) => $referenceEncodeExpression,')
        ..writeln('      decode: (raw) => ${resultType.decode('raw')},')
        ..writeln('    );');
      if (generateRiverpodMutations) {
        riverpodMutation = _renderRiverpodMutation(
          node: node,
          methodName: methodName,
          argsType: referenceArgsType,
          resultType: mutationResultType,
          namedParameters: namedParameters,
          positionalParameters: positionalParameters,
          argNames: argNames,
        );
      }
    }

    return _RenderedFunction(
      methods: methodBuffer.toString(),
      helpers: helperBuffer.toString(),
      riverpodMutation: riverpodMutation,
      riverpodProvider:
          generateRiverpod && function.functionType == 'Query'
              ? _renderRiverpodProvider(
                node: node,
                methodName: methodName,
                resultType: resultType.annotation,
                signature: renderSignature(includeOptimistic: false),
                namedArgs: positionalParameters.isEmpty ? argNames : const {},
              )
              : null,
    );
  }

  String _riverpodProviderName(
    _ModuleNode node,
    String methodName, {
    bool paginated = false,
  }) => _naming.methodName(
    '${node.pathSegments.isEmpty ? 'root' : node.pathSegments.join('_')}'
    '_$methodName${paginated ? '_paginated' : ''}_query_provider',
  );

  String _riverpodMutationName(_ModuleNode node, String methodName) =>
      _naming.methodName(
        '${node.pathSegments.isEmpty ? 'root' : node.pathSegments.join('_')}'
        '_${methodName}_mutation',
      );

  String _renderRiverpodMutation({
    required _ModuleNode node,
    required String methodName,
    required String argsType,
    required String resultType,
    required List<String> namedParameters,
    required List<String> positionalParameters,
    required Set<String> argNames,
  }) {
    final name = _riverpodMutationName(node, methodName);
    final binding = '${_naming.typeName(name)}Binding';
    final hasPositionalArgs = positionalParameters.isNotEmpty;
    final argType = argsType == 'NoArgs' ? r'support$.NoArgs' : argsType;
    final arguments =
        hasPositionalArgs
            ? 'args'
            : argNames.isEmpty
            ? r'const support$.NoArgs()'
            : '(${argNames.map((name) => '$name: $name').join(', ')})';
    final signature =
        hasPositionalArgs
            ? ', [${positionalParameters.join(', ')}]'
            : namedParameters.isEmpty
            ? ''
            : ', {${namedParameters.join(', ')}}';
    return '''
final _${name}Definition = support\$.ConvexMutationDefinition(${methodName}MutationReference);

/// Tracks writes for one form or item. Keep the binding for the form's lifetime.
/// Pass a stable key to share submission state across bindings.
$binding $name({
  Object? key,
  support\$.ConvexMutationMode mode = support\$.ConvexMutationMode.single,
  support\$.TypedOptimisticUpdate<$argType>? optimisticUpdate,
}) => $binding._(
  _${name}Definition.bind(
    key ?? Object(),
    mode: mode,
    optimisticUpdate: optimisticUpdate,
  ),
);

final class $binding {
  const $binding._(this._delegate);

  final support\$.ConvexMutationBinding<$argType, $resultType> _delegate;

  support\$.ProviderListenable<support\$.MutationState<$resultType>> get state =>
      _delegate.state;

  Future<$resultType> run(support\$.MutationTarget target\$$signature) =>
      _delegate.run(target\$, $arguments);
}
''';
  }

  String _renderRiverpodProvider({
    required _ModuleNode node,
    required String methodName,
    required String resultType,
    required String signature,
    required Set<String> namedArgs,
  }) {
    final providerName = _riverpodProviderName(node, methodName);
    final reference = '${methodName}QueryReference';
    if (signature.isEmpty) {
      return '''
final $providerName = support\$.liveQuery($reference);
''';
    }
    final arguments =
        namedArgs.isEmpty
            ? 'args'
            : '(${namedArgs.map((name) => '$name: $name').join(', ')})';
    return '''
support\$.LiveQueryProvider<$resultType> $providerName($signature) =>
    _${providerName}Family($arguments);

final _${providerName}Family = support\$.liveQueryFamily($reference);
''';
  }

  String _renderRiverpodModule(
    String filePath,
    String modulePath,
    List<String> declarations, {
    required bool usesTypedData,
    bool mutations = false,
  }) {
    final imports =
        ImportManager()..add(
          _naming.relativeImport(fromFile: filePath, targetFile: 'api.dart'),
        );
    if (modulePath != 'api.dart') {
      imports.add(
        _naming.relativeImport(fromFile: filePath, targetFile: modulePath),
      );
    }
    if (usesTypedData) {
      imports.add('dart:typed_data');
    }
    final supportImport =
        mutations
            ? _riverpodImport
            : _naming.relativeImport(
              fromFile: filePath,
              targetFile: 'riverpod/bindings.dart',
            );
    return '''
$generatedFileHeader
$generatedFileIgnores

${imports.render()}
import '$supportImport' as support\$;

${declarations.join('\n')}
''';
  }

  String _renderRiverpodBindings() => '''
$generatedFileHeader
$generatedFileIgnores

import ${dartSingleQuotedString(clientImport)};
import '$_riverpodImport' as support;

import '../api.dart';

export '$_riverpodImport'
    show LiveQueryProvider, NoArgs, liveQuery, liveQueryFamily;

/// The generated API for the application client.
final convexApiProvider = support.Provider<ConvexApi>(
  (ref) => ConvexApi(ref.watch(support.convexClientProvider)),
);

typedef PaginatedQueryProvider<T> =
    support.PaginatedQueryProvider<TypedConvexPaginatedResult<T>>;

typedef PaginatedQueryController<T> =
    support.PaginatedQueryController<TypedConvexPaginatedResult<T>>;

PaginatedQueryProvider<T> Function(Args, int) paginatedQueryFamily<Args, T>(
  ConvexPaginatedQueryReference<Args, T> reference,
) => support.paginatedQueryFamily(
  reference,
  wrap: (query, decode) {
    final typed = TypedConvexPaginatedQuery(query, decode);
    return (current: () => typed.current, stream: typed.stream);
  },
  status: (snapshot) => snapshot.status,
  failure: (error, previous) => TypedConvexPaginatedResult(
    items: previous?.items ?? const [],
    status: ConvexPaginationStatus.error,
    isDone: false,
    error: error,
    hasPendingWrites: previous?.hasPendingWrites ?? false,
  ),
);
''';

  /// Detects whether [function] is a Convex paginated query and, if so, returns
  /// the page element type and the non-`paginationOpts` arguments.
  ///
  /// A function paginates when it is a `Query` whose args carry a
  /// `paginationOpts` field (an object with `numItems`/`cursor`, or `any`) and
  /// whose returns is either a `PaginationResult` object (`page` array,
  /// `isDone`, `continueCursor`) or has no validator at all. A returns-less
  /// paginated query still generates a typed wrapper, just over
  /// `Map<String, dynamic>` page items.
  ///
  /// [onSkip] is invoked with a diagnostic when a function that would paginate
  /// is demoted to a plain query method (an argument would collide with the
  /// generated `pageSize` parameter).
  _PaginationInfo? _detectPagination(
    FunctionSpec function, {
    void Function(String warning)? onSkip,
  }) {
    if (function.functionType != 'Query') {
      return null;
    }
    final args = function.args;
    if (args is! ConvexObjectType) {
      return null;
    }
    final paginationOpts = args.value['paginationOpts'];
    if (paginationOpts == null) {
      return null;
    }
    final optsType = paginationOpts.fieldType;
    if (optsType is ConvexObjectType) {
      if (!(optsType.value.containsKey('numItems') &&
          optsType.value.containsKey('cursor'))) {
        return null;
      }
    } else if (optsType is! ConvexAnyType) {
      return null;
    }

    final returns = function.returns;
    final ConvexType? elementType;
    if (returns is ConvexAnyType) {
      // No returns validator: paginate with untyped page items.
      elementType = null;
    } else if (returns is ConvexObjectType) {
      final page = returns.value['page'];
      final pageType = page?.fieldType;
      if (page == null ||
          pageType is! ConvexArrayType ||
          !returns.value.containsKey('isDone') ||
          !returns.value.containsKey('continueCursor')) {
        // Not a PaginationResult shape; fall back to a normal query method.
        return null;
      }
      elementType = pageType.value;
    } else {
      return null;
    }

    final otherArgs = <String, ConvexField>{
      for (final entry in args.value.entries)
        if (entry.key != 'paginationOpts') entry.key: entry.value,
    };
    if (_naming.resolveFieldNames(otherArgs.keys).values.contains('pageSize')) {
      // The paginated wrapper exposes its own `pageSize` parameter; a user
      // argument with that (sanitized) name would declare it twice. Fall back
      // to a plain query method, which still exposes paginationOpts directly.
      onSkip?.call(
        'Function "${function.identifier}" looks paginated but has an '
        'argument that collides with the generated "pageSize" parameter; '
        'generated as a plain query method instead.',
      );
      return null;
    }
    return _PaginationInfo(elementType: elementType, otherArgs: otherArgs);
  }

  _RenderedFunction _renderPaginatedQuery(
    FunctionSpec function,
    _PaginationInfo info, {
    required _ModuleNode node,
    required TypeRenderContext context,
  }) {
    final mapper = TypeMapper(naming: _naming);
    final functionPrefix = _naming.typeName(function.functionName);
    final methodName = _naming.methodName(function.functionName);

    final String elementAnnotation;
    final String elementDecode;
    final elementType = info.elementType;
    if (elementType == null) {
      elementAnnotation = 'Map<String, dynamic>';
      elementDecode = "expectMap(raw, label: '${functionPrefix}PageItem')";
    } else {
      final mappedElement = mapper.mapType(
        elementType,
        suggestedName: '${functionPrefix}PageItem',
        context: context,
      );
      elementAnnotation = mappedElement.annotation;
      elementDecode = mappedElement.decode('raw');
    }

    final argsFields = <String>[];
    final argsMapEntries = <String>[];
    final fieldNames = mapper.resolveObjectFieldNames(
      info.otherArgs.keys,
      ownerName: '${functionPrefix}Args',
    );
    for (final entry in info.otherArgs.entries) {
      final fieldKey = dartSingleQuotedString(entry.key);
      final fieldName = fieldNames[entry.key]!;
      final mappedField = mapper.mapType(
        entry.value.fieldType,
        suggestedName:
            '${functionPrefix}Args'
            '${mapper.fieldTypeSuffix(entry.key, fieldName)}',
        context: context,
        fieldName: entry.key,
      );
      if (entry.value.optional) {
        argsFields.add(
          'Optional<${mappedField.annotation}> '
          '$fieldName = const Optional.absent()',
        );
        argsMapEntries.add(
          'if ($fieldName.isDefined) $fieldKey: '
          "${mappedField.encode('$fieldName.value')},",
        );
      } else {
        argsFields.add('required ${mappedField.annotation} $fieldName');
        argsMapEntries.add('$fieldKey: ${mappedField.encode(fieldName)},');
      }
    }

    var referenceArgsType = 'NoArgs';
    var referenceEncode = 'const <String, dynamic>{}';
    if (info.otherArgs.isNotEmpty) {
      final mappedArgs = mapper.mapType(
        ConvexObjectType(info.otherArgs),
        suggestedName: '${functionPrefix}Args',
        context: context,
      );
      referenceArgsType = mappedArgs.annotation;
      referenceEncode = mappedArgs.encode('args');
    }
    final referenceName = '${methodName}PaginatedQueryReference';
    final signature = <String>[...argsFields, 'int pageSize = 20'].join(', ');
    final argsMap =
        argsMapEntries.isEmpty
            ? 'const <String, dynamic>{}'
            : '<String, dynamic>{${argsMapEntries.join(' ')}}';

    final methodBuffer =
        StringBuffer()
          ..writeln(
            'TypedConvexPaginatedQuery<$elementAnnotation> '
            '$methodName({$signature}) {',
          )
          // No intermediate local: a user argument named `query` must stay
          // referencable inside the args map below.
          ..writeln('  return TypedConvexPaginatedQuery<$elementAnnotation>(')
          ..writeln('    _client.paginatedQuery(')
          ..writeln(
            '      ${dartSingleQuotedString(function.convexFunctionName)},',
          )
          ..writeln('      $argsMap,')
          ..writeln('      pageSize: pageSize,')
          ..writeln('    ),')
          ..writeln('    (dynamic raw) => $elementDecode,')
          ..writeln('  );')
          ..write('}');

    methodBuffer
      ..writeln()
      ..writeln(
        'ConvexPaginatedQueryReference<$referenceArgsType, $elementAnnotation> get ${methodName}PaginatedQuery => $referenceName;',
      );
    final helper = '''
final ConvexPaginatedQueryReference<$referenceArgsType, $elementAnnotation> $referenceName = ConvexPaginatedQueryReference(
  name: ${dartSingleQuotedString(function.convexFunctionName)},
  encode: (args) => $referenceEncode,
  decodeItem: (raw) => $elementDecode,
);
''';
    return _RenderedFunction(
      methods: methodBuffer.toString(),
      helpers: helper,
      riverpodProvider:
          generateRiverpod
              ? _renderRiverpodPaginatedProvider(
                node: node,
                methodName: methodName,
                itemType: elementAnnotation,
                signature: signature,
                argumentNames: fieldNames.values,
                referenceName: referenceName,
              )
              : null,
    );
  }

  String _renderRiverpodPaginatedProvider({
    required _ModuleNode node,
    required String methodName,
    required String itemType,
    required String signature,
    required Iterable<String> argumentNames,
    required String referenceName,
  }) {
    final name = _riverpodProviderName(node, methodName, paginated: true);
    final args =
        argumentNames.isEmpty
            ? r'const support$.NoArgs()'
            : '(${argumentNames.map((name) => '$name: $name').join(', ')})';
    return '''
support\$.PaginatedQueryProvider<$itemType> $name({$signature}) =>
    _${name}Family($args, pageSize);

final _${name}Family = support\$.paginatedQueryFamily($referenceName);
''';
  }

  String _buildSchemaFile(Map<String, String> tableIdClassNames) {
    final sortedTables = tableIdClassNames.keys.toList()..sort();
    final buffer =
        StringBuffer()
          ..writeln(generatedFileHeader)
          ..writeln(generatedFileIgnores)
          ..writeln()
          ..writeln("import 'runtime.dart';")
          ..writeln();

    for (final table in sortedTables) {
      final typeName = tableIdClassNames[table]!;
      buffer
        ..writeln('class $typeName extends ConvexTableId {')
        ..writeln('  const $typeName(super.value);')
        ..writeln()
        ..writeln(
          '  static const String tableName = '
          '${dartSingleQuotedString(table)};',
        )
        ..writeln('}')
        ..writeln();
    }
    return '${buffer.toString().trimRight()}\n';
  }

  String _buildRuntimeFile() {
    return '''
$generatedFileHeader
$generatedFileIgnores

import 'dart:async';
import 'dart:typed_data';

import '$clientImport';${generateRiverpod ? "\nimport '$_riverpodImport' as riverpod;" : ''}

abstract class ConvexTableId {
  const ConvexTableId(this.value);

  final String value;

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType &&
      other is ConvexTableId &&
      other.value == value;

  @override
  int get hashCode => Object.hash(runtimeType, value);

  @override
  String toString() => value;
}

sealed class Optional<T> {
  const Optional();

  const factory Optional.absent() = _OptionalAbsent<T>;
  const factory Optional.of(T value) = _OptionalValue<T>;

  bool get isDefined;
  T get value;
  T? get valueOrNull;
}

class _OptionalAbsent<T> extends Optional<T> {
  const _OptionalAbsent();

  @override
  bool get isDefined => false;

  @override
  T get value => throw StateError('Optional value is absent');

  @override
  T? get valueOrNull => null;

  @override
  bool operator ==(Object other) => other is _OptionalAbsent<T>;

  @override
  int get hashCode => T.hashCode;
}

class _OptionalValue<T> extends Optional<T> {
  const _OptionalValue(this.value);

  @override
  final T value;

  @override
  bool get isDefined => true;

  @override
  T get valueOrNull => value;

  @override
  bool operator ==(Object other) =>
      other is _OptionalValue<T> && other.value == value;

  @override
  int get hashCode => Object.hash(T, value);
}

sealed class TypedQueryResult<T> {
  const TypedQueryResult();
}

class TypedQuerySuccess<T> extends TypedQueryResult<T> {
  const TypedQuerySuccess(
    this.value, {
    this.logLines = const <String>[],
    this.hasPendingWrites = false,
    this.fromCache = false,
  });

  final T value;
  final List<String> logLines;

  /// Whether optimistic updates currently affect [value].
  final bool hasPendingWrites;

  /// Whether [value] is the cached seed of a new subscription: the result
  /// kept after an earlier subscription to the same query was cancelled. It
  /// may be stale; a result confirmed by the server follows.
  final bool fromCache;
}

class TypedQueryLoading<T> extends TypedQueryResult<T> {
  const TypedQueryLoading({this.hasPendingWrites = false});

  final bool hasPendingWrites;
}

class TypedQueryError<T> extends TypedQueryResult<T> {
  const TypedQueryError(
    this.message, {
    this.data,
    this.logLines = const <String>[],
    this.fromCache = false,
  });

  final String message;
  final Object? data;
  final List<String> logLines;

  /// Whether this error is the cached seed of a new subscription (see
  /// [TypedQuerySuccess.fromCache]). A value the bindings fail to decode
  /// keeps the flag of the result it came from.
  final bool fromCache;
}

/// Converts a raw query [event] into a typed result.
///
/// A value that [decode] rejects (for example an enum value added on the
/// server after these bindings were generated) becomes a [TypedQueryError]
/// instead of a stream error, so exhaustive switches over
/// [TypedQueryResult] see every failure.
TypedQueryResult<T> typedQueryResult<T>(
  QueryResult event,
  T Function(dynamic raw) decode,
  String functionName,
) {
  switch (event) {
    case QuerySuccess(
      :final value,
      :final logLines,
      :final hasPendingWrites,
      :final fromCache,
    ):
      final T decoded;
      try {
        decoded = decode(value);
      } catch (error) {
        return TypedQueryError<T>(
          'Failed to decode \$functionName result: \$error',
          data: error,
          logLines: logLines,
          fromCache: fromCache,
        );
      }
      return TypedQuerySuccess<T>(
        decoded,
        logLines: logLines,
        hasPendingWrites: hasPendingWrites,
        fromCache: fromCache,
      );
    case QueryLoading(:final hasPendingWrites):
      return TypedQueryLoading<T>(hasPendingWrites: hasPendingWrites);
    case QueryError(
      :final message,
      :final data,
      :final logLines,
      :final fromCache,
    ):
      return TypedQueryError<T>(
        message,
        data: data,
        logLines: logLines,
        fromCache: fromCache,
      );
  }
}

class TypedConvexSubscription<T> {
  const TypedConvexSubscription(this._delegate, this.stream);

  final ConvexSubscription _delegate;
  final Stream<TypedQueryResult<T>> stream;

  void cancel() {
    _delegate.cancel();
  }
}

class TypedConvexPaginatedResult<T>${generateRiverpod ? ' implements riverpod.PaginatedQueryState' : ''} {
  const TypedConvexPaginatedResult({
    required this.items,
    required this.status,
    required this.isDone,
    this.error,
    this.hasPendingWrites = false,
  });

  final List<T> items;
  final ConvexPaginationStatus status;
  final bool isDone;
  final Object? error;

  /// Whether optimistic writes currently affect any loaded page in [items].
  final bool hasPendingWrites;
}

class TypedConvexPaginatedQuery<T> {
  TypedConvexPaginatedQuery(this._delegate, this._decode);

  final ConvexPaginatedQuery _delegate;
  final T Function(dynamic raw) _decode;
  ConvexPaginatedResult? _lastRaw;
  TypedConvexPaginatedResult<T>? _lastTyped;

  /// Created once, so a widget passing `stream: query.stream` on every build
  /// keeps the same subscription.
  late final Stream<TypedConvexPaginatedResult<T>> stream = _delegate.stream
      .map(_toTyped);

  /// The latest typed snapshot. Decoded once per raw snapshot and cached.
  TypedConvexPaginatedResult<T> get current => _toTyped(_delegate.current);

  /// The decoded items of [current] (an unmodifiable, cached list).
  List<T> get items => current.items;

  /// The status of [current]; [ConvexPaginationStatus.error] also reports
  /// items that could not be decoded.
  ConvexPaginationStatus get status => current.status;

  bool get isDone => _delegate.isDone;

  bool loadMore([int? numItems]) => _delegate.loadMore(numItems);

  void cancel() {
    _delegate.cancel();
  }

  TypedConvexPaginatedResult<T> _toTyped(ConvexPaginatedResult result) {
    final cached = _lastTyped;
    if (cached != null && identical(result, _lastRaw)) {
      return cached;
    }
    TypedConvexPaginatedResult<T> typed;
    try {
      typed = TypedConvexPaginatedResult<T>(
        items: List<T>.unmodifiable(result.results.map(_decode)),
        status: result.status,
        isDone: result.isDone,
        error: result.error,
        hasPendingWrites: result.hasPendingWrites,
      );
    } catch (error) {
      // An item the bindings cannot decode is reported like a failed page
      // instead of throwing from a getter or erroring the stream.
      typed = TypedConvexPaginatedResult<T>(
        items: List<T>.unmodifiable(<T>[]),
        status: ConvexPaginationStatus.error,
        isDone: result.isDone,
        error: error,
        hasPendingWrites: result.hasPendingWrites,
      );
    }
    _lastRaw = result;
    _lastTyped = typed;
    return typed;
  }
}

Map<String, dynamic> expectMap(dynamic value, {String? label}) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.cast<String, dynamic>();
  }
  throw FormatException('Expected \${label ?? 'object'}, got \${describeType(value)}');
}

List<dynamic> expectList(dynamic value, {String? label}) {
  if (value is List<dynamic>) {
    return value;
  }
  if (value is List) {
    return value.cast<dynamic>();
  }
  throw FormatException('Expected \${label ?? 'list'}, got \${describeType(value)}');
}

String expectString(dynamic value, {String? label}) {
  if (value is String) {
    return value;
  }
  throw FormatException('Expected \${label ?? 'string'}, got \${describeType(value)}');
}

bool expectBool(dynamic value, {String? label}) {
  if (value is bool) {
    return value;
  }
  throw FormatException('Expected \${label ?? 'bool'}, got \${describeType(value)}');
}

double expectDouble(dynamic value, {String? label}) {
  if (value is num) {
    return value.toDouble();
  }
  throw FormatException('Expected \${label ?? 'number'}, got \${describeType(value)}');
}

BigInt expectBigInt(dynamic value, {String? label}) {
  if (value is BigInt) {
    return value;
  }
  throw FormatException('Expected \${label ?? 'bigint'}, got \${describeType(value)}');
}

/// Decodes a `v.commitTs()` value: a [BigInt] commit timestamp, or
/// [ConvexCommitTsPlaceholder.instance] when the mutation that wrote the field
/// reads it back before committing.
Object expectCommitTs(dynamic value, {String? label}) {
  if (value is BigInt) {
    return value;
  }
  if (value is ConvexCommitTsPlaceholder) {
    return value;
  }
  throw FormatException('Expected \${label ?? 'commitTs'}, got \${describeType(value)}');
}

Uint8List expectBytes(dynamic value, {String? label}) {
  if (value is Uint8List) {
    return value;
  }
  throw FormatException('Expected \${label ?? 'bytes'}, got \${describeType(value)}');
}

T expectLiteral<T>(dynamic value, T expected, {String? label}) {
  if (value == expected) {
    return expected;
  }
  throw FormatException(
    'Expected \${label ?? 'literal'} value \$expected, got \${describeType(value)}',
  );
}

String describeType(dynamic value) {
  if (value == null) {
    return 'null';
  }
  return value.runtimeType.toString();
}
''';
  }

  String _formatOrThrow(String source, String filePath) {
    try {
      return DartFormatter(
        languageVersion: DartFormatter.latestLanguageVersion,
      ).format(source);
    } catch (e) {
      throw GenerationException(
        'Generated code for "$filePath" could not be formatted: $e',
      );
    }
  }

  String _moduleFilePath(_ModuleNode node) =>
      'modules/${node.pathSegments.join('/')}.dart';

  String _widgetFilePath(_ModuleNode node) =>
      node.pathSegments.isEmpty
          ? 'widgets/root.dart'
          : 'widgets/${node.pathSegments.join('/')}.dart';

  String _renderFlutterWidgets(_ModuleNode node, TypeRenderContext context) {
    final filePath = _widgetFilePath(node);
    final modulePath =
        node.pathSegments.isEmpty ? 'api.dart' : _moduleFilePath(node);
    final imports =
        ImportManager()
          ..add('dart:async')
          ..add('package:flutter/widgets.dart')
          ..add('package:dartvex_flutter/dartvex_flutter.dart')
          ..add(
            _naming.relativeImport(fromFile: filePath, targetFile: 'api.dart'),
          );
    if (modulePath != 'api.dart') {
      imports.add(
        _naming.relativeImport(fromFile: filePath, targetFile: modulePath),
      );
    }
    final mapper = TypeMapper(naming: _naming);
    final declarations = <String>[];
    for (final function in node.functions.where(
      (function) => function.functionType == 'Mutation',
    )) {
      final prefix = _naming.typeName(function.functionName);
      final modulePrefix = _naming.moduleClassName(node.pathSegments);
      final baseName =
          '${modulePrefix.substring(0, modulePrefix.length - 3)}$prefix';
      final widgetName = '${baseName}Mutation';
      final executorName = '${baseName}MutationExecutor';
      final methodName = _naming.methodName(function.functionName);
      final mappedResult = mapper.mapType(
        function.returns,
        suggestedName: '${prefix}Result',
        context: context,
      );
      final resultType =
          mappedResult.annotation == 'Null' ? 'void' : mappedResult.annotation;
      final args = function.args;
      final fieldNames =
          args is ConvexObjectType
              ? mapper.resolveObjectFieldNames(
                args.value.keys,
                ownerName: '${prefix}Args',
              )
              : const <String, String>{};
      var argsType = 'NoArgs';
      var callSignature = '';
      var argsExpression = 'const NoArgs()';
      if (args is ConvexObjectType && args.value.isNotEmpty) {
        argsType =
            mapper
                .mapType(args, suggestedName: '${prefix}Args', context: context)
                .annotation;
        final fields = <String>[];
        final assignments = <String>[];
        for (final entry in args.value.entries) {
          final fieldName = fieldNames[entry.key]!;
          final mappedField = mapper.mapType(
            entry.value.fieldType,
            suggestedName:
                '${prefix}Args${mapper.fieldTypeSuffix(entry.key, fieldName)}',
            context: context,
            fieldName: entry.key,
          );
          fields.add(
            entry.value.optional
                ? 'Optional<${mappedField.annotation}> $fieldName = const Optional.absent()'
                : 'required ${mappedField.annotation} $fieldName',
          );
          assignments.add('$fieldName: $fieldName');
        }
        callSignature = '{${fields.join(', ')}}';
        argsExpression = '(${assignments.join(', ')})';
      } else if (args is! ConvexObjectType) {
        argsType = 'Map<String, dynamic>';
        callSignature =
            '[Map<String, dynamic> args = const <String, dynamic>{}]';
        argsExpression = 'args';
      }
      final runFields = <String>[];
      final argumentNames = <String>{};
      if (args is ConvexObjectType && args.value.isNotEmpty) {
        runFields.add(callSignature.substring(1, callSignature.length - 1));
        argumentNames.addAll(fieldNames.values);
      } else if (args is! ConvexObjectType) {
        runFields.add('Map<String, dynamic> args = const <String, dynamic>{}');
        argumentNames.add('args');
      }
      var successName = 'onSuccess';
      while (argumentNames.contains(successName)) {
        successName = '${successName}Callback';
      }
      runFields.add('void Function($resultType result)? $successName');
      final runSignature = '{${runFields.join(', ')}}';
      declarations.add('''
/// Callable typed mutation for ${function.convexFunctionName}.
class $executorName {
  /// Creates an executor backed by the mutation widget.
  const $executorName(this._mutate);

  final Future<$resultType> Function($argsType) _mutate;

  /// Runs the mutation.
  Future<$resultType> call($callSignature) => _mutate($argsExpression);

  /// Starts the mutation, observing failures through the widget snapshot.
  ///
  /// [$successName] runs only on success. Errors from that callback are not
  /// suppressed. Use [call] when you need to await the result or handle errors.
  void run($runSignature) {
    unawaited(_mutate($argsExpression).then<void>(
      (result) { $successName?.call(result); },
      onError: (Object error, StackTrace stackTrace) {},
    ));
  }
}

/// Flutter widget for ${function.convexFunctionName}.
class $widgetName extends StatelessWidget {
  /// Creates a typed mutation widget.
  const $widgetName({super.key, required this.builder, this.client, this.optimisticUpdate, this.mode = MutationMode.single});

  /// Builds the UI with the callable mutation and current request state.
  final Widget Function(BuildContext, $executorName, ConvexRequestSnapshot<$resultType>) builder;

  /// Optional runtime client override.
  final ConvexRuntimeClient? client;

  /// Optional optimistic update for the mutation.
  final TypedOptimisticUpdate<$argsType>? optimisticUpdate;

  /// Whether overlapping calls are rejected or coalesced to the latest value.
  final MutationMode mode;

  @override
  Widget build(BuildContext context) => ConvexMutation<$argsType, $resultType>(
    mutation: ${methodName}MutationReference,
    client: client,
    typedOptimisticUpdate: optimisticUpdate,
    mode: mode,
    builder: (context, mutate, snapshot) => builder(
      context,
      $executorName(mutate),
      snapshot,
    ),
  );
}
''');
    }
    for (final function in node.functions.where(
      (function) => function.functionType == 'Query',
    )) {
      final pagination = _detectPagination(function);
      if (pagination != null) {
        declarations.add(
          _renderPaginatedWidget(function, pagination, node, context),
        );
        continue;
      }
      final prefix = _naming.typeName(function.functionName);
      final modulePrefix = _naming.moduleClassName(node.pathSegments);
      final baseName =
          '${modulePrefix.substring(0, modulePrefix.length - 3)}$prefix';
      final widgetName = '${baseName}Query';
      final methodName = _naming.methodName(function.functionName);
      final resultType =
          mapper
              .mapType(
                function.returns,
                suggestedName: '${prefix}Result',
                context: context,
              )
              .annotation;
      final args = function.args;
      final fieldNames =
          args is ConvexObjectType
              ? mapper.resolveObjectFieldNames(
                args.value.keys,
                ownerName: '${prefix}Args',
              )
              : const <String, String>{};
      var argsType = 'NoArgs';
      var argsExpression = 'const NoArgs()';
      final constructorArgs = <String>[];
      final fields = <String>[];
      if (args is ConvexObjectType && args.value.isNotEmpty) {
        argsType =
            mapper
                .mapType(args, suggestedName: '${prefix}Args', context: context)
                .annotation;
        final assignments = <String>[];
        final usedWidgetNames = <String>{
          'key',
          'builder',
          'snapshotBuilder',
          'waitingBuilder',
          'errorBuilder',
          'client',
        };
        for (final entry in args.value.entries) {
          final fieldName = fieldNames[entry.key]!;
          var widgetFieldName = fieldName;
          while (usedWidgetNames.contains(widgetFieldName)) {
            widgetFieldName = 'query${_naming.typeName(widgetFieldName)}';
          }
          usedWidgetNames.add(widgetFieldName);
          final mappedField = mapper.mapType(
            entry.value.fieldType,
            suggestedName:
                '${prefix}Args${mapper.fieldTypeSuffix(entry.key, fieldName)}',
            context: context,
            fieldName: entry.key,
          );
          final fieldType =
              entry.value.optional
                  ? 'Optional<${mappedField.annotation}>'
                  : mappedField.annotation;
          fields.add('final $fieldType $widgetFieldName;');
          constructorArgs.add(
            entry.value.optional
                ? 'this.$widgetFieldName = const Optional.absent()'
                : 'required this.$widgetFieldName',
          );
          assignments.add('$fieldName: $widgetFieldName');
        }
        argsExpression = '(${assignments.join(', ')})';
      } else if (args is! ConvexObjectType) {
        argsType = 'Map<String, dynamic>';
        fields.add('final Map<String, dynamic> args;');
        constructorArgs.add('this.args = const <String, dynamic>{}');
        argsExpression = 'args';
      }
      declarations.add('''
/// Flutter widget for ${function.convexFunctionName}.
class $widgetName extends StatelessWidget {
  /// Creates a typed query widget with default loading and error UI.
  const $widgetName({super.key, required this.builder, this.client, this.waitingBuilder, this.errorBuilder, ${constructorArgs.join(', ')}})
      : snapshotBuilder = null;

  /// Creates a query widget whose builder handles every snapshot state.
  const $widgetName.snapshot({super.key, required this.snapshotBuilder, this.client, ${constructorArgs.join(', ')}})
      : builder = null,
        waitingBuilder = null,
        errorBuilder = null;

  /// Builds the UI when query data is available.
  final Widget Function(BuildContext, $resultType)? builder;

  /// Builds the UI from every query snapshot in snapshot mode.
  final Widget Function(BuildContext, ConvexQuerySnapshot<$resultType>)? snapshotBuilder;

  /// Overrides the initial loading UI.
  final WidgetBuilder? waitingBuilder;

  /// Overrides the error UI.
  final Widget Function(BuildContext, Object)? errorBuilder;

  /// Optional runtime client override.
  final ConvexRuntimeClient? client;

  ${fields.join('\n  ')}

  @override
  Widget build(BuildContext context) {
    final buildSnapshot = snapshotBuilder;
    if (buildSnapshot != null) {
      return ConvexTypedQuery<$argsType, $resultType>.snapshot(
        query: ${methodName}QueryReference,
        args: $argsExpression,
        client: client,
        snapshotBuilder: buildSnapshot,
      );
    }
    return ConvexTypedQuery<$argsType, $resultType>(
      query: ${methodName}QueryReference,
      args: $argsExpression,
      client: client,
      builder: builder!,
      waitingBuilder: waitingBuilder,
      errorBuilder: errorBuilder,
    );
  }
}
''');
    }
    if (context.usesTypedData) imports.add('dart:typed_data');
    return '$generatedFileHeader\n$generatedFileIgnores\n'
        '// ignore_for_file: unnecessary_import\n\n'
        '${imports.render()}\n\n${declarations.join('\n')}';
  }

  String _renderPaginatedWidget(
    FunctionSpec function,
    _PaginationInfo info,
    _ModuleNode node,
    TypeRenderContext context,
  ) {
    final mapper = TypeMapper(naming: _naming);
    final prefix = _naming.typeName(function.functionName);
    final modulePrefix = _naming.moduleClassName(node.pathSegments);
    final widgetName =
        '${modulePrefix.substring(0, modulePrefix.length - 3)}${prefix}Query';
    final methodName = _naming.methodName(function.functionName);
    final itemType =
        info.elementType == null
            ? 'Map<String, dynamic>'
            : mapper
                .mapType(
                  info.elementType!,
                  suggestedName: '${prefix}PageItem',
                  context: context,
                )
                .annotation;
    final argsType =
        info.otherArgs.isEmpty
            ? 'NoArgs'
            : mapper
                .mapType(
                  ConvexObjectType(info.otherArgs),
                  suggestedName: '${prefix}Args',
                  context: context,
                )
                .annotation;
    final constructorArgs = <String>[];
    final fields = <String>[];
    final assignments = <String>[];
    final usedNames = <String>{
      'key',
      'builder',
      'snapshotBuilder',
      'waitingBuilder',
      'errorBuilder',
      'client',
      'pageSize',
      'build',
      'snapshot',
      '${methodName}PaginatedQueryReference',
    };
    final fieldNames = mapper.resolveObjectFieldNames(
      info.otherArgs.keys,
      ownerName: '${prefix}Args',
    );
    for (final entry in info.otherArgs.entries) {
      final fieldName = fieldNames[entry.key]!;
      var widgetFieldName = fieldName;
      while (usedNames.contains(widgetFieldName)) {
        widgetFieldName = 'query${_naming.typeName(widgetFieldName)}';
      }
      usedNames.add(widgetFieldName);
      final mapped = mapper.mapType(
        entry.value.fieldType,
        suggestedName:
            '${prefix}Args${mapper.fieldTypeSuffix(entry.key, fieldName)}',
        context: context,
        fieldName: entry.key,
      );
      final fieldType =
          entry.value.optional
              ? 'Optional<${mapped.annotation}>'
              : mapped.annotation;
      fields.add('final $fieldType $widgetFieldName;');
      constructorArgs.add(
        entry.value.optional
            ? 'this.$widgetFieldName = const Optional.absent()'
            : 'required this.$widgetFieldName',
      );
      assignments.add('$fieldName: $widgetFieldName');
    }
    final argsExpression =
        assignments.isEmpty ? 'const NoArgs()' : '(${assignments.join(', ')})';
    return '''
/// Flutter widget for the paginated ${function.convexFunctionName} query.
class $widgetName extends StatelessWidget {
  /// Creates a typed paginated query with default initial loading/error UI.
  const $widgetName({super.key, required this.builder, this.client, this.pageSize = 20, this.waitingBuilder, this.errorBuilder, ${constructorArgs.join(', ')}})
      : snapshotBuilder = null;

  /// Creates a paginated query whose builder handles every snapshot state.
  const $widgetName.snapshot({super.key, required this.snapshotBuilder, this.client, this.pageSize = 20, ${constructorArgs.join(', ')}})
      : builder = null, waitingBuilder = null, errorBuilder = null;

  /// Builds accumulated items and controls for loading more pages.
  final PaginatedQueryWidgetBuilder<$itemType>? builder;

  /// Builds every state, including errors with their original details.
  final Widget Function(BuildContext, ConvexPaginatedQuerySnapshot<$itemType>, VoidCallback)? snapshotBuilder;

  /// Optional runtime client override.
  final ConvexRuntimeClient? client;

  /// Number of items requested per page.
  final int pageSize;

  /// Overrides the initial loading UI.
  final WidgetBuilder? waitingBuilder;

  /// Overrides error UI when no items are available.
  final Widget Function(BuildContext, Object)? errorBuilder;

  ${fields.join('\n  ')}

  @override
  Widget build(BuildContext context) {
    final buildSnapshot\$ = snapshotBuilder;
    if (buildSnapshot\$ != null) {
      return ConvexTypedPaginatedQuery<$argsType, $itemType>.snapshot(
        query: ${methodName}PaginatedQueryReference,
        args: $argsExpression,
        pageSize: pageSize,
        client: client,
        snapshotBuilder: buildSnapshot\$,
      );
    }
    return ConvexTypedPaginatedQuery<$argsType, $itemType>(
      query: ${methodName}PaginatedQueryReference,
      args: $argsExpression,
      pageSize: pageSize,
      client: client,
      builder: builder!,
      waitingBuilder: waitingBuilder,
      errorBuilder: errorBuilder,
    );
  }
}
''';
  }

  void _validateModulePathSegment(String segment, String identifier) {
    if (segment.isEmpty ||
        segment == '.' ||
        segment == '..' ||
        segment.contains('/') ||
        segment.contains(r'\')) {
      throw GenerationException(
        'Unsafe Convex module path segment "$segment" in "$identifier"; '
        'refusing to generate files outside the output directory.',
      );
    }
  }

  String _indent(String source, int spaces) {
    final prefix = ' ' * spaces;
    return source
        .split('\n')
        .map((line) => line.isEmpty ? line : '$prefix$line')
        .join('\n');
  }
}

class _ModuleNode {
  _ModuleNode({required this.pathSegments});

  final List<String> pathSegments;
  final Map<String, _ModuleNode> children = <String, _ModuleNode>{};
  final List<FunctionSpec> functions = <FunctionSpec>[];
}

/// Describes a detected paginated query: its page element type (or `null` for
/// an untyped, returns-less query) and its arguments minus `paginationOpts`.
class _PaginationInfo {
  _PaginationInfo({required this.elementType, required this.otherArgs});

  final ConvexType? elementType;
  final Map<String, ConvexField> otherArgs;
}

class _RenderedFunction {
  const _RenderedFunction({
    required this.methods,
    required this.helpers,
    this.riverpodProvider,
    this.riverpodMutation,
  });
  final String methods;
  final String helpers;
  final String? riverpodProvider;
  final String? riverpodMutation;
}
