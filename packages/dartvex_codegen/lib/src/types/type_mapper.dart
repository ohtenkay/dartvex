import '../generator/naming.dart';
import '../generator/string_literals.dart';
import '../spec/function_spec.dart';
import 'dart_type.dart';
import 'discriminated_union.dart';
import 'schema_type_registry.dart';
import 'tagged_union_registry.dart';
import 'type_identity.dart';
import 'union_metadata.dart';

/// Renders encode and decode expressions for a generated value.
typedef ExpressionRenderer = String Function(String expression);

String _identityExpression(String expression) => expression;

/// Thrown when Convex types cannot be mapped to valid Dart representations.
class TypeMapperException implements Exception {
  /// Creates a type-mapping failure.
  TypeMapperException(this.message);

  /// Human-readable failure details.
  final String message;

  @override
  String toString() => message;
}

/// Mutable context shared while rendering generated Dart types.
class TypeRenderContext {
  /// Creates a render context with optional naming overrides.
  TypeRenderContext({
    Naming? naming,
    this.tableIdClassNames = const <String, String>{},
    this.schemaTypes,
    this.unionMetadata,
    this.discriminator = 'kind',
    this.externalTypeNames = const <String>{},
    this.emitCodecs = true,
    this.taggedUnions,
    this.renderSharedTaggedUnions = false,
  }) : naming = naming ?? const Naming();

  /// Naming helper used while reserving generated symbols.
  final Naming naming;

  /// Shared schema types available while mapping endpoint validators.
  final SchemaTypeRegistry? schemaTypes;

  /// Variant constants that do not participate in wire codecs.
  final UnionMetadataRegistry? unionMetadata;

  /// Object-union discriminator field.
  final String discriminator;

  /// Type declarations supplied by another generated library.
  final Set<String> externalTypeNames;

  /// Whether private encoding and decoding helpers should be emitted.
  final bool emitCodecs;

  /// Canonical tagged unions discovered before building the generated modules.
  final TaggedUnionRegistry? taggedUnions;

  /// Whether this context owns the shared tagged union declarations and codecs.
  final bool renderSharedTaggedUnions;

  /// Shared schema base types referenced by this context.
  final Set<String> usedSharedTypeNames = <String>{};

  /// Generated ID class names keyed by Convex table name.
  final Map<String, String> tableIdClassNames;

  /// Table names referenced by generated ID wrappers.
  final Set<String> tableNames = <String>{};

  /// Non-fatal warnings accumulated during mapping.
  final List<String> warnings = <String>[];
  final Map<String, String> _definitions = <String, String>{};
  final List<String> _definitionOrder = <String>[];
  final Set<String> _declarationNames = <String>{};
  final Set<String> _reservedTypeNames = <String>{};
  final Map<String, String> _suggestedToReserved = <String, String>{};
  final Map<String, String> _exactTypeOwners = <String, String>{};
  final _aliasNames = <(String, String), String>{};

  /// Sealed type names of discriminated unions already declared in this
  /// context, keyed by structural identity, so a repeated union reuses the
  /// first declaration instead of colliding on its variant class names.
  final Map<String, String> discriminatedUnionTypeNames = <String, String>{};

  /// Whether the generated file needs `dart:typed_data`.
  bool usesTypedData = false;

  /// Reserves and returns a unique generated type name for [suggestedName].
  String reserveTypeName(String suggestedName) {
    final normalized = naming.typeName(suggestedName);
    final existing = _suggestedToReserved[normalized];
    if (existing != null) {
      return existing;
    }
    var candidate = normalized;
    var suffix = 2;
    while (_reservedTypeNames.contains(candidate)) {
      candidate = '$normalized$suffix';
      suffix += 1;
    }
    _reservedTypeNames.add(candidate);
    _suggestedToReserved[normalized] = candidate;
    return candidate;
  }

  /// Reserves an exact public type name or throws on collision.
  String reserveExactTypeName(String suggestedName, {required String owner}) {
    final normalized = naming.typeName(suggestedName);
    final existingOwner = _exactTypeOwners[normalized];
    if (existingOwner != null) {
      if (existingOwner == owner) {
        return normalized;
      }
      throw TypeMapperException(
        'Generated type "$normalized" is used by both "$existingOwner" '
        'and "$owner".',
      );
    }
    if (_reservedTypeNames.contains(normalized)) {
      throw TypeMapperException(
        'Generated type name collision for "$normalized".',
      );
    }
    _reservedTypeNames.add(normalized);
    _exactTypeOwners[normalized] = owner;
    return normalized;
  }

  /// Allocates the public name of an alias without shadowing its target library.
  String reserveAliasName(String suggestedName, String target) =>
      _aliasNames.putIfAbsent((suggestedName, target), () {
        final base = naming.typeName(suggestedName);
        var name = base;
        var suffix = 2;
        while (_reservedTypeNames.contains(name) ||
            externalTypeNames.contains(name)) {
          name = '$base${suffix++}';
        }
        _reservedTypeNames.add(name);
        return name;
      });

  final Map<String, List<String>> _unionCaseNames = <String, List<String>>{};

  /// Claims the case class names of the sealed union [unionTypeName].
  ///
  /// Each name in [desiredNames] is reserved exactly as given unless another
  /// generated type already took it, in which case a numeric suffix is
  /// appended. Unlike [reserveTypeName], the claim is not memoized by
  /// suggestion, so a nested type later requesting the same name (for example
  /// an object member's `value` enum, `<Union>1Value`) is deduplicated to
  /// `<Union>1Value2` instead of colliding with the case class. Repeated
  /// claims for the same union return the original names.
  List<String> claimUnionCaseNames(
    String unionTypeName,
    List<String> desiredNames,
  ) {
    final existing = _unionCaseNames[unionTypeName];
    if (existing != null) {
      return existing;
    }
    final claimed = <String>[];
    for (final desired in desiredNames) {
      var candidate = desired;
      var suffix = 2;
      while (_reservedTypeNames.contains(candidate)) {
        candidate = '$desired$suffix';
        suffix += 1;
      }
      _reservedTypeNames.add(candidate);
      claimed.add(candidate);
    }
    _unionCaseNames[unionTypeName] = claimed;
    return claimed;
  }

  /// Returns the generated ID class name for the Convex table [tableName].
  String tableIdClassName(String tableName) =>
      tableIdClassNames[tableName] ?? '${naming.typeName(tableName)}Id';

