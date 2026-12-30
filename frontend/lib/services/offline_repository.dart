import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One device repository: public projections in preferences, account documents
/// in the platform's protected store. Never accepts credentials as place data.
class OfflineRepository {
  OfflineRepository({DateTime Function()? clock}) : now = clock ?? DateTime.now;
  static OfflineRepository instance = OfflineRepository();
  final DateTime Function() now;
  static const publicKey = 'evo09_public_v1', privateKey = 'evo09_private_v1';
  static const maxEntries = 160, maxBytes = 2 * 1024 * 1024;
  static const ttl = Duration(days: 30);
  static const secure = FlutterSecureStorage();
  Future<void>? _tail, _privateTail;

  Future<T> privateSerial<T>(Future<T> Function() work) => _enqueue(work, true);
  Future<T> serial<T>(Future<T> Function() work) => _enqueue(work, false);
  Future<T> _enqueue<T>(Future<T> Function() work, bool private) {
    final previous = private ? _privateTail : _tail;
    final result = previous == null
        ? Future<T>.sync(work)
        : previous.then((_) => work());
    final tail = result.then<void>((_) {}, onError: (Object _) {});
    if (private) {
      _privateTail = tail;
    } else {
      _tail = tail;
    }
    return result.whenComplete(() {
      if (private && identical(_privateTail, tail)) _privateTail = null;
      if (!private && identical(_tail, tail)) _tail = null;
    });
  }

  Future<Map<String, dynamic>> _public() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final doc = jsonDecode(prefs.getString(publicKey) ?? '{}');
      if (doc is Map && doc['version'] == 1 && doc['entries'] is Map) {
        final rows = Map<String, dynamic>.from(doc['entries']);
        rows.removeWhere((_, value) {
          final stamp = value is Map
              ? DateTime.tryParse('${value['at']}')
              : null;
          return stamp == null ||
              stamp.isAfter(now()) ||
              now().difference(stamp) >= ttl;
        });
        return rows;
      }
    } catch (_) {
      /* Corrupt or incompatible cache is not authoritative. */
    }
    return {};
  }

  Future<Map<String, dynamic>?> read(String key) => serial(() async {
    final row = (await _public())[key];
    return row is Map ? Map<String, dynamic>.from(row) : null;
  });

  Future<Map<String, dynamic>> publicDocuments() => serial(_public);

  Future<void> put(String key, Object value, DateTime started) =>
      putMany({key: value}, started);

  Future<void> putMany(Map<String, Object> values, DateTime started) => serial(
    () async {
      final rows = await _public();
      for (final entry in values.entries) {
        final old = rows[entry.key];
        if (old is Map && DateTime.parse(old['at'] as String).isAfter(started)) {
          continue;
        }
        rows.remove(entry.key);
        rows[entry.key] = {
          'at': started.toUtc().toIso8601String(),
          'value': entry.value,
        };
      }
      String encode() => jsonEncode({'version': 1, 'entries': rows});
      while (rows.length > maxEntries ||
          utf8.encode(encode()).length > maxBytes) {
        rows.remove(rows.keys.first);
      }
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(publicKey, encode())) {
        throw StateError('storage_unavailable');
      }
    },
  );

  Future<Map<String, dynamic>> privateDocument(int owner) =>
      privateSerial(() async {
        final raw = await secure.read(key: privateKey);
        if (raw == null) return {};
        final doc = jsonDecode(raw);
        return doc is Map && doc['version'] == 1 && doc['owner'] == owner
            ? Map<String, dynamic>.from(doc['data'] as Map)
            : {};
      });

  Future<void> writePrivate(int owner, Map<String, dynamic> data) =>
      privateSerial(() async {
        final encoded = jsonEncode({
          'version': 1,
          'owner': owner,
          'data': data,
        });
        if (utf8.encode(encoded).length > maxBytes) {
          throw StateError('storage_limit');
        }
        await secure.write(key: privateKey, value: encoded);
      });

  Future<void> clearPrivate() =>
      privateSerial(() => secure.delete(key: privateKey));

  Future<void> remove(String key) => serial(() async {
    final rows = await _public();
    rows.remove(key);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      publicKey,
      jsonEncode({'version': 1, 'entries': rows}),
    );
  });

  Future<int?> savedOwner() => privateSerial(() async {
    try {
      final raw = await secure.read(key: privateKey);
      final doc = raw == null ? null : jsonDecode(raw);
      return doc is Map && doc['version'] == 1 ? doc['owner'] as int? : null;
    } catch (_) {
      return null;
    }
  });

  Future<void> bindOwner(int owner) => privateSerial(() async {
    final raw = await secure.read(key: privateKey);
    final doc = raw == null ? null : jsonDecode(raw);
    if (doc is Map && doc['owner'] == owner) return;
    await secure.delete(key: privateKey);
    await secure.write(
      key: privateKey,
      value: jsonEncode({'version': 1, 'owner': owner, 'data': {}}),
    );
  });

  Future<void> updatePrivate(
    int owner,
    void Function(Map<String, dynamic>) change,
  ) => privateSerial(() async {
    final raw = await secure.read(key: privateKey);
    final doc = raw == null ? null : jsonDecode(raw);
    final data = doc is Map && doc['version'] == 1 && doc['owner'] == owner
        ? Map<String, dynamic>.from(doc['data'] as Map)
        : <String, dynamic>{};
    change(data);
    final encoded = jsonEncode({'version': 1, 'owner': owner, 'data': data});
    if (utf8.encode(encoded).length > maxBytes) {
      throw StateError('storage_limit');
    }
    await secure.write(key: privateKey, value: encoded);
  });

  /// Explicit allowlist; no own_review, favorite relation, personal compatibility,
  /// comments, media, profile, coordinates of the device, cookies or tokens.
  static Map<String, dynamic> publicPlace(Map<String, dynamic> value) => {
    for (final key in const [
      'id_local',
      'canonical_id',
      'catalog_id',
      'internal_id',
      'external_id',
      'osm_id',
      'source',
      'nome',
      'endereco',
      'latitude',
      'longitude',
      'categoria',
      'subcategoria',
      'categoria_label',
      'accessibility',
      'external_accessibility',
      'accessibility_data',
      'catalog_provenance',
      'source_updated_at',
      'source_snapshot_at',
      'catalog_snapshot_at',
      'catalog_version',
      'source_url',
      'updated_at',
      'osm_type',
      'osm_license',
      'attribution',
    ])
      if (value.containsKey(key)) key: value[key],
    if (value['linked_local'] is Map)
      'linked_local': publicPlace(
        Map<String, dynamic>.from(value['linked_local'] as Map),
      ),
  };
}
