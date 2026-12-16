/// Integrity-verified downloadable voice packs (Phase 2/3).
/// Packs are ZIP archives containing manifest.json + model + tokens.
/// Nothing is installed unless: byte size matches, archive SHA-256 matches
/// the descriptor, no path-traversal entries exist, the inner manifest
/// pack_id/locale match, and (when present) the inner model SHA-256
/// matches. Installation is atomic via temp dir + rename.
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import '../data/vault.dart';

typedef PackFetcher = Future<List<int>> Function(Uri uri);

class VoicePackDescriptor {
  const VoicePackDescriptor({
    required this.packId,
    required this.locale,
    required this.url,
    required this.sha256Hex,
    required this.sizeBytes,
  });
  final String packId;
  final String locale; // BCP-47-ish engine locale key ('en', 'hi', …)
  final Uri url;
  final String sha256Hex; // of the ZIP bytes
  final int sizeBytes;
}

class VoicePackManifest {
  const VoicePackManifest({
    required this.packId,
    required this.locale,
    required this.modelFile,
    required this.modelSha256,
    required this.tokensFile,
    required this.phonemeVoice,
  });
  final String packId;
  final String locale;
  final String modelFile;
  final String modelSha256;
  final String tokensFile;
  final String phonemeVoice; // espeak voice for piper_phonemize ('en-us', 'hi'…)

  factory VoicePackManifest.fromJson(Map<String, dynamic> j) =>
      VoicePackManifest(
        packId: (j['pack_id'] ?? '').toString(),
        locale: (j['locale'] ?? '').toString(),
        modelFile: (j['model'] ?? 'model.onnx').toString(),
        modelSha256: (j['model_sha256'] ?? '').toString(),
        tokensFile: (j['tokens'] ?? 'tokens.txt').toString(),
        phonemeVoice: (j['phoneme_voice'] ?? 'en-us').toString(),
      );
}

class VoicePackDownloader {
  VoicePackDownloader({required this.fetcher, required this.installRoot});
  final PackFetcher fetcher;
  final Directory installRoot;

  static const maxPackBytes = 250 * 1024 * 1024;

  Future<Directory> downloadAndInstall(VoicePackDescriptor desc) async {
    final target = Directory('${installRoot.path}/${desc.packId}');
    if (await target.exists()) {
      final existing = await _readManifest(target);
      if (existing != null &&
          existing.packId == desc.packId &&
          existing.locale == desc.locale) {
        return target; // already installed (idempotent)
      }
    }
    final bytes = await fetcher(desc.url);
    if (bytes.length > maxPackBytes) {
      throw StateError('Voice pack too large: ${bytes.length} bytes');
    }
    if (desc.sizeBytes > 0 && bytes.length != desc.sizeBytes) {
      throw StateError('Voice pack size mismatch: ${bytes.length} != ${desc.sizeBytes}');
    }
    if (sha256Hex(bytes) != desc.sha256Hex.toLowerCase()) {
      throw StateError('Voice pack integrity check failed (archive hash)');
    }
    final archive = ZipDecoder().decodeBytes(bytes);
    // Validate every entry name before extracting anything.
    for (final f in archive.files) {
      final name = f.name;
      if (name.startsWith('/') ||
          name.contains('..') ||
          name.contains('\\') && name.contains('..')) {
        throw StateError('Unsafe entry in voice pack: $name');
      }
    }
    final manifestFile =
        archive.files.where((f) => f.name == 'manifest.json').firstOrNull;
    if (manifestFile == null) {
      throw StateError('Voice pack missing manifest.json');
    }
    final manifest = VoicePackManifest.fromJson(
        jsonDecode(utf8.decode(manifestFile.content as List<int>))
            as Map<String, dynamic>);
    if (manifest.packId != desc.packId || manifest.locale != desc.locale) {
      throw StateError('Voice pack manifest does not match descriptor');
    }
    final tmp = Directory('${installRoot.path}/${desc.packId}.tmp');
    if (await tmp.exists()) {
      await tmp.delete(recursive: true);
    }
    await tmp.create(recursive: true);
    for (final f in archive.files) {
      if (!f.isFile) continue;
      final out = File('${tmp.path}/${f.name}');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(f.content as List<int>, flush: true);
    }
    final model = File('${tmp.path}/${manifest.modelFile}');
    if (!await model.exists()) {
      await tmp.delete(recursive: true);
      throw StateError('Voice pack missing model file ${manifest.modelFile}');
    }
    if (manifest.modelSha256.isNotEmpty &&
        sha256Hex(await model.readAsBytes()) !=
            manifest.modelSha256.toLowerCase()) {
      await tmp.delete(recursive: true);
      throw StateError('Voice pack integrity check failed (model hash)');
    }
    if (await target.exists()) {
      await target.delete(recursive: true);
    }
    await tmp.rename(target.path);
    return target;
  }

  Future<VoicePackManifest?> _readManifest(Directory dir) async {
    final f = File('${dir.path}/manifest.json');
    if (!await f.exists()) return null;
    try {
      return VoicePackManifest.fromJson(
          jsonDecode(await f.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// Find an installed downloaded pack for [locale], if any.
  Future<({Directory dir, VoicePackManifest manifest})?> findInstalled(
      String locale) async {
    if (!await installRoot.exists()) return null;
    await for (final entry in installRoot.list()) {
      if (entry is Directory && !entry.path.endsWith('.tmp')) {
        final m = await _readManifest(entry);
        if (m != null && m.locale == locale) {
          return (dir: entry, manifest: m);
        }
      }
    }
    return null;
  }
}
