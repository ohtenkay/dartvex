import '../generator/naming.dart';
import '../spec/function_spec.dart';
import '../spec/schema_spec.dart';
import 'discriminated_union.dart';
import 'type_identity.dart';

/// A shared document or discriminated union discovered from the Convex schema.
class SharedSchemaType {
  /// Creates shared schema type metadata.
  const SharedSchemaType({
    required this.name,
    required this.fieldName,
    required this.type,
    required this.paths,
    this.isDocument = false,
  });

  /// Whether this type represents a complete table document.
  final bool isDocument;

  /// Generated record or sealed base class name.
  final String name;

  /// Raw schema field or table name establishing semantic identity.
  final String fieldName;

  /// Convex validator represented by this type.
  final ConvexType type;

  /// Schema paths using this union structure or document.
  final List<String> paths;
}

/// Discovers and resolves reusable documents and schema-defined unions.
class SchemaTypeRegistry {
  SchemaTypeRegistry._({
    required this.types,
    required Map<String, SharedSchemaType> byFieldAndIdentity,
    required Map<String, List<SharedSchemaType>> byIdentity,
    required Map<String, SharedSchemaType> documentsByIdentity,
    required Map<String, Map<String, String>> variantNames,
  }) : _byFieldAndIdentity = byFieldAndIdentity,
       _byIdentity = byIdentity,
       _documentsByIdentity = documentsByIdentity,
       _variantNames = variantNames;

