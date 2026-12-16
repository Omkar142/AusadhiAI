/// Local TTS behind an interface. Only approved-template text (rendered from
/// validated fields) may ever reach [TtsEngine.synthesize]. Voice packs are
/// verified by SHA-256 manifest before installation; unsupported locales
/// fail closed to text + alarm + original-recording replay.
library;

import 'dart:typed_data';

import '../data/vault.dart';

enum Capability { unsupported, experimental, validated }

class VoicePackManifest {
  const VoicePackManifest({
    required this.packId,
    required this.locale,
    required this.script,
    required this.source,
    required this.license,
    required this.version,
    required this.sha256,
    required this.sizeBytes,
  });
  final String packId;
  final String locale; // BCP-47
  final String script;
  final String source;
  final String license;
  final String version;
  final String sha256;
  final int sizeBytes;

  bool verifyBytes(List<int> bytes) => sha256Hex(bytes) == sha256;
}

abstract interface class TtsEngine {
  bool supports(String locale);
  Future<List<int>> synthesize(String approvedText, String locale);
  Future<void> play(List<int> audioBytes);
}

/// Honest placeholder used until a benchmarked pack passes Phase 3:
/// reports unsupported and never substitutes a cloud service.
class UnsupportedTtsEngine implements TtsEngine {
  @override
  bool supports(String locale) => false;
  @override
  Future<List<int>> synthesize(String approvedText, String locale) async =>
      throw UnsupportedError('No validated local voice pack for $locale');
  @override
  Future<void> play(List<int> audioBytes) async {}
}

class VoicePackRegistry {
  VoicePackRegistry(this._engine);
  final TtsEngine _engine;
  final _packs = <String, VoicePackManifest>{};

  Capability capabilityFor(String locale) {
    if (!_packs.values.any((p) => p.locale == locale)) {
      return Capability.unsupported;
    }
    return _engine.supports(locale)
        ? Capability.experimental
        : Capability.unsupported;
  }

  List<VoicePackManifest> get packs => _packs.values.toList();

  /// Verify-then-install: hash must match the manifest (integrity) — the
  /// production path additionally requires a signed manifest (see
  /// MULTILINGUAL_TTS pack lifecycle). Returns false on any mismatch and
  /// installs nothing.
  bool install(VoicePackManifest manifest, Uint8List bytes) {
    if (!manifest.verifyBytes(bytes)) return false;
    if (bytes.lengthInBytes != manifest.sizeBytes) return false;
    _packs[manifest.packId] = manifest;
    return true;
  }
}
