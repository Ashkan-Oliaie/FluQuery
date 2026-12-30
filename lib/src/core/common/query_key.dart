import 'dart:convert';

import 'package:collection/collection.dart';

/// Query key type - can be a list of dynamic values
typedef QueryKey = List<dynamic>;

/// Utilities for working with query keys
class QueryKeyUtils {
  const QueryKeyUtils._();

  /// Create a query key from various inputs
  static QueryKey from(dynamic key) {
    if (key is QueryKey) return key;
    if (key is String) return [key];
    if (key is List) return key;
    return [key];
  }

  /// Hash a query key for use as a cache key
  static String hashKey(QueryKey key) {
    return _serializeKey(key);
  }

  /// Check if two query keys are equal
  static bool equals(QueryKey a, QueryKey b) {
    return const DeepCollectionEquality().equals(a, b);
  }

  /// Check if a query key matches a filter (prefix matching)
  static bool matchesFilter(QueryKey key, QueryKey filter) {
    if (filter.isEmpty) return true;
    if (key.length < filter.length) return false;

    for (var i = 0; i < filter.length; i++) {
      if (!const DeepCollectionEquality().equals(key[i], filter[i])) {
        return false;
      }
    }
    return true;
  }

  /// Only for recognizing entries written before the 1.3.4 string escaping fix.
  static String legacyHashKey(QueryKey key) => _serializeKey(key, legacy: true);

  static String _serializeKey(dynamic value, {bool legacy = false}) {
    if (value == null) return 'null';
    if (value is String) return legacy ? '"$value"' : jsonEncode(value);
    if (value is num || value is bool) return value.toString();
    String encode(dynamic part) => _serializeKey(part, legacy: legacy);
    if (value is List) {
      return '[${value.map(encode).join(',')}]';
    }
    if (value is Map) {
      final entries = value.entries.toList()
        ..sort((a, b) => legacy
            ? a.key.toString().compareTo(b.key.toString())
            : encode(a.key).compareTo(encode(b.key)));
      return '{${entries.map((e) => '${encode(e.key)}:${encode(e.value)}').join(',')}}';
    }
    if (legacy) return value.toString();
    return '@${jsonEncode(value.runtimeType.toString())}:${jsonEncode(value.toString())}';
  }
}