  /// Builds a registry from table documents and nested union fields in [schema].
  factory SchemaTypeRegistry.fromSchema(
    SchemaSpec schema, {
    required String discriminator,
    Naming naming = const Naming(),
  }) {
    final byFieldAndIdentity = <String, SharedSchemaType>{};
    final unionsByIdentity = <String, SharedSchemaType>{};
    final documents = <SharedSchemaType>[];

    void register(String fieldName, ConvexType type, String schemaPath) {
      final candidate = _withoutNull(type);
      final union = inspectDiscriminatedUnion(
        candidate,
        discriminator: discriminator,
        naming: naming,
      );
      if (union == null) return;

      final identity = convexTypeIdentity(candidate);
      final shared = unionsByIdentity[identity];
      if (shared != null) {
        shared.paths.add(schemaPath);
        byFieldAndIdentity[_fieldIdentity(fieldName, identity)] = shared;
        return;
      }

      final name = naming.typeName(fieldName);
      final sharedType = SharedSchemaType(
        name: name,
        fieldName: fieldName,
        type: candidate,
        paths: <String>[schemaPath],
      );
      byFieldAndIdentity[_fieldIdentity(fieldName, identity)] = sharedType;
      unionsByIdentity[identity] = sharedType;
    }

    void visit(ConvexType type, String? ownerField, String path) {
      if (ownerField != null) {
        register(ownerField, type, path);
      }
      switch (type) {
        case ConvexObjectType(:final value):
          for (final key in value.keys.toList()..sort()) {
            visit(value[key]!.fieldType, key, '$path.$key');
          }
        case ConvexArrayType(:final value):
          visit(value, ownerField, '$path[]');
        case ConvexRecordType(:final values):
          visit(values.fieldType, ownerField, '$path{}');
        case ConvexUnionType(:final value):
          for (var index = 0; index < value.length; index += 1) {
            visit(value[index], null, '$path|$index');
          }
        default:
          break;
      }
    }

    final tables =
        schema.tables.toList()
          ..sort((left, right) => left.name.compareTo(right.name));
    for (final table in tables) {
      final documentType = _documentType(table.documentType, table.name);
      if (documentType != null) {
        documents.add(
          SharedSchemaType(
            name: '${naming.typeName(table.name)}Document',
            fieldName: table.name,
            type: documentType,
            paths: <String>[table.name],
            isDocument: true,
          ),
        );
      }
      visit(table.documentType, null, table.name);
    }

    final nameCounts = <String, int>{};
    for (final type in [...unionsByIdentity.values, ...documents]) {
      nameCounts.update(type.name, (count) => count + 1, ifAbsent: () => 1);
    }
    // Ambiguous field names do not name a single schema type. The endpoint
    // union registry gives these shapes their canonical generated names.
    final namedUnions = unionsByIdentity.values.where(
      (type) => nameCounts[type.name] == 1,
    );
    final types = <SharedSchemaType>[...namedUnions, ...documents]
      ..sort((left, right) => left.name.compareTo(right.name));
    byFieldAndIdentity.removeWhere((key, type) => nameCounts[type.name] != 1);

    final taggedTypes = {
      for (final type in types)
        if (inspectDiscriminatedUnion(
              type.type,
              discriminator: discriminator,
              naming: naming,
            )
            case final union?)
          type: union,
    };
    final variantCounts = <String, int>{};
    for (final union in taggedTypes.values) {
      for (final member in union.members) {
        variantCounts.update(
          member.className,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
    }
    final reservedNames = {for (final type in types) type.name};
    final shortNames = {
      for (final entry in variantCounts.entries)
        if (entry.value == 1 && !reservedNames.contains(entry.key)) entry.key,
    };
    reservedNames.addAll(shortNames);
    final variantNames = <String, Map<String, String>>{};
    for (final entry in taggedTypes.entries) {
      final names = <String, String>{};
      for (final member in entry.value.members) {
        final name = member.className;
        if (shortNames.contains(name)) {
          names[member.literal] = name;
          continue;
        }
        final prefix = '${entry.key.name}$name';
        var candidate = prefix;
        var suffix = 2;
        while (!reservedNames.add(candidate)) {
          candidate = '$prefix${suffix++}';
        }
        names[member.literal] = candidate;
      }
      variantNames[convexTypeIdentity(entry.key.type)] = names;
    }
    final byIdentity = <String, List<SharedSchemaType>>{};
    for (final type in types) {
      final identity = convexTypeIdentity(type.type);
      byFieldAndIdentity[_fieldIdentity(type.fieldName, identity)] = type;
      (byIdentity[identity] ??= <SharedSchemaType>[]).add(type);
    }
    return SchemaTypeRegistry._(
      types: types,
      byFieldAndIdentity: byFieldAndIdentity,
      byIdentity: byIdentity,
      variantNames: variantNames,
      documentsByIdentity: {
        for (final document in documents)
          convexTypeIdentity(document.type): document,
      },
    );
  }

  /// Shared types in deterministic generated-name order.
  final List<SharedSchemaType> types;

  final Map<String, SharedSchemaType> _byFieldAndIdentity;
  final Map<String, List<SharedSchemaType>> _byIdentity;
  final Map<String, SharedSchemaType> _documentsByIdentity;
  final Map<String, Map<String, String>> _variantNames;

  /// Resolves complete documents, then named or uniquely matching field unions.
  SharedSchemaType? resolve(ConvexType type, {String? fieldName}) {
    final identity = convexTypeIdentity(_withoutNull(type));
    final document = _documentsByIdentity[identity];
    if (document != null) return document;
    if (fieldName != null) {
      final named = _byFieldAndIdentity[_fieldIdentity(fieldName, identity)];
      if (named != null) return named;
    }
    final matches = _byIdentity[identity];
    return matches?.length == 1 ? matches!.single : null;
  }

  /// Resolves a schema variant's shared Dart class name.
  String? variantName(ConvexType type, String literal) =>
      _variantNames[convexTypeIdentity(_withoutNull(type))]?[literal];

  static String _fieldIdentity(String fieldName, String identity) =>
      '$fieldName\u0000$identity';
}

ConvexType? _documentType(ConvexType type, String tableName) {
  if (type is ConvexObjectType) {
    return ConvexObjectType({
      ...type.value,
      '_id': ConvexField(fieldType: ConvexIdType(tableName), optional: false),
      '_creationTime': const ConvexField(
        fieldType: ConvexNumberType(),
        optional: false,
      ),
    });
  }
  if (type is ConvexUnionType) {
    final members =
        type.value.map((member) => _documentType(member, tableName)).toList();
    if (members.every((member) => member != null)) {
      return ConvexUnionType(members.cast<ConvexType>());
    }
  }
  return null;
}

ConvexType _withoutNull(ConvexType type) {
  if (type is! ConvexUnionType) return type;
  final members =
      flattenUnionMembers(
        type.value,
      ).where((member) => !isNullUnionMember(member)).toList();
  return members.length == 1 ? members.single : ConvexUnionType(members);
}

/// Raised when schema naming conventions produce incompatible shared types.
class SchemaTypeRegistryException implements Exception {
  /// Creates a schema type registry error.
  SchemaTypeRegistryException(this.message);

  /// Human-readable failure details.
  final String message;

  @override
  String toString() => message;
}
