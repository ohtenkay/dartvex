import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../generator/naming.dart';
import '../spec/function_spec.dart';
import 'discriminated_union.dart';
import 'schema_type_registry.dart';
import 'type_identity.dart';

/// An endpoint union declared once in the generated shared types library.
class SharedTaggedUnion {
  /// Creates a shared definition with its canonical Dart name.
  const SharedTaggedUnion(this.name, this.union);

  /// The canonical Dart base class name.
  final String name;

  /// The discriminator and variants, in canonical order.
  final DiscriminatedUnion union;

  /// The canonical Dart subclass name of [member].
  String variantName(DiscriminatedUnionMember member) =>
      '$name${member.className}';
}

/// Finds tagged unions before any endpoint names are allocated.
class TaggedUnionRegistry {
  /// Collects reusable unions from the supplied validators.
  TaggedUnionRegistry(
    Iterable<ConvexType> validators, {
    required String discriminator,
    required Naming naming,
    required SchemaTypeRegistry? schemaTypes,
  }) {
    final visited = <String>{};
    final identitiesByName = <String, String>{};

    void visit(ConvexType type) {
      if (!visited.add(convexTypeIdentity(type))) return;
      switch (type) {
        case ConvexUnionType(:final value):
          final members =
              flattenUnionMembers(
                value,
              ).where((member) => !isNullUnionMember(member)).toList();
          final candidate = ConvexUnionType(members);
          final union = inspectDiscriminatedUnion(
            candidate,
            discriminator: discriminator,
            naming: naming,
          );
          if (union != null &&
              schemaTypes?.resolve(type) == null &&
              schemaTypes?.resolve(candidate) == null) {
            final normalized =
                candidate.value.map(_orderFields).toList()..sort(_compareTypes);
            final ordered =
                inspectDiscriminatedUnion(
                  ConvexUnionType(normalized),
                  discriminator: discriminator,
                  naming: naming,
                )!;
            final identity = _identity(ordered);
            final tags =
                ordered.members.map((member) => member.className).toList()
                  ..sort();
            final prefix = tags.take(2).join('Or');
            final shortPrefix =
                prefix.length > 48 ? prefix.substring(0, 48) : prefix;
            final digest = sha256.convert(utf8.encode(identity)).toString();
            final name = naming.typeName(
              '${shortPrefix}Union${digest.substring(0, 16)}',
            );
            final previous = identitiesByName[name];
            if (previous != null && previous != identity) {
              throw StateError('Shared tagged union name collision: $name');
            }
            identitiesByName[name] = identity;
            _byIdentity[identity] = SharedTaggedUnion(name, ordered);
          }
          for (final member in members) {
            visit(member);
          }
        case ConvexObjectType(:final value):
          for (final field in value.values) {
            visit(field.fieldType);
          }
        case ConvexArrayType(:final value):
          visit(value);
        case ConvexRecordType(:final keys, :final values):
          visit(keys);
          visit(values.fieldType);
        default:
          break;
      }
    }

    validators.forEach(visit);
  }

  final _byIdentity = <String, SharedTaggedUnion>{};

  /// The shared types in deterministic name order.
  List<SharedTaggedUnion> get types =>
      _byIdentity.values.toList()
        ..sort((left, right) => left.name.compareTo(right.name));

  /// Finds a previously collected definition by validator shape.
  SharedTaggedUnion? resolve(DiscriminatedUnion union) =>
      _byIdentity[_identity(union)];

  static String _identity(DiscriminatedUnion union) => jsonEncode([
    union.discriminator,
    convexTypeIdentity(
      ConvexUnionType([for (final member in union.members) member.object]),
    ),
  ]);
}

int _compareTypes(ConvexType left, ConvexType right) =>
    convexTypeIdentity(left).compareTo(convexTypeIdentity(right));

ConvexField _orderField(ConvexField field) => ConvexField(
  fieldType: _orderFields(field.fieldType),
  optional: field.optional,
);

ConvexType _orderFields(ConvexType type) => switch (type) {
  ConvexObjectType(:final value) => ConvexObjectType({
    for (final key in value.keys.toList()..sort())
      key: _orderField(value[key]!),
  }),
  ConvexArrayType(:final value) => ConvexArrayType(_orderFields(value)),
  ConvexRecordType(:final keys, :final values) => ConvexRecordType(
    keys: _orderFields(keys),
    values: _orderField(values),
  ),
  ConvexUnionType(:final value) => ConvexUnionType(
    value.map(_orderFields).toList()..sort(_compareTypes),
  ),
  _ => type,
};
