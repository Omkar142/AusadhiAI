import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:aushadhi_ai/data/vault.dart';
import 'package:aushadhi_ai/platform/voice_pack_downloader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('downloadable voice packs', () {
    late Directory tmp;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('vp_test');
    });
    tearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    List<int> makeZip({
      String packId = 'piper-hi-test',
      String locale = 'hi',
      String modelContent = 'fake-model-bytes',
      bool traversal = false,
    }) {
      final manifest = {
        'pack_id': packId,
        'locale': locale,
        'model': 'model.onnx',
        'model_sha256': sha256Hex(utf8.encode(modelContent)),
        'tokens': 'tokens.txt',
        'phoneme_voice': 'hi',
      };
      final archive = Archive()
        ..addFile(ArchiveFile.string('manifest.json', jsonEncode(manifest)))
        ..addFile(ArchiveFile.string('model.onnx', modelContent))
        ..addFile(ArchiveFile.string('tokens.txt', 'tok'));
      if (traversal) {
        archive.addFile(ArchiveFile.string('../evil.txt', 'x'));
      }
      return ZipEncoder().encode(archive);
    }

    VoicePackDownloader downloaderFor(List<int> bytes) => VoicePackDownloader(
          fetcher: (uri) async => bytes,
          installRoot: Directory('${tmp.path}/packs'),
        );

    VoicePackDescriptor descFor(List<int> bytes) => VoicePackDescriptor(
          packId: 'piper-hi-test',
          locale: 'hi',
          url: Uri.parse('https://packs.example.invalid/hi.zip'),
          sha256Hex: sha256Hex(bytes),
          sizeBytes: bytes.length,
        );

    test('installs verified pack and finds it by locale', () async {
      final bytes = makeZip();
      final dl = downloaderFor(bytes);
      final dir = await dl.downloadAndInstall(descFor(bytes));
      expect(await File('${dir.path}/model.onnx').exists(), isTrue);
      final found = await dl.findInstalled('hi');
      expect(found, isNotNull);
      expect(found!.manifest.modelFile, 'model.onnx');
      expect(found.manifest.phonemeVoice, 'hi');
      // Idempotent second install.
      final again = await dl.downloadAndInstall(descFor(bytes));
      expect(again.path, dir.path);
    });

    test('rejects tampered archive hash', () async {
      final bytes = makeZip();
      final dl = downloaderFor(bytes);
      final bad = VoicePackDescriptor(
        packId: 'piper-hi-test',
        locale: 'hi',
        url: Uri.parse('https://packs.example.invalid/hi.zip'),
        sha256Hex: '0' * 64,
        sizeBytes: bytes.length,
      );
      expect(() => dl.downloadAndInstall(bad), throwsStateError);
      expect(await dl.findInstalled('hi'), isNull);
    });

    test('rejects path traversal entries', () async {
      final bytes = makeZip(traversal: true);
      final dl = downloaderFor(bytes);
      expect(() => dl.downloadAndInstall(descFor(bytes)), throwsStateError);
      expect(await File('${tmp.path}/evil.txt').exists(), isFalse);
    });

    test('rejects manifest/descriptor mismatch', () async {
      final bytes = makeZip(packId: 'other-pack');
      final dl = downloaderFor(bytes);
      expect(() => dl.downloadAndInstall(descFor(bytes)), throwsStateError);
    });
  });
}