  /// Registers a generated type/helper definition if it has not been added yet.
  void addDeclaration(String name, String code) {
    if (externalTypeNames.contains(name)) {
      return;
    }
    _declarationNames.add(name);
    _addDefinition(name, code);
  }

  /// Registers a codec helper when codec emission is enabled.
  void addCodec(String name, String code) {
    if (!emitCodecs) {
      return;
    }
    _addDefinition(name, code);
  }

  void _addDefinition(String name, String code) {
    final existing = _definitions[name];
    if (existing != null) {
      if (existing != code) {
        throw TypeMapperException('Name collision for generated type "$name"');
      }
      return;
    }
    _definitions[name] = code;
    _definitionOrder.add(name);
  }

  /// Renders all accumulated type definitions in insertion order.
  String renderDefinitions() {
    return _definitionOrder.map((name) => _definitions[name]!).join('\n\n');
  }

  /// Public declaration names emitted by this context.
  Set<String> get declarationNames => Set.unmodifiable(_declarationNames);
}

/// A mapped Dart type plus encode/decode logic for generated bindings.
class MappedType {
  /// Creates a mapped type.
  const MappedType({
    required this.dartType,
    required this.encode,
    required this.decode,
  });

  /// The generated Dart type.
  final DartType dartType;

  /// Renderer that converts a Dart expression into a wire expression.
  final ExpressionRenderer encode;

  /// Renderer that converts a wire expression into a Dart expression.
  final ExpressionRenderer decode;

  /// Convenience accessor for the wrapped type annotation string.
  String get annotation => dartType.annotation;
}

/// Converts Convex schema types into generated Dart types and codecs.
class TypeMapper {
  /// Creates a type mapper with optional naming overrides.
  TypeMapper({Naming? naming}) : _naming = naming ?? const Naming();

  final Naming _naming;

  /// Resolves the Dart names of the fields [rawNames] of one object (or one
  /// function's arguments) owned by [ownerName], keyed by raw name.
  ///
  /// System fields that collide with a user field are disambiguated by
  /// [Naming.resolveFieldNames] (`_id` next to `id` becomes `systemId`); any
  /// collision that remains throws a [TypeMapperException] instead of
  /// emitting duplicate record fields or parameters.
  Map<String, String> resolveObjectFieldNames(
    Iterable<String> rawNames, {
    required String ownerName,
  }) {
    final resolved = _naming.resolveFieldNames(rawNames);
    final safeNameToRaw = <String, List<String>>{};
    for (final entry in resolved.entries) {
      (safeNameToRaw[entry.value] ??= <String>[]).add(entry.key);
    }
    for (final entry in safeNameToRaw.entries) {
      if (entry.value.length > 1) {
        throw TypeMapperException(
          'Field name collision in "$ownerName": fields '
          '${entry.value.map((name) => '"$name"').join(', ')} '
          'all map to Dart name "${entry.key}".',
        );
      }
    }
    return resolved;
  }

  /// Returns the type-name suffix used for nested types of the field
  /// [rawName], whose resolved Dart name is [resolvedName].
  ///
  /// Normally this is derived from the raw name (keeping existing generated
  /// type names stable); a disambiguated system field (`_id` resolved to
  /// `systemId`) uses its resolved name so it cannot share nested type names
  /// with the colliding user field.
  String fieldTypeSuffix(String rawName, String resolvedName) {
    if (resolvedName == _naming.fieldName(rawName)) {
      return _naming.typeName(rawName);
    }
    return _naming.typeName(resolvedName);
  }

