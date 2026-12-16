/// On-device English TTS via sherpa-onnx (Piper en_US kristin-medium int8).
/// Pack is bundled as an asset, SHA-256-verified on extraction, then run
/// fully offline. Hindi pack exists upstream (hi_IN rohan) but is NOT
/// shipped until its IITM IndicTTS license is verified and native-speaker
/// pronunciation review passes — see docs/TTS_EVALUATION.md.
/// Only approved-template text may be synthesized by callers.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:piper_phonemize/piper_phonemize.dart' as piper;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../data/vault.dart';
import 'tts_engine.dart';

class BundledPack {
  const BundledPack({
    required this.locale,
    required this.packId,
    required this.modelAsset,
    required this.modelSha256,
    required this.tokensAsset,
    required this.dataDirAssetPrefix,
    required this.espeakFiles,
    required this.licenseNote,
  });
  final String locale;
  final String packId;
  final String modelAsset;
  final String modelSha256;
  final String tokensAsset;
  final String dataDirAssetPrefix;
  final List<String> espeakFiles;
  final String licenseNote;

  static const englishKristin = BundledPack(
    locale: 'en',
    packId: 'piper-en_US-kristin-medium-int8',
    modelAsset: 'assets/tts/en/en_US-kristin-medium.onnx',
    modelSha256:
        '1ad109f578f24dc0008bcf5d2f6e2812ebde2572cf3aa6ce36569a074ee2258a',
    tokensAsset: 'assets/tts/en/tokens.txt',
    dataDirAssetPrefix: 'assets/tts/en/espeak-ng-data',
    espeakFiles: ['en_dict', 'phondata', 'phondata-manifest', 'intonations'],
    licenseNote:
        'Dataset public domain (LibriVox); Piper phoneme set. Model card in assets/tts/en/MODEL_CARD.txt (not bundled at runtime).',
  );
}

class SherpaTtsEngine implements TtsEngine {
  SherpaTtsEngine({this.pack = BundledPack.englishKristin});

  final BundledPack pack;
  sherpa.OfflineTts? _tts;
  bool _bindingsReady = false;
  bool _failed = false;
  final AudioPlayer _player = AudioPlayer();

  /// Last synthesis wall time (benchmark evidence, surfaced in diagnostics).
  int? lastSynthMs;
  int? lastInitMs;

  static const _assetFiles = [
    'assets/tts/en/en_US-kristin-medium.onnx',
    'assets/tts/en/tokens.txt',
  ];

  @override
  bool supports(String locale) => locale == pack.locale && !_failed;

