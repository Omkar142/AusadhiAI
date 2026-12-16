/// On-device TTS via sherpa-onnx + piper_phonemize.
/// English pack is bundled (SHA-256 verified on extraction). Additional
/// locales load from integrity-verified downloaded packs installed under
/// `<docs>/tts/dl/<packId>` (see voice_pack_downloader.dart) — a locale
/// without a verified pack reports unsupported and never falls back to a
/// cloud service. Only approved-template text may be synthesized.
library;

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
import 'voice_pack_downloader.dart';

class BundledPack {
  const BundledPack({
    required this.locale,
    required this.packId,
    required this.modelAsset,
    required this.modelSha256,
    required this.tokensAsset,
    required this.licenseNote,
  });
  final String locale;
  final String packId;
  final String modelAsset;
  final String modelSha256;
  final String tokensAsset;
  final String licenseNote;

  static const englishKristin = BundledPack(
    locale: 'en',
    packId: 'piper-en_US-kristin-medium-int8',
    modelAsset: 'assets/tts/en/en_US-kristin-medium.onnx',
    modelSha256:
        '1ad109f578f24dc0008bcf5d2f6e2812ebde2572cf3aa6ce36569a074ee2258a',
    tokensAsset: 'assets/tts/en/tokens.txt',
    licenseNote:
        'Dataset public domain (LibriVox); model card in assets/tts/en/MODEL_CARD.txt.',
  );
}

class SherpaTtsEngine implements TtsEngine {
  SherpaTtsEngine({this.pack = BundledPack.englishKristin});

  final BundledPack pack;
  final _ttsByLocale = <String, sherpa.OfflineTts>{};
  final _voiceByLocale = <String, String>{};
  bool _bindingsReady = false;
  bool _sherpaReady = false;
  bool _phonReady = false;
  final _failedLocales = <String>{};
  final AudioPlayer _player = AudioPlayer();

  int? lastSynthMs;
  int? lastInitMs;

  static const _assetFiles = [
    'assets/tts/en/en_US-kristin-medium.onnx',
    'assets/tts/en/tokens.txt',
  ];

  @override
  bool supports(String locale) =>
      (locale == pack.locale || _downloadedDirSync(locale) != null) &&
      !_failedLocales.contains(locale);

  /// Synchronous existence probe for downloaded packs (set at init time by
  /// directory scan in [_ensureInit]); supports() stays honest before that.
  Directory? _downloadedDirSync(String locale) => _dlCache[locale];
  final _dlCache = <String, Directory>{};

  Future<Directory> _docsDir() async =>
      Directory((await getApplicationDocumentsDirectory()).path);