  /// Maps a Convex [type] into Dart using [suggestedName] within [context].
  MappedType mapType(
    ConvexType type, {
    required String suggestedName,
    required TypeRenderContext context,
    String? fieldName,
    bool skipSharedType = false,
  }) {
    final schemaTypes = context.schemaTypes;
    if (!skipSharedType && schemaTypes != null) {
      final sharedType = schemaTypes.resolve(type, fieldName: fieldName);
      final nullable =
          type is ConvexUnionType &&
          flattenUnionMembers(type.value).any(isNullUnionMember);
      if (sharedType != null) {
        context.usedSharedTypeNames.add(sharedType.name);
        final mapped = mapType(
          sharedType.type,
          suggestedName: sharedType.name,
          context: context,
          fieldName: fieldName,
          skipSharedType: true,
        );
        if (nullable && mapped.dartType is! DartNullableType) {
          return MappedType(
            dartType: DartNullableType(mapped.dartType),
            encode: _nullableEncode(mapped.encode),
            decode:
                (expression) =>
                    '$expression == null ? null : ${mapped.decode(expression)}',
          );
        }
        return mapped;
      }
    }
    if (type is ConvexAnyType) {
      return MappedType(
        dartType: const DartPrimitiveType('dynamic'),
        encode: (expression) => expression,
        decode: (expression) => expression,
      );
    }
    if (type is ConvexBooleanType) {
      return MappedType(
        dartType: const DartPrimitiveType('bool'),
        encode: (expression) => expression,
        decode:
            (expression) => "expectBool($expression, label: '$suggestedName')",
      );
    }
    if (type is ConvexStringType || type is ConvexFunctionHandleType) {
      // A `v.function()` value is a function handle string; its declared
      // fnType/args/returns are informational only.
      return MappedType(
        dartType: const DartPrimitiveType('String'),
        encode: (expression) => expression,
        decode:
            (expression) =>
                "expectString($expression, label: '$suggestedName')",
      );
    }
    if (type is ConvexNumberType) {
      return MappedType(
        dartType: const DartPrimitiveType('double'),
        encode: (expression) => expression,
        decode:
            (expression) =>
                "expectDouble($expression, label: '$suggestedName')",
      );
    }
    if (type is ConvexNullType) {
      return MappedType(
        dartType: const DartPrimitiveType('Null'),
        encode: (_) => 'null',
        decode: (_) => 'null',
      );
    }
    if (type is ConvexBigIntType) {
      return MappedType(
        dartType: const DartPrimitiveType('BigInt'),
        encode: (expression) => expression,
        decode:
            (expression) =>
                "expectBigInt($expression, label: '$suggestedName')",
      );
    }
    if (type is ConvexCommitTsType) {
      // `v.commitTs()` is `bigint | CommitTsPlaceholder` in Convex: an int64
      // commit timestamp once committed, but `{"$commitTs": null}` (decoded
      // as ConvexCommitTsPlaceholder) when the writing mutation reads the
      // field back and returns it. Dart has no union type, so the field is an
      // Object holding one of the two.
      return MappedType(
        dartType: const DartPrimitiveType('Object'),
        encode: (expression) => expression,
        decode:
            (expression) =>
                "expectCommitTs($expression, label: '$suggestedName')",
      );
    }
    if (type is ConvexBytesType) {
      context.usesTypedData = true;
      return MappedType(
        dartType: const DartPrimitiveType('Uint8List'),
        encode: (expression) => expression,
        decode:
            (expression) => "expectBytes($expression, label: '$suggestedName')",
      );
    }
    if (type is ConvexLiteralType) {
      if (!_isScalarLiteralValue(type.value)) {
        context.warnings.add(
          'Literal "$suggestedName" has a value that cannot be represented '
          'as a Dart constant; generated as dynamic.',
        );
        return const MappedType(
          dartType: DartPrimitiveType('dynamic'),
          encode: _identityExpression,
          decode: _identityExpression,
        );
      }
      final literalType = _literalDartType(type.value);
      final expectedCode = _literalCode(type.value);
      return MappedType(
        dartType: literalType,
        encode: (expression) => expression,
        decode:
            (expression) =>
                literalType.annotation == 'Null'
                    ? 'null'
                    : 'expectLiteral<${literalType.annotation}>($expression, '
                        '$expectedCode, label: \'$suggestedName\')',
      );
    }
    if (type is ConvexIdType) {
      context.tableNames.add(type.tableName);
      final typeName = context.tableIdClassName(type.tableName);
      return MappedType(
        dartType: DartNamedType(typeName),
        encode: (expression) => '$expression.value',
        decode:
            (expression) =>
                "$typeName(expectString($expression, label: '$suggestedName'))",
      );
    }
    if (type is ConvexArrayType) {
      final item = mapType(
        type.value,
        suggestedName: '${suggestedName}Item',
        context: context,
        fieldName: fieldName,
      );
      return MappedType(
        dartType: DartListType(item.dartType),
        encode:
            (expression) =>
                '$expression.map((item) => ${item.encode('item')}).toList()',
        decode:
            (expression) =>
                'expectList($expression, label: \'$suggestedName\')'
                '.map((item) => ${item.decode('item')}).toList()',
      );
    }
    if (type is ConvexRecordType) {
      if (!_isStringKey(type.keys)) {
        context.warnings.add(
          'Record keys for "$suggestedName" use an unsupported key validator '
          '"${_describeConvexType(type.keys)}" (expected a string, an id, or '
          'a union of those). Falling back to Map<String, dynamic>.',
        );
        return MappedType(
          dartType: const DartMapType(
            keyType: DartPrimitiveType('String'),
            valueType: DartPrimitiveType('dynamic'),
          ),
          encode: (expression) => expression,
          decode:
              (expression) => "expectMap($expression, label: '$suggestedName')",
        );
      }
      final value = mapType(
        type.values.fieldType,
        suggestedName: '${suggestedName}Value',
        context: context,
        fieldName: fieldName,
      );
      return MappedType(
        dartType: DartMapType(
          keyType: const DartPrimitiveType('String'),
          valueType: value.dartType,
        ),
        encode:
            (expression) =>
                "$expression.map((key, value) => MapEntry(key, ${value.encode('value')}))",
        decode:
            (expression) =>
                "expectMap($expression, label: '$suggestedName')"
                ".map((key, value) => MapEntry(key, ${value.decode('value')}))",
      );
    }
    if (type is ConvexObjectType) {
      if (type.value.isEmpty) {
        context.warnings.add(
          'Empty object type for "$suggestedName" was generated as '
          'Map<String, dynamic>.',
        );
        return MappedType(
          dartType: const DartMapType(
            keyType: DartPrimitiveType('String'),
            valueType: DartPrimitiveType('dynamic'),
          ),
          encode: (expression) => expression,
          decode:
              (expression) => "expectMap($expression, label: '$suggestedName')",
        );
      }
      final typeName = context.reserveTypeName(suggestedName);

      final fieldNames = resolveObjectFieldNames(
        type.value.keys,
        ownerName: typeName,
      );

      final fields = <DartRecordField>[];
      final fieldDecodeLines = <String>[];
      final encodeBuffer = StringBuffer('<String, dynamic>{');
      final decodeBuffer = StringBuffer(
        '$typeName _decode$typeName(dynamic raw) {\n'
        "  final map = expectMap(raw, label: '$typeName');\n",
      );

      for (final entry in type.value.entries) {
        final rawName = entry.key;
        final fieldKey = dartSingleQuotedString(rawName);
        final safeName = fieldNames[rawName]!;
        final field = entry.value;
        final mappedField = mapType(
          field.fieldType,
          suggestedName: '$typeName${fieldTypeSuffix(rawName, safeName)}',
          context: context,
          fieldName: rawName,
        );
        final fieldType =
            field.optional
                ? DartNamedType('Optional<${mappedField.annotation}>')
                : mappedField.dartType;
        fields.add(DartRecordField(name: safeName, type: fieldType));
        if (field.optional) {
          encodeBuffer.write(
            'if ($safeName.isDefined) $fieldKey: '
            "${mappedField.encode('$safeName.value')},",
          );
          fieldDecodeLines.add(
            '    $safeName: map.containsKey($fieldKey)'
            ' ? Optional.of(${mappedField.decode('map[$fieldKey]')})'
            " : const Optional.absent(),",
          );
        } else {
          decodeBuffer
            ..writeln('  if (!map.containsKey($fieldKey)) {')
            ..writeln(
              '    throw FormatException('
              '${dartSingleQuotedString('Missing required field "$rawName" for $typeName')}'
              ');',
            )
            ..writeln('  }');
          encodeBuffer.write('$fieldKey: ${mappedField.encode(safeName)},');
          fieldDecodeLines.add(
            "    $safeName: ${mappedField.decode('map[$fieldKey]')},",
          );
        }
      }

      encodeBuffer.write('}');
      decodeBuffer.writeln('  return (');
      for (final line in fieldDecodeLines) {
        decodeBuffer.writeln(line);
      }
      decodeBuffer
        ..writeln('  );')
        ..write('}');

      final typedef = DartRecordType(fields);
      context.addDeclaration(
        typeName,
        'typedef $typeName = ${typedef.annotation};',
      );
      // The parameter is `value$` (not `value`): the destructured locals are
      // named after the user's fields, so a field named `value` would
      // otherwise shadow the parameter inside its own initializer.
      context.addCodec(
        '_encode$typeName',
        'Map<String, dynamic> _encode$typeName($typeName value\$) {\n'
            '  final (${fields.map((field) => '${field.name}: ${field.name}').join(', ')}) = value\$;\n'
            '  return ${encodeBuffer.toString()};\n'
            '}',
      );
      context.addCodec('_decode$typeName', decodeBuffer.toString());
      return MappedType(
        dartType: DartNamedType(typeName),
        encode: (expression) => '_encode$typeName($expression)',
        decode: (expression) => '_decode$typeName($expression)',
      );
    }
    if (type is ConvexUnionType) {
      return _mapUnion(
        type,
        suggestedName: suggestedName,
        context: context,
        fieldName: fieldName,
      );
    }
    throw TypeMapperException('Unsupported Convex type "${type.type}"');
  }

