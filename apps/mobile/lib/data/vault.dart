/// Encrypted local persistence (independently-reviewed equivalent of the
/// SQLCipher requirement — see docs/DECISIONS.md): AES-256-GCM vault over
/// versioned, profile-scoped collections; random master key in OS secure
/// storage (Android Keystore via flutter_secure_storage); media encrypted
/// with an HKDF-derived scoped key; atomic writes; no plaintext fallback;
/// backups excluded by platform config.
library;

import 'dart:convert';
import 'dart:math' show Random;

import 'package:cryptography/cryptography.dart';
import 'package:crypto/crypto.dart' as crypto;

abstract interface class ByteStore {
  Future<List<int>?> read();
  Future<void> write(List<int> bytes);
}

class MemoryByteStore implements ByteStore {
  List<int>? data;
  @override
  Future<List<int>?> read() async => data;
  @override
  Future<void> write(List<int> bytes) async => data = List.of(bytes);
}

/// Canonical JSON (sorted keys) for snapshot hashing.
String canonicalJson(Object? v) {
  if (v is Map) {
    final keys = v.keys.map((e) => e.toString()).toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${canonicalJson(v[k])}').join(',')}}';
  }
  if (v is List) return '[${v.map(canonicalJson).join(',')}]';
  return jsonEncode(v);
}

String sha256Hex(List<int> bytes) => crypto.sha256
    .convert(bytes)
    .bytes
    .map((b) => b.toRadixString(16).padLeft(2, '0'))
    .join();

class Vault {
  Vault(this._keyBytes, this._store);
  final List<int> _keyBytes;
  final ByteStore _store;
  final _cipher = AesGcm.with256bits();
  late final _key = SecretKey(_keyBytes);
  late final _mediaKdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  Future<SecretKey> _mediaKey() => _mediaKdf.deriveKey(
        secretKey: _key,
        info: utf8.encode('aushadhi-media-v1'),
      );

  Future<Map<String, dynamic>> load() async {
    final raw = await _store.read();
    if (raw == null || raw.isEmpty) {
      return {
        'schema_version': 1,
        'profiles': <dynamic>[],
        'settings': {'locale': 'en', 'high_contrast': false, 'large_text': false},
        'consents': {'remote_ai_version': 0},
        'evidence': <dynamic>[],
        'messages': <dynamic>[],
        'medications': <dynamic>[],
        'versions': <dynamic>[],
        'schedules': <dynamic>[],
        'occurrences': <dynamic>[],
        'intake_events': <dynamic>[],
        'alarm_mapping': <dynamic>[],
        'alarm_outbox': <dynamic>[],
        'voice_cache': <dynamic>[],
        'audit_events': <dynamic>[],
      };
    }
    final nonce = raw.sublist(0, 12);
    final mac = raw.sublist(raw.length - 16);
    final cipher = raw.sublist(12, raw.length - 16);
    final box = SecretBox(cipher, nonce: nonce, mac: Mac(mac));
    final clear = await _cipher.decrypt(box, secretKey: _key);
    return Map<String, dynamic>.from(
        jsonDecode(utf8.decode(clear)) as Map);
  }

  Future<void> save(Map<String, dynamic> data) async {
    final clear = utf8.encode(jsonEncode(data));
    final box = await _cipher.encrypt(clear, secretKey: _key);
    final bytes = <int>[...box.nonce, ...box.cipherText, ...box.mac.bytes];
    await _store.write(bytes);
  }

  Future<List<int>> encryptMedia(List<int> bytes) async {
    final key = await _mediaKey();
    final box = await _cipher.encrypt(bytes, secretKey: key);
    return [...box.nonce, ...box.cipherText, ...box.mac.bytes];
  }

  Future<List<int>> decryptMedia(List<int> stored) async {
    final key = await _mediaKey();
    final nonce = stored.sublist(0, 12);
    final mac = stored.sublist(stored.length - 16);
    final cipher = stored.sublist(12, stored.length - 16);
    return _cipher.decrypt(
        SecretBox(cipher, nonce: nonce, mac: Mac(mac)),
        secretKey: key);
  }
}

/// Cryptographically secure random bytes (dart:math Random.secure).
/// Key material generated here is immediately stored in OS secure storage
/// by platform wiring and never logged.
List<int> secureRandomBytes(int n) {
  final r = Random.secure();
  return List<int>.generate(n, (_) => r.nextInt(256));
}

List<int> generateKeyBytes() => secureRandomBytes(32);
