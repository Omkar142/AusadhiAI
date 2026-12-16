/// Repository over the encrypted vault collections. All mutations go through
/// [transact] (single encrypted write) so version+schedule+outbox land
/// atomically from the caller's perspective (SCHEDULER_CONTRACT).
library;

import 'vault.dart';

class VaultRepository {
  VaultRepository(this.vault);
  final Vault vault;
  Map<String, dynamic>? _cache;

  Future<Map<String, dynamic>> load() async =>
      _cache ??= await vault.load();

  Future<void> transact(
      Future<void> Function(Map<String, dynamic> data) mut) async {
    final data = await load();
    await mut(data);
    await vault.save(data);
  }

  List<Map<String, dynamic>> collection(
      Map<String, dynamic> data, String name) =>
      ((data[name] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

  /// Re-read from disk (notification actions may have updated native side).
  Future<void> refresh() async => _cache = await vault.load();

  Future<void> deleteProfile(String profileId) async {
    await transact((d) async {
      for (final name in [
        'evidence', 'messages', 'medications', 'versions', 'schedules',
        'occurrences', 'intake_events', 'alarm_mapping', 'alarm_outbox',
        'voice_cache',
      ]) {
        final list = (d[name] as List?) ?? [];
        list.removeWhere((e) =>
            e is Map && (e['profile_id'] == profileId));
        d[name] = list;
      }
      ((d['profiles'] as List?) ?? [])
          .removeWhere((e) => e is Map && e['id'] == profileId);
      (d['audit_events'] as List?)?.add({
        'at': DateTime.now().toUtc().toIso8601String(),
        'event': 'profile_deleted',
      });
    });
  }
}