  /// Whether [keys] is a record key validator whose values are always Dart
  /// strings on the wire: `v.string()`, `v.id(...)`, a string literal, or a
  /// union of those (the shapes Convex accepts as `RecordKeyValidatorJSON`).
  bool _isStringKey(ConvexType keys) {
    if (keys is ConvexStringType || keys is ConvexIdType) {
      return true;
    }
    if (keys is ConvexLiteralType) {
      return keys.value is String;
    }
    if (keys is ConvexUnionType) {
      return keys.value.isNotEmpty && keys.value.every(_isStringKey);
    }
    return false;
  }

  MappedType _mapUnion(
    ConvexUnionType union, {
    required String suggestedName,
    required TypeRenderContext context,
    String? fieldName,
  }) {
    final members = flattenUnionMembers(union.value);
    final nullable = members.any(isNullUnionMember);
    final nonNull = members.where((type) => !isNullUnionMember(type)).toList();

    if (nonNull.isEmpty) {
      // A union of only null members (v.union(v.null(), v.null())) is just
      // null; without this it would render an empty — invalid — Dart enum.
      return mapType(
        const ConvexNullType(),
        suggestedName: suggestedName,
        context: context,
        fieldName: fieldName,
      );
    }

    final hasUntypeableLiteral = nonNull.any(
      (type) => type is ConvexLiteralType && !_isScalarLiteralValue(type.value),
    );
    if (hasUntypeableLiteral) {
      context.warnings.add(
        'Union "$suggestedName" contains a literal whose value cannot be '
        'represented as a Dart constant; generated as dynamic.',
      );
    }
    if (hasUntypeableLiteral || nonNull.any((type) => type is ConvexAnyType)) {
      return const MappedType(
        dartType: DartPrimitiveType('dynamic'),
        encode: _identityExpression,
        decode: _identityExpression,
      );
    }

    final uniqueNonNull = _removeDuplicateLiteralMembers(nonNull);
    if (uniqueNonNull.length != nonNull.length) {
      return _mapUnion(
        ConvexUnionType(
          nullable
              ? <ConvexType>[...uniqueNonNull, const ConvexNullType()]
              : uniqueNonNull,
        ),
        suggestedName: suggestedName,
        context: context,
        fieldName: fieldName,
      );
    }

    if (nonNull.length == 1) {
      final inner = mapType(
        nonNull.single,
        suggestedName: suggestedName,
        context: context,
      );
      if (!nullable) {
        return inner;
      }
      if (inner.dartType is DartNullableType ||
          inner.annotation == 'dynamic' ||
          inner.annotation == 'Null') {
        // The inner type already admits null (a nested nullable union, or a
        // degraded dynamic); wrapping it again would emit invalid `T??`.
        return inner;
      }
      return MappedType(
        dartType: DartNullableType(inner.dartType),
        encode: _nullableEncode(inner.encode),
        decode:
            (expression) =>
                '$expression == null ? null : ${inner.decode(expression)}',
      );
    }

    if (nonNull.every((type) => type is ConvexLiteralType)) {
      final typeName = context.reserveTypeName(suggestedName);
      final literals = nonNull.cast<ConvexLiteralType>();

      // Compute enum value names and deduplicate collisions.
      final enumNames = <String>[];
      for (var index = 0; index < literals.length; index += 1) {
        enumNames.add(_naming.enumValueName(literals[index].value, index));
      }
      final seen = <String, int>{};
      for (var i = 0; i < enumNames.length; i += 1) {
        final name = enumNames[i];
        if (seen.containsKey(name)) {
          // Rename all occurrences with index suffix.
          for (var j = 0; j < enumNames.length; j += 1) {
            if (enumNames[j] == name) {
              enumNames[j] = '$name$j';
            }
          }
        }
        seen[name] = i;
      }

      final metadata =
          context.unionMetadata?.resolve(union) ??
          const <UnionMetadataProperty>[];
      for (final property in metadata) {
        if (enumNames.contains(property.name)) {
          throw TypeMapperException(
            'Union metadata property "${property.name}" collides with an enum value in "$typeName".',
          );
        }
      }
      final enumBuffer = StringBuffer('enum $typeName {\n');
      for (var index = 0; index < literals.length; index += 1) {
        final literal = literals[index];
        enumBuffer.writeln(
          "  ${enumNames[index]}"
          "(${_literalCode(literal.value)}),",
        );
      }
      enumBuffer
        ..writeln(';')
        ..writeln()
        ..writeln('  const $typeName(this.value);')
        ..writeln('  final Object? value;');
      for (final property in metadata) {
        enumBuffer.writeln(
          '  ${property.annotation} get ${property.name} => switch (this) {',
        );
        for (var index = 0; index < literals.length; index++) {
          enumBuffer.writeln(
            '    $typeName.${enumNames[index]} => ${property.values[literals[index].value]},',
          );
        }
        enumBuffer.writeln('  };');
      }
      enumBuffer
        ..writeln()
        ..writeln('  static $typeName fromJson(dynamic raw) {')
        ..writeln('    switch (raw) {');
      for (var index = 0; index < literals.length; index += 1) {
        final literal = literals[index];
        enumBuffer.writeln(
          "      case ${_literalCode(literal.value)}:"
          " return $typeName.${enumNames[index]};",
        );
      }
      final expectedValues = literals
          .map((literal) => _literalMessage(literal.value))
          .join(', ');
      enumBuffer
        ..writeln('      default:')
        ..writeln(
          "        throw FormatException('Expected one of $expectedValues for $typeName');",
        )
        ..writeln('    }')
        ..writeln('  }')
        ..write('}');
      context.addDeclaration(typeName, enumBuffer.toString());
      final dartType =
          nullable
              ? DartNullableType(DartNamedType(typeName))
              : DartNamedType(typeName);
      return MappedType(
        dartType: dartType,
        encode:
            (expression) =>
                nullable ? '$expression?.value' : '$expression.value',
        decode:
            (expression) =>
                nullable
                    ? '$expression == null ? null : $typeName.fromJson($expression)'
                    : '$typeName.fromJson($expression)',
      );
    }

    final reducedNonNull = _removeRedundantLiteralMembers(nonNull);
    if (reducedNonNull.length != nonNull.length) {
      return _mapUnion(
        ConvexUnionType(
          nullable
              ? <ConvexType>[...reducedNonNull, const ConvexNullType()]
              : reducedNonNull,
        ),
        suggestedName: suggestedName,
        context: context,
        fieldName: fieldName,
      );
    }

    _assertUnionCanBeDecoded(nonNull, suggestedName);

    final discriminated = inspectDiscriminatedUnion(
      ConvexUnionType(nonNull),
      discriminator: context.discriminator,
      naming: _naming,
    );
    if (discriminated != null) {
      return _mapDiscriminatedUnion(
        discriminated,
        suggestedName: suggestedName,
        context: context,
        nullable: nullable,
      );
    }

    final typeName = context.reserveTypeName(suggestedName);
    // Claim the case class names before mapping the members: a member's
    // nested types are named from the same `<Union><n>` prefix (an object
    // field `value` or a record value would request `<Union><n>Value`), so
    // they must dedupe against the case classes rather than redeclare them.
    final caseNames = context.claimUnionCaseNames(typeName, <String>[
      for (var index = 0; index < nonNull.length; index += 1)
        '$typeName${index + 1}Value',
    ]);
    final cases = <_UnionCase>[];
    final buffer = StringBuffer('sealed class $typeName {\n');
    buffer.writeln('  const $typeName();');
    buffer.writeln('}');
    buffer.writeln();

    for (var index = 0; index < nonNull.length; index += 1) {
      final member = nonNull[index];
      final mappedMember = mapType(
        member,
        suggestedName: '$typeName${index + 1}',
        context: context,
      );
      final caseName = caseNames[index];
      cases.add(_UnionCase(className: caseName, mappedType: mappedMember));
      buffer
        ..writeln('class $caseName extends $typeName {')
        ..writeln('  const $caseName(this.value);')
        ..writeln('  final ${mappedMember.annotation} value;')
        ..writeln('}')
        ..writeln();
    }

    context.addDeclaration(typeName, buffer.toString().trimRight());
    context.addCodec('_encode$typeName', _renderUnionEncode(typeName, cases));
    context.addCodec('_decode$typeName', _renderUnionDecode(typeName, cases));

    final dartType =
        nullable
            ? DartNullableType(DartNamedType(typeName))
            : DartNamedType(typeName);
    return MappedType(
      dartType: dartType,
      encode:
          nullable
              ? _nullableEncode((expression) => '_encode$typeName($expression)')
              : (expression) => '_encode$typeName($expression)',
      decode:
          (expression) =>
              nullable
                  ? '$expression == null ? null : _decode$typeName($expression)'
                  : '_decode$typeName($expression)',
    );
  }

