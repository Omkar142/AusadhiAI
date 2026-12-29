/// Aushadhi AI — app entry point.
/// Key material lives in OS secure storage; vault bytes on disk are
/// AES-256-GCM ciphertext. Default analysis is the on-device mock; when
/// built with --dart-define=GATEWAY_URL=https://... the owner-authorized
/// connected mode (docs/DECISIONS.md D9–D13) becomes available in
/// Settings → Advanced, and only an enrolled device sends anything.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'app_controller.dart';
import 'data/gateway_ai_provider.dart';
import 'data/repository.dart';
import 'data/vault.dart';
import 'domain/mock_ai_provider.dart';
import 'features/chat_screen.dart';
import 'features/design.dart';
import 'features/family_screen.dart';
import 'features/medicines_screen.dart';
import 'features/onboarding_screen.dart';
import 'features/routine_screen.dart';
import 'platform/alarm_scheduler.dart';
import 'platform/sherpa_tts.dart';

class _FileByteStore implements ByteStore {
  _FileByteStore(this._file);
  final File _file;
  @override
  Future<List<int>?> read() async =>
      await _file.exists() ? _file.readAsBytes() : null;
  @override
  Future<void> write(List<int> bytes) async {
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(_file.path);
  }
}

Future<AppController> _buildController() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final evidenceDir = Directory('${docs.path}/evidence_enc');
  await evidenceDir.create(recursive: true);
  final vaultFile = File('${docs.path}/aushadhi_vault.enc');

  var tz = '';
  try {
    tz = await const MethodChannel('com.aushadhi/alarms')
            .invokeMethod<String>('getTimeZoneId') ??
        '';
  } catch (_) {}

  const secure = FlutterSecureStorage();
  const keyName = 'aushadhi_vault_key_v1';
  String? stored;
  try {
    stored = await secure.read(key: keyName);
  } catch (_) {
    stored = null;
  }
  List<int> keyBytes;
  if (stored == null || stored.isEmpty) {
    keyBytes = generateKeyBytes();
    await secure.write(key: keyName, value: base64Encode(keyBytes));
  } else {
    keyBytes = base64Decode(stored);
  }

  final vault = Vault(keyBytes, _FileByteStore(vaultFile));
  late final AppController controller;
  GatewayClient? gateway;
  const gatewayUrl = String.fromEnvironment('GATEWAY_URL');
  if (gatewayUrl.isNotEmpty) {
    gateway = GatewayClient(
      baseUrl: gatewayUrl,
      tokenStore: SecureGatewayTokenStore(storage: secure),
      mediaResolver: (id) => controller.resolveEvidence(id),
    );
  }
  controller = AppController(
    repo: VaultRepository(vault),
    vault: vault,
    ai: const MockAiProvider(),
    gateway: gateway,
    alarms: MethodChannelAlarmScheduler(),
    timeZoneId: tz,
    writeEvidence: (id, bytes) async {
      final encrypted = await vault.encryptMedia(bytes);
      final f = File('${evidenceDir.path}/$id.enc');
      await f.writeAsBytes(encrypted, flush: true);
      return '$id.enc';
    },
    readEvidence: (fileName) async {
      final f = File('${evidenceDir.path}/$fileName');
      return await f.exists() ? f.readAsBytes() : null;
    },
  );
  // On-device Piper voice (English); Hindi pack withheld pending license
  // verification + native review (docs/TTS_EVALUATION.md).
  controller.tts = SherpaTtsEngine();
  await controller.init();
  return controller;
}

void main() async {
  runApp(const _Boot());
}

class _Boot extends StatefulWidget {
  const _Boot();
  @override
  State<_Boot> createState() => _BootState();
}

class _BootState extends State<_Boot> {
  late final Future<AppController> _future = _buildController();
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppController>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          return MaterialApp(
            home: Scaffold(
              body: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                      'Could not open encrypted local storage. Nothing was changed.\n${snap.error}'),
                ),
              ),
            ),
          );
        }
        if (!snap.hasData) {
          return const MaterialApp(
            home: Scaffold(
              body: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(color: AppTokens.emerald),
                  SizedBox(height: 16),
                  Text('Opening your private medication memory…'),
                ]),
              ),
            ),
          );
        }
        return AushadhiApp(controller: snap.data!);
      },
    );
  }
}

class AushadhiApp extends StatelessWidget {
  const AushadhiApp({super.key, required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) => MaterialApp(
        title: 'Aushadhi AI',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light,
            highContrast: controller.highContrast),
        darkTheme:
            buildTheme(Brightness.dark, highContrast: controller.highContrast),
        themeMode: ThemeMode.system,
        builder: (context, child) {
          final mq = MediaQuery.of(context);
          final isDark = mq.platformBrightness == Brightness.dark;
          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: Colors.transparent,
              statusBarIconBrightness:
                  isDark ? Brightness.light : Brightness.dark,
              statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
              systemNavigationBarIconBrightness:
                  isDark ? Brightness.light : Brightness.dark,
            ),
            child: MediaQuery(
            data: mq.copyWith(
              textScaler: controller.largeText
                  ? const TextScaler.linear(1.3)
                  : mq.textScaler.clamp(minScaleFactor: 1.0, maxScaleFactor: 2.0),
            ),
            child: child ?? const SizedBox(),
          ),
          );
        },
        home: controller.loading
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : !controller.onboardingDone
                ? OnboardingScreen(controller: controller)
                : _Shell(controller: controller),
      ),
    );
  }
}

class _Shell extends StatefulWidget {
  const _Shell({required this.controller});
  final AppController controller;
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> with WidgetsBindingObserver {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.controller.reconcile();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Returning from Android Settings: refresh permission + alarms now.
      widget.controller.onResume();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final screens = [
      ChatScreen(
          controller: c, onOpenRoutine: () => setState(() => _index = 2)),
      MedicinesScreen(
          controller: c, onAddMedicine: () => setState(() => _index = 0)),
      RoutineScreen(controller: c),
      FamilyScreen(controller: c),
    ];
    return Scaffold(
      body: IndexedStack(index: _index, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: Badge(
              isLabelVisible: c.pendingDraft != null,
              label: const Text('•'),
              child: const Icon(Icons.chat_bubble_outline_rounded),
            ),
            label: 'Chat',
          ),
          const NavigationDestination(
            icon: Icon(Icons.medication_outlined),
            label: 'Medicines',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: c.todaysOccurrences
                  .any((o) => o['intake'] == null),
              label: const Text('•'),
              child: const Icon(Icons.today_outlined),
            ),
            label: 'Routine',
          ),
          const NavigationDestination(
            icon: Icon(Icons.family_restroom_outlined),
            label: 'Family',
          ),
        ],
      ),
    );
  }
}
