// GENERATED CODE - DO NOT MODIFY BY HAND.
// ignore_for_file: type=lint, unused_element, unused_import, unused_local_variable

import './runtime.dart';
import './schema.dart';

enum ChoiceOrTextUniondec5ba1232d6aa60ChoiceValue {
  aValue('a'),
  bValue('b');

  const ChoiceOrTextUniondec5ba1232d6aa60ChoiceValue(this.value);
  final Object? value;

  static ChoiceOrTextUniondec5ba1232d6aa60ChoiceValue fromJson(dynamic raw) {
    switch (raw) {
      case 'a':
        return ChoiceOrTextUniondec5ba1232d6aa60ChoiceValue.aValue;
      case 'b':
        return ChoiceOrTextUniondec5ba1232d6aa60ChoiceValue.bValue;
      default:
        throw FormatException(
          'Expected one of a, b for ChoiceOrTextUniondec5ba1232d6aa60ChoiceValue',
        );
    }
  }
}

sealed class ChoiceOrTextUniondec5ba1232d6aa60 {
  const ChoiceOrTextUniondec5ba1232d6aa60();
}

final class ChoiceOrTextUniondec5ba1232d6aa60Choice
    extends ChoiceOrTextUniondec5ba1232d6aa60 {
  const ChoiceOrTextUniondec5ba1232d6aa60Choice({required this.value});

  final ChoiceOrTextUniondec5ba1232d6aa60ChoiceValue value;

  /// Returns a copy with the given fields replaced. Nullable fields take
  /// an [Optional], so `Optional.of(null)` clears them.
  ChoiceOrTextUniondec5ba1232d6aa60Choice copyWith({
    ChoiceOrTextUniondec5ba1232d6aa60ChoiceValue? value,
  }) => ChoiceOrTextUniondec5ba1232d6aa60Choice(value: value ?? this.value);
}

final class ChoiceOrTextUniondec5ba1232d6aa60Text
    extends ChoiceOrTextUniondec5ba1232d6aa60 {
  const ChoiceOrTextUniondec5ba1232d6aa60Text({required this.value});

  final String value;

  /// Returns a copy with the given fields replaced. Nullable fields take
  /// an [Optional], so `Optional.of(null)` clears them.
  ChoiceOrTextUniondec5ba1232d6aa60Text copyWith({String? value}) =>
      ChoiceOrTextUniondec5ba1232d6aa60Text(value: value ?? this.value);
}

Map<String, dynamic> encodeChoiceOrTextUniondec5ba1232d6aa60(
  ChoiceOrTextUniondec5ba1232d6aa60 value,
) {
  switch (value) {
    case ChoiceOrTextUniondec5ba1232d6aa60Choice(value: final value):
      return <String, dynamic>{'kind': 'choice', 'value': value.value};
    case ChoiceOrTextUniondec5ba1232d6aa60Text(value: final value):
      return <String, dynamic>{'kind': 'text', 'value': value};
  }
}

ChoiceOrTextUniondec5ba1232d6aa60 decodeChoiceOrTextUniondec5ba1232d6aa60(
  dynamic raw,
) {
  final map = expectMap(raw, label: 'ChoiceOrTextUniondec5ba1232d6aa60');
  if (!map.containsKey('kind')) {
    throw FormatException(
      'Missing discriminator "kind" for ChoiceOrTextUniondec5ba1232d6aa60',
    );
  }
  final discriminator = expectString(
    map['kind'],
    label: 'ChoiceOrTextUniondec5ba1232d6aa60Kind',
  );
  switch (discriminator) {
    case 'choice':
      if (!map.containsKey('value')) {
        throw FormatException(
          'Missing required field "value" for ChoiceOrTextUniondec5ba1232d6aa60Choice',
        );
      }
      return ChoiceOrTextUniondec5ba1232d6aa60Choice(
        value: ChoiceOrTextUniondec5ba1232d6aa60ChoiceValue.fromJson(
          map['value'],
        ),
      );
    case 'text':
      if (!map.containsKey('value')) {
        throw FormatException(
          'Missing required field "value" for ChoiceOrTextUniondec5ba1232d6aa60Text',
        );
      }
      return ChoiceOrTextUniondec5ba1232d6aa60Text(
        value: expectString(
          map['value'],
          label: 'ChoiceOrTextUniondec5ba1232d6aa60TextValue',
        ),
      );
    default:
      throw FormatException(
        'Unknown ChoiceOrTextUniondec5ba1232d6aa60 discriminator: $discriminator',
      );
  }
}