  MappedType _mapDiscriminatedUnion(
    DiscriminatedUnion inputUnion, {
    required String suggestedName,
    required TypeRenderContext context,
    required bool nullable,
  }) {
    final shared = context.taggedUnions?.resolve(inputUnion);
    if (shared != null && !context.renderSharedTaggedUnions) {
      final alias = context.reserveAliasName(suggestedName, shared.name);
      context.usedSharedTypeNames.add(shared.name);
      context.addDeclaration(alias, 'typedef $alias = ${shared.name};');
      for (final member in shared.union.members) {
        final target = shared.variantName(member);
        final variant = context.reserveAliasName(
          '$alias${member.className}',
          target,
        );
        context.addDeclaration(variant, 'typedef $variant = $target;');
      }
      return _namedUnionMappedType(
        alias,
        nullable: nullable,
        shared: true,
        codecTypeName: shared.name,
      );
    }
    final union = shared?.union ?? inputUnion;
    final validator = ConvexUnionType([
      for (final member in union.members) member.object,
    ]);
    final identity = convexTypeIdentity(validator);
    final existing = context.discriminatedUnionTypeNames[identity];
    if (existing != null) {
      return _namedUnionMappedType(
        existing,
        nullable: nullable,
        shared: shared != null,
      );
    }
    final typeName = context.reserveTypeName(shared?.name ?? suggestedName);
    context.discriminatedUnionTypeNames[identity] = typeName;
    final declaration = StringBuffer(
      'sealed class $typeName {\n  const $typeName();\n',
    );
    final metadata =
        context.unionMetadata?.resolve(
          ConvexUnionType([for (final member in union.members) member.object]),
        ) ??
        const <UnionMetadataProperty>[];
    for (final property in metadata) {
      declaration.writeln('  ${property.annotation} get ${property.name};');
    }
    // Claim variant names before fields whose generated type names might match.
    final variantNames = {
      for (final member in union.members)
        member.literal: context.reserveExactTypeName(
          shared?.variantName(member) ??
              context.schemaTypes?.variantName(validator, member.literal) ??
              member.className,
          owner: typeName,
        ),
    };
    final fieldNames = _naming.resolveFieldNames({
      for (final member in union.members)
        ...member.object.value.keys.where((key) => key != union.discriminator),
    });
    final commonFields = <String, _DiscriminatedField>{};
    for (final entry in union.members.first.object.value.entries) {
      if (entry.key == union.discriminator) continue;
      final field = entry.value;
      if (!union.members.every((member) {
        final other = member.object.value[entry.key];
        return other != null &&
            other.optional == field.optional &&
            convexTypeIdentity(other.fieldType) ==
                convexTypeIdentity(field.fieldType);
      })) {
        continue;
      }
      final mapped = mapType(
        field.fieldType,
        suggestedName:
            '$typeName${fieldTypeSuffix(entry.key, fieldNames[entry.key]!)}',
        context: context,
        fieldName: entry.key,
      );
      final name = fieldNames[entry.key]!;
      commonFields[entry.key] = _DiscriminatedField(
        rawName: entry.key,
        name: name,
        mappedType: mapped,
        optional: field.optional,
      );
      final annotation =
          field.optional ? 'Optional<${mapped.annotation}>' : mapped.annotation;
      declaration.writeln('  $annotation get $name;');
    }
    if (commonFields.isNotEmpty) {
      declaration
        ..writeln()
        ..writeln(
          _renderCopyWithSignature(
            typeName,
            commonFields.values,
            abstract: true,
          ),
        );
    }
    declaration.writeln('}');
    final encodeCases = <String>[];
    final decodeCases = <String>[];

    for (final member in union.members) {
      final className = variantNames[member.literal]!;
      final fields = <_DiscriminatedField>[];
      final safeNameToRaw = <String, List<String>>{};
      for (final rawName in member.object.value.keys) {
        if (rawName == union.discriminator) {
          continue;
        }
        final safeName = fieldNames[rawName]!;
        if (safeName == 'copyWith') {
          throw TypeMapperException(
            'Field "$rawName" in "$className" maps to Dart name "copyWith", '
            'which is reserved for the generated copy method.',
          );
        }
        (safeNameToRaw[safeName] ??= <String>[]).add(rawName);
      }
      for (final entry in safeNameToRaw.entries) {
        if (entry.value.length > 1) {
          throw TypeMapperException(
            'Field name collision in "$className": fields '
            '${entry.value.map((name) => '"$name"').join(', ')} '
            'all map to Dart name "${entry.key}".',
          );
        }
      }
      for (final entry in member.object.value.entries) {
        if (entry.key == union.discriminator) {
          continue;
        }
        fields.add(
          commonFields[entry.key] ??
              _DiscriminatedField(
                rawName: entry.key,
                name: fieldNames[entry.key]!,
                mappedType: mapType(
                  entry.value.fieldType,
                  suggestedName:
                      '$className${fieldTypeSuffix(entry.key, fieldNames[entry.key]!)}',
                  context: context,
                  fieldName: entry.key,
                ),
                optional: entry.value.optional,
              ),
        );
      }

      declaration
        ..writeln()
        ..writeln('final class $className extends $typeName {');
      if (fields.isEmpty) {
        declaration.writeln('  const $className();');
      } else {
        declaration
          ..writeln('  const $className({')
          ..writeAll(
            fields.map((field) => '    required this.${field.name},\n'),
          )
          ..writeln('  });');
        for (final field in fields) {
          final annotation =
              field.optional
                  ? 'Optional<${field.mappedType.annotation}>'
                  : field.mappedType.annotation;
          declaration
            ..writeln()
            ..writeln('  final $annotation ${field.name};');
        }
        declaration
          ..writeln()
          ..writeln(
            _renderVariantCopyWith(
              className,
              fields,
              overridesBase: commonFields.isNotEmpty,
            ),
          );
      }
      for (final property in metadata) {
        declaration.writeln(
          '  @override\n  ${property.annotation} get ${property.name} => ${property.values[member.literal]};',
        );
      }
      declaration.writeln('}');

      final encoded = StringBuffer(
        '<String, dynamic>{'
        '${dartSingleQuotedString(union.discriminator)}: '
        '${dartSingleQuotedString(member.literal)},',
      );
      for (final field in fields) {
        final key = dartSingleQuotedString(field.rawName);
        if (field.optional) {
          encoded.write(
            'if (${field.name}.isDefined) $key: '
            '${field.mappedType.encode('${field.name}.value')},',
          );
        } else {
          encoded.write('$key: ${field.mappedType.encode(field.name)},');
        }
      }
      encoded.write('}');
      final pattern =
          fields.isEmpty
              ? '$className()'
              : '$className('
                  '${fields.map((field) => '${field.name}: final ${field.name}').join(', ')})';
      encodeCases.add('    case $pattern: return $encoded;');

      final decoded = StringBuffer();
      for (final field in fields.where((field) => !field.optional)) {
        final key = dartSingleQuotedString(field.rawName);
        decoded
          ..writeln('        if (!map.containsKey($key)) {')
          ..writeln(
            '          throw FormatException('
            '${dartSingleQuotedString('Missing required field "${field.rawName}" for $className')}'
            ');',
          )
          ..writeln('        }');
      }
      if (fields.isEmpty) {
        decoded.writeln('        return const $className();');
      } else {
        decoded.writeln('        return $className(');
        for (final field in fields) {
          final key = dartSingleQuotedString(field.rawName);
          final expression = field.mappedType.decode('map[$key]');
          decoded.writeln(
            field.optional
                ? '          ${field.name}: map.containsKey($key) '
                    '? Optional.of($expression) : const Optional.absent(),'
                : '          ${field.name}: $expression,',
          );
        }
        decoded.writeln('        );');
      }
      decodeCases.add(
        '      case ${dartSingleQuotedString(member.literal)}:\n'
        '${decoded.toString().trimRight()}',
      );
    }

    context.addDeclaration(typeName, declaration.toString().trimRight());
    final encodeName = _unionCodecName(
      'encode',
      typeName,
      shared: shared != null,
    );
    context.addCodec(
      encodeName,
      'Map<String, dynamic> $encodeName($typeName value) {\n'
      '  switch (value) {\n'
      '${encodeCases.join('\n')}\n'
      '  }\n'
      '}',
    );
    final discriminatorKey = dartSingleQuotedString(union.discriminator);
    final decodeName = _unionCodecName(
      'decode',
      typeName,
      shared: shared != null,
    );
    context.addCodec(
      decodeName,
      '$typeName $decodeName(dynamic raw) {\n'
      "  final map = expectMap(raw, label: '$typeName');\n"
      '  if (!map.containsKey($discriminatorKey)) {\n'
      '    throw FormatException('
      '${dartSingleQuotedString('Missing discriminator "${union.discriminator}" for $typeName')}'
      ');\n'
      '  }\n'
      "  final discriminator = expectString(\n"
      '    map[$discriminatorKey],\n'
      "    label: '$typeName${_naming.typeName(union.discriminator)}',\n"
      '  );\n'
      '  switch (discriminator) {\n'
      '${decodeCases.join('\n')}\n'
      '    default:\n'
      "      throw FormatException(\n"
      "        'Unknown $typeName discriminator: \$discriminator',\n"
      '      );\n'
      '  }\n'
      '}',
    );

    return _namedUnionMappedType(
      typeName,
      nullable: nullable,
      shared: shared != null,
    );
  }