  Future<void> _ensureInit() async {
    if (_tts != null) return;
    if (_failed) throw UnsupportedError('TTS engine failed to initialise');
    final sw = Stopwatch()..start();
    try {
      if (!_bindingsReady) {
        await sherpa.initBindingsAsync();
        _bindingsReady = true;
      }
      final docs = await getApplicationDocumentsDirectory();
      final dir = Directory('${docs.path}/tts/${pack.packId}');
      final modelFile =
          File('${dir.path}/en_US-kristin-medium.onnx');
      if (!await modelFile.exists()) {
        // Extract + verify pack integrity before first use.
        await Directory('${dir.path}/espeak-ng-data').create(recursive: true);
        for (final asset in _assetFiles) {
          final data = await rootBundle.load(asset);
          final bytes = data.buffer.asUint8List(
              data.offsetInBytes, data.lengthInBytes);
          if (asset == pack.modelAsset) {
            final hash = sha256Hex(bytes);
            if (hash != pack.modelSha256) {
              throw StateError('Voice pack integrity check failed');
            }
          }
          final name = asset.split('/').last;
          final target = asset.contains('espeak-ng-data')
              ? '${dir.path}/espeak-ng-data/$name'
              : '${dir.path}/$name';
          await File(target).writeAsBytes(bytes, flush: true);
        }
      } else {
        // Verify an existing extraction still matches the manifest hash.
        final existing = await modelFile.readAsBytes();
        if (sha256Hex(existing) != pack.modelSha256) {
          throw StateError('Voice pack integrity check failed (existing)');
        }
      }
      sherpa.initBindings();
      // sherpa-onnx >= 2.0 removed the espeak frontend: phonemize externally
      // with piper_phonemize (bundled espeak-ng-data) and pass codepoints.
      piper.initBindings();
      final espeakDir = await piper.extractEspeakNgData();
      final rc = piper.PiperPhonemize.initialize(espeakDir);
      if (rc < 0) throw StateError('piper_phonemize initialize failed: $rc');
      _tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          vits: sherpa.OfflineTtsVitsModelConfig(
            model: modelFile.path,
            tokens: '${dir.path}/tokens.txt',
            dataDir: '${dir.path}/espeak-ng-data',
          ),
          numThreads: 2,
        ),
      ));
      lastInitMs = sw.elapsedMilliseconds;
      debugPrint('Sherpa TTS ready in ${lastInitMs}ms');
    } catch (e) {
      _failed = true;
      debugPrint('Sherpa TTS init failed: $e');
      rethrow;
    }
  }

  @override
  Future<List<int>> synthesize(String approvedText, String locale) async {
    if (locale != pack.locale) {
      throw UnsupportedError('No validated voice pack for $locale');
    }
    await _ensureInit();
    final sw = Stopwatch()..start();
    final sentences = piper.PiperPhonemize.phonemize(approvedText, voice: 'en-us')
        .where((s) => s.isNotEmpty)
        .toList();
    if (sentences.isEmpty) throw StateError('Phonemization produced no phonemes');
    final audio = _tts!.generateWithConfig(
      text: '',
      config: sherpa.OfflineTtsGenerationConfig(
        sid: 0,
        speed: 1.0,
        phonemeCodepoints: sentences,
      ),
    );
    lastSynthMs = sw.elapsedMilliseconds;
    debugPrint(
        'Sherpa TTS synth ${lastSynthMs}ms samples=${audio.samples.length} rate=${audio.sampleRate}');
    if (audio.samples.isEmpty) {
      throw StateError('TTS produced no audio');
    }
    return encodeWavPcm16(audio.samples, audio.sampleRate);
  }

  @override
  Future<void> play(List<int> audioBytes) async {
    // Stop/release on completion so no stale playback notification lingers.
    final sub = _player.onPlayerComplete.listen((_) => _player.stop());
    try {
      await _player.play(BytesSource(Uint8List.fromList(audioBytes)));
      await _player.onPlayerComplete.first;
    } finally {
      await sub.cancel();
      await _player.stop();
    }
  }
}

/// 16-bit PCM mono WAV encoder for sherpa Float32 samples in [-1, 1].
List<int> encodeWavPcm16(Float32List samples, int sampleRate) {
  final data = BytesBuilder();
  for (final s in samples) {
    final v = (s.clamp(-1.0, 1.0) * 32767).round();
    data.addByte(v & 0xFF);
    data.addByte((v >> 8) & 0xFF);
  }
  final pcm = data.takeBytes();
  final out = BytesBuilder();
  void tag(String s) => out.add(s.codeUnits);
  void u32(int v) => out.add([
        v & 0xFF,
        (v >> 8) & 0xFF,
        (v >> 16) & 0xFF,
        (v >> 24) & 0xFF
      ]);
  void u16(int v) => out.add([v & 0xFF, (v >> 8) & 0xFF]);
  tag('RIFF');
  u32(36 + pcm.length);
  tag('WAVE');
  tag('fmt ');
  u32(16);
  u16(1); // PCM
  u16(1); // mono
  u32(sampleRate);
  u32(sampleRate * 2);
  u16(2);
  u16(16);
  tag('data');
  u32(pcm.length);
  out.add(pcm);
  return out.takeBytes();
}