  Future<void> _scanDownloaded() async {
    try {
      final docs = await _docsDir();
      final dlRoot = Directory('${docs.path}/tts/dl');
      _dlCache.clear();
      if (!await dlRoot.exists()) return;
      await for (final e in dlRoot.list()) {
        if (e is Directory && !e.path.endsWith('.tmp')) {
          final manifest = File('${e.path}/manifest.json');
          if (await manifest.exists()) {
            // Locale parsed lazily at init; existence is enough for supports().
            _dlCache[e.path.split(Platform.pathSeparator).last] = e;
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _ensureInit(String locale) async {
    if (_ttsByLocale.containsKey(locale)) return;
    if (_failedLocales.contains(locale)) {
      throw UnsupportedError('TTS engine failed to initialise for $locale');
    }
    final sw = Stopwatch()..start();
    try {
      if (!_bindingsReady) {
        await sherpa.initBindingsAsync();
        _bindingsReady = true;
      }
      if (!_sherpaReady) {
        sherpa.initBindings();
        _sherpaReady = true;
      }
      if (!_phonReady) {
        piper.initBindings();
        final espeakDir = await piper.extractEspeakNgData();
        final rc = piper.PiperPhonemize.initialize(espeakDir);
        if (rc < 0) throw StateError('piper_phonemize initialize failed: $rc');
        _phonReady = true;
      }

      final docs = await _docsDir();
      String modelPath;
      String tokensPath;
      String voice;
      if (locale == pack.locale) {
        final dir = Directory('${docs.path}/tts/${pack.packId}');
        final modelFile = File('${dir.path}/en_US-kristin-medium.onnx');
        if (!await modelFile.exists()) {
          await dir.create(recursive: true);
          for (final asset in _assetFiles) {
            final data = await rootBundle.load(asset);
            final bytes =
                data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
            if (asset == pack.modelAsset &&
                sha256Hex(bytes) != pack.modelSha256) {
              throw StateError('Voice pack integrity check failed');
            }
            final name = asset.split('/').last;
            await File('${dir.path}/$name').writeAsBytes(bytes, flush: true);
          }
        } else if (sha256Hex(await modelFile.readAsBytes()) !=
            pack.modelSha256) {
          throw StateError('Voice pack integrity check failed (existing)');
        }
        modelPath = modelFile.path;
        tokensPath = '${dir.path}/tokens.txt';
        voice = 'en-us';
      } else {
        await _scanDownloaded();
        final downloader = VoicePackDownloader(
          fetcher: (uri) async => throw UnsupportedError('no fetcher'),
          installRoot: Directory('${docs.path}/tts/dl'),
        );
        final found = await downloader.findInstalled(locale);
        if (found == null) {
          throw UnsupportedError('No installed voice pack for $locale');
        }
        _dlCache[locale] = found.dir;
        modelPath = '${found.dir.path}/${found.manifest.modelFile}';
        tokensPath = '${found.dir.path}/${found.manifest.tokensFile}';
        voice = found.manifest.phonemeVoice;
      }
      _voiceByLocale[locale] = voice;
      _ttsByLocale[locale] = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
        model: sherpa.OfflineTtsModelConfig(
          vits: sherpa.OfflineTtsVitsModelConfig(
            model: modelPath,
            tokens: tokensPath,
          ),
          numThreads: 2,
        ),
      ));
      lastInitMs = sw.elapsedMilliseconds;
      debugPrint('Sherpa TTS ready ($locale) in ${lastInitMs}ms');
    } catch (e) {
      _failedLocales.add(locale);
      debugPrint('Sherpa TTS init failed ($locale): $e');
      rethrow;
    }
  }

  @override
  Future<List<int>> synthesize(String approvedText, String locale) async {
    if (locale != pack.locale && !_dlCache.containsKey(locale)) {
      // One scan attempt so a freshly downloaded pack becomes usable.
      await _scanDownloaded();
      final dir = await Directory(
              '${(await _docsDir()).path}/tts/dl')
          .exists();
      if (!dir && locale != pack.locale) {
        throw UnsupportedError('No validated voice pack for $locale');
      }
    }
    await _ensureInit(locale);
    final tts = _ttsByLocale[locale];
    if (tts == null) throw UnsupportedError('No voice pack for $locale');
    final sw = Stopwatch()..start();
    final sentences = piper.PiperPhonemize.phonemize(approvedText,
            voice: _voiceByLocale[locale] ?? 'en-us')
        .where((s) => s.isNotEmpty)
        .toList();
    if (sentences.isEmpty) throw StateError('Phonemization produced no phonemes');
    final audio = tts.generateWithConfig(
      text: '',
      config: sherpa.OfflineTtsGenerationConfig(
        sid: 0,
        speed: 1.0,
        phonemeCodepoints: sentences,
      ),
    );
    lastSynthMs = sw.elapsedMilliseconds;
    debugPrint(
        'Sherpa TTS synth ($locale) ${lastSynthMs}ms samples=${audio.samples.length} rate=${audio.sampleRate}');
    if (audio.samples.isEmpty) {
      throw StateError('TTS produced no audio');
    }
    return encodeWavPcm16(audio.samples, audio.sampleRate);
  }

  @override
  Future<void> play(List<int> audioBytes) async {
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
  void u32(int v) =>
      out.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  void u16(int v) => out.add([v & 0xFF, (v >> 8) & 0xFF]);
  tag('RIFF');
  u32(36 + pcm.length);
  tag('WAVE');
  tag('fmt ');
  u32(16);
  u16(1);
  u16(1);
  u32(sampleRate);
  u32(sampleRate * 2);
  u16(2);
  u16(16);
  tag('data');
  u32(pcm.length);
  out.add(pcm);
  return out.takeBytes();
}