  MappedType _namedUnionMappedType(
    String typeName, {
    required bool nullable,
    required bool shared,
    String? codecTypeName,
  }) {
    final dartType =
        nullable
            ? DartNullableType(DartNamedType(typeName))
            : DartNamedType(typeName);
    final encode = _unionCodecName(
      'encode',
      codecTypeName ?? typeName,
      shared: shared,
    );
    final decode = _unionCodecName(
      'decode',
      codecTypeName ?? typeName,
      shared: shared,
    );
    return MappedType(
      dartType: dartType,
      encode:
          nullable
              ? _nullableEncode((expression) => '$encode($expression)')
              : (expression) => '$encode($expression)',
      decode:
          (expression) =>
              nullable
                  ? '$expression == null ? null : $decode($expression)'
                  : '$decode($expression)',
    );
  }

  String _unionCodecName(
    String operation,
    String typeName, {
    required bool shared,
  }) => shared ? '$operation$typeName' : '_$operation$typeName';

  /// Wraps [innerEncode] so it accepts a nullable expression.
  ///
  /// A `expr == null ? null : <encode(expr)>` ternary only compiles when
  /// `expr` is a promotable local; encoding an `Optional<T?>` field reads the
  /// non-promotable `Optional.value` getter, so the null check must bind a
  /// promoted variable instead. A switch expression does exactly that. When
  /// the inner encode is the identity, no null handling is needed at all.
  ExpressionRenderer _nullableEncode(ExpressionRenderer innerEncode) {
    const probe = r'probe$';
    if (innerEncode(probe) == probe) {
      return _identityExpression;
    }
    return (expression) =>
        'switch ($expression) { null => null, final v\$ => '
        '${innerEncode(r'v$')} }';
  }

  String _renderUnionEncode(String typeName, List<_UnionCase> cases) {
    final buffer = StringBuffer(
      'dynamic _encode$typeName($typeName value) {\n',
    );
    buffer.writeln('  switch (value) {');
    for (final unionCase in cases) {
      buffer.writeln(
        '    case ${unionCase.className}(value: final inner):'
        ' return ${unionCase.mappedType.encode('inner')};',
      );
    }
    buffer
      ..writeln('  }')
      ..write('}');
    return buffer.toString();
  }

  String _renderUnionDecode(String typeName, List<_UnionCase> cases) {
    final buffer = StringBuffer('$typeName _decode$typeName(dynamic raw) {\n');
    buffer.writeln('  final errors = <String>[];');
    for (final unionCase in cases) {
      buffer
        ..writeln('  try {')
        ..writeln(
          '    return ${unionCase.className}'
          '(${unionCase.mappedType.decode('raw')});',
        )
        ..writeln(
          "  } catch (e) { errors.add('${unionCase.className}: \$e'); }",
        );
    }
    buffer
      ..writeln(
        "  throw FormatException("
        "'Expected $typeName but received \${describeType(raw)}.\\n'"
        "    'Tried: \${errors.join(\", \")}');",
      )
      ..write('}');
    return buffer.toString();
  }

  List<ConvexType> _removeRedundantLiteralMembers(List<ConvexType> members) {
    final coveredScalarTags =
        members
            .where((type) => type is! ConvexLiteralType)
            .map(_scalarLiteralCoverageTag)
            .whereType<String>()
            .toSet();
    if (coveredScalarTags.isEmpty) {
      return members;
    }
    return members
        .where(
          (type) =>
              type is! ConvexLiteralType ||
              !coveredScalarTags.contains(_runtimeTag(type)),
        )
        .toList();
  }

  List<ConvexType> _removeDuplicateLiteralMembers(List<ConvexType> members) {
    final result = <ConvexType>[];
    for (final member in members) {
      if (member is! ConvexLiteralType) {
        result.add(member);
        continue;
      }
      final alreadySeen = result.whereType<ConvexLiteralType>().any(
        (existing) => _literalValuesEqual(existing.value, member.value),
      );
      if (!alreadySeen) {
        result.add(member);
      }
    }
    return result;
  }

  void _assertUnionCanBeDecoded(
    List<ConvexType> members,
    String suggestedName,
  ) {
    for (var leftIndex = 0; leftIndex < members.length; leftIndex += 1) {
      for (
        var rightIndex = leftIndex + 1;
        rightIndex < members.length;
        rightIndex += 1
      ) {
        final left = members[leftIndex];
        final right = members[rightIndex];
        final leftTag = _runtimeTag(left);
        if (leftTag != _runtimeTag(right)) {
          continue;
        }
        if (left is ConvexObjectType &&
            right is ConvexObjectType &&
            _hasDistinctRequiredLiteralDiscriminator(left, right)) {
          continue;
        }
        // Distinct literals of the same runtime shape (`'auto'` and `'none'`)
        // never overlap: each case decodes through expectLiteral, which
        // compares the value itself.
        if (left is ConvexLiteralType &&
            right is ConvexLiteralType &&
            !_literalValuesEqual(left.value, right.value)) {
          continue;
        }
        throw TypeMapperException(
          'Ambiguous union "$suggestedName": '
          '${_describeConvexType(left)} and ${_describeConvexType(right)} '
          'both decode from ${_runtimeTagDescription(leftTag)}. Dart cannot '
          'select a safe union case at runtime. Use a broader non-union '
          'validator, or for object unions add a shared required literal '
          'discriminator with distinct values.',
        );
      }
    }
  }

  bool _hasDistinctRequiredLiteralDiscriminator(
    ConvexObjectType left,
    ConvexObjectType right,
  ) {
    for (final entry in left.value.entries) {
      final rightField = right.value[entry.key];
      if (rightField == null || entry.value.optional || rightField.optional) {
        continue;
      }
      final leftType = entry.value.fieldType;
      final rightType = rightField.fieldType;
      if (leftType is ConvexLiteralType &&
          rightType is ConvexLiteralType &&
          !_literalValuesEqual(leftType.value, rightType.value)) {
        return true;
      }
    }
    return false;
  }

  bool _literalValuesEqual(Object? left, Object? right) {
    if (left is num && right is num) {
      return left.toDouble() == right.toDouble();
    }
    return left == right;
  }

  String? _scalarLiteralCoverageTag(ConvexType type) {
    if (type is ConvexBooleanType ||
        type is ConvexNumberType ||
        type is ConvexStringType) {
      return _runtimeTag(type);
    }
    return null;
  }

  String _runtimeTag(ConvexType type) {
    if (type is ConvexNullType) {
      return 'null';
    }
    if (type is ConvexBooleanType) {
      return 'boolean';
    }
    if (type is ConvexNumberType) {
      return 'number';
    }
    if (type is ConvexBigIntType || type is ConvexCommitTsType) {
      return 'bigint';
    }
    if (type is ConvexStringType ||
        type is ConvexIdType ||
        type is ConvexFunctionHandleType) {
      return 'string';
    }
    if (type is ConvexBytesType) {
      return 'bytes';
    }
    if (type is ConvexArrayType) {
      return 'array';
    }
    if (type is ConvexObjectType || type is ConvexRecordType) {
      return 'map';
    }
    if (type is ConvexLiteralType) {
      final value = type.value;
      if (value == null) {
        return 'null';
      }
      if (value is bool) {
        return 'boolean';
      }
      if (value is num) {
        return 'number';
      }
      if (value is String) {
        return 'string';
      }
      return value.runtimeType.toString();
    }
    if (type is ConvexAnyType) {
      return 'any';
    }
    return type.type;
  }

  String _runtimeTagDescription(String tag) {
    return switch (tag) {
      'array' => 'a Dart List',
      'bigint' => 'a Dart BigInt',
      'boolean' => 'a Dart bool',
      'bytes' => 'Uint8List bytes',
      'map' => 'a Dart Map',
      'number' => 'a Dart num',
      'string' => 'a Dart String',
      _ => 'the same Dart runtime shape "$tag"',
    };
  }

  String _describeConvexType(ConvexType type) {
    if (type is ConvexLiteralType) {
      return 'literal(${_literalMessage(type.value)})';
    }
    if (type is ConvexIdType) {
      return 'id(${type.tableName})';
    }
    if (type is ConvexArrayType) {
      return 'array';
    }
    if (type is ConvexRecordType) {
      return 'record';
    }
    if (type is ConvexObjectType) {
      return 'object';
    }
    return type.type;
  }

  /// Whether [value] is a literal the generator can render as a Dart constant.
  /// JSON decoding only ever yields these scalar shapes (plus `List`/`Map`), so
  /// anything else — e.g. a Convex `$integer`-encoded bigint literal — is
  /// degraded to `dynamic` rather than crashing generation.
  bool _isScalarLiteralValue(Object? value) =>
      value == null || value is bool || value is num || value is String;

  DartType _literalDartType(Object? value) {
    if (value == null) {
      return const DartPrimitiveType('Null');
    }
    if (value is bool) {
      return const DartPrimitiveType('bool');
    }
    if (value is num) {
      return const DartPrimitiveType('double');
    }
    if (value is String) {
      return const DartPrimitiveType('String');
    }
    throw TypeMapperException('Unsupported literal value "$value"');
  }

  String _literalCode(Object? value) {
    if (value == null) {
      return 'null';
    }
    if (value is String) {
      return dartSingleQuotedString(value);
    }
    if (value is num) {
      return value.toDouble().toString();
    }
    if (value is bool) {
      return value.toString();
    }
    throw TypeMapperException('Unsupported literal value "$value"');
  }

  static String _literalMessage(Object? value) {
    if (value is String) {
      return escapeDartStringContent(value);
    }
    return value.toString();
  }
}

class _UnionCase {
  const _UnionCase({required this.className, required this.mappedType});

  final String className;
  final MappedType mappedType;
}

/// Whether [type] already accepts null, so `copyWith` needs [Optional] to tell
/// "set to null" apart from "keep".
bool _acceptsNull(MappedType type) =>
    type.dartType is DartNullableType ||
    type.annotation == 'dynamic' ||
    type.annotation == 'Null';

String _copyWithParameter(_DiscriminatedField field, {required bool abstract}) {
  final annotation = field.mappedType.annotation;
  if (field.optional) {
    return 'Optional<$annotation>? ${field.name}';
  }
  if (_acceptsNull(field.mappedType)) {
    return 'Optional<$annotation> ${field.name}'
        '${abstract ? '' : ' = const Optional.absent()'}';
  }
  return '$annotation? ${field.name}';
}

String _copyWithArgument(_DiscriminatedField field) {
  final name = field.name;
  if (!field.optional && _acceptsNull(field.mappedType)) {
    return '$name.isDefined ? $name.value : this.$name';
  }
  return '$name ?? this.$name';
}

const _copyWithDoc =
    '  /// Returns a copy with the given fields replaced. Nullable fields take\n'
    '  /// an [Optional], so `Optional.of(null)` clears them.\n';

/// `copyWith` on a sealed base, over the fields every variant shares. Each
/// variant overrides it, so callers need not match on the variant.
String _renderCopyWithSignature(
  String typeName,
  Iterable<_DiscriminatedField> fields, {
  required bool abstract,
}) {
  final buffer = StringBuffer(_copyWithDoc)..writeln('  $typeName copyWith({');
  for (final field in fields) {
    buffer.writeln('    ${_copyWithParameter(field, abstract: abstract)},');
  }
  buffer.write('  });');
  return buffer.toString();
}

String _renderVariantCopyWith(
  String className,
  List<_DiscriminatedField> fields, {
  required bool overridesBase,
}) {
  final buffer = StringBuffer(overridesBase ? '  @override\n' : _copyWithDoc)
    ..writeln('  $className copyWith({');
  for (final field in fields) {
    buffer.writeln('    ${_copyWithParameter(field, abstract: false)},');
  }
  buffer.writeln('  }) => $className(');
  for (final field in fields) {
    buffer.writeln('    ${field.name}: ${_copyWithArgument(field)},');
  }
  buffer.write('  );');
  return buffer.toString();
}

class _DiscriminatedField {
  const _DiscriminatedField({
    required this.rawName,
    required this.name,
    required this.mappedType,
    required this.optional,
  });

  final String rawName;
  final String name;
  final MappedType mappedType;
  final bool optional;
}
