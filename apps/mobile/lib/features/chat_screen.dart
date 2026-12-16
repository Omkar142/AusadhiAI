import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../app_controller.dart';
import '../core/l10n.dart';
import '../domain/models.dart';
import 'design.dart';
import 'review_screen.dart';

const _demoText =
    'Metformin 500 mg, 1 tablet by mouth with food at 08:00, 1 tablet by mouth with food at 19:00, twice a day, daily, from 2026-12-16 for 5 days';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.controller});
  final AppController controller;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _picker = ImagePicker();
  final _recorder = AudioRecorder();
  final _player = AudioPlayer();
  bool _recording = false;
  int _recSecs = 0;
  Timer? _timer;
  String? _recPath;
  bool _busy = false;

  AppController get c => widget.controller;

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    _player.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _sendText() async {
    final t = _input.text.trim();
    if (t.isEmpty || _busy) return;
    _input.clear();
    setState(() => _busy = true);
    await c.sendText(t);
    if (!mounted) return;
    setState(() => _busy = false);
    _scrollDown();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_busy) return;
    final perm = source == ImageSource.camera
        ? Permission.camera
        : Permission.photos;
    final status = await perm.request();
    if (!status.isGranted && source == ImageSource.camera) {
      _snack('Camera permission was not granted. You can type instead.');
      return;
    }
    final shot = await _picker.pickImage(source: source, imageQuality: 85);
    if (shot == null) return;
    setState(() => _busy = true);
    final bytes = await File(shot.path).readAsBytes();
    await c.addMediaEvidence(kind: 'photo', bytes: bytes);
    if (!mounted) return;
    setState(() => _busy = false);
    _scrollDown();
  }

  Future<void> _toggleRecord() async {
    if (_recording) {
      await _stopRecording();
      return;
    }
    final status = await Permission.microphone.request();
    if (!status.isGranted) {
      _snack('Microphone permission was not granted. You can type instead.');
      return;
    }
    final dir = await getTemporaryDirectory();
    _recPath =
        '${dir.path}/aushadhi_voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
    await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc), path: _recPath!);
    setState(() {
      _recording = true;
      _recSecs = 0;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _recSecs++);
      if (_recSecs >= 60) _stopRecording();
    });
  }

  Future<void> _stopRecording() async {
    _timer?.cancel();
    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {
      path = _recPath;
    }
    if (!mounted) return;
    setState(() => _recording = false);
    final p = path ?? _recPath;
    if (p == null) return;
    final f = File(p);
    if (!await f.exists()) {
      _snack('Recording could not be saved. Please try again.');
      return;
    }
    setState(() => _busy = true);
    final bytes = await f.readAsBytes();
    await c.addMediaEvidence(kind: 'audio', bytes: bytes);
    if (!mounted) return;
    setState(() => _busy = false);
    _scrollDown();
  }

  Future<void> _playEvidence(String evidenceId) async {
    final bytes = await c.loadEvidenceBytes(evidenceId);
    if (bytes == null) {
      _snack('Original recording unavailable on this device.');
      return;
    }
    await _player.play(BytesSource(Uint8List.fromList(bytes)));
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  void _openReview() {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ReviewScreen(controller: c)));
  }

  @override
  Widget build(BuildContext context) {
    final locale = c.locale;
    final msgs = c.messages;
    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Text('Aushadhi AI',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
              SizedBox(width: 8),
              MockBadge(),
            ]),
            Text('Snap. Speak. Remember.',
                style: TextStyle(fontSize: 13, color: AppTokens.emerald)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: locale == 'hi' ? 'समीक्षा करें' : 'Review draft',
            onPressed: c.pendingDraft == null ? null : _openReview,
            icon: Badge(
              isLabelVisible: c.pendingDraft != null && !c.canConfirm,
              label: const Text('!'),
              child: const Icon(Icons.fact_check_outlined),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppTokens.amber.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTokens.amber.withValues(alpha: 0.4)),
            ),
            child: Row(children: [
              const Icon(Icons.science_outlined, size: 18, color: AppTokens.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(mockBanner(locale),
                    style: const TextStyle(fontSize: 13)),
              ),
            ]),
          ),
          if (c.pendingDraft != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Material(
                color: c.canConfirm
                    ? AppTokens.emerald.withValues(alpha: 0.10)
                    : AppTokens.amber.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: _openReview,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      Icon(c.canConfirm ? Icons.check_circle : Icons.help_outline,
                          color: c.canConfirm ? AppTokens.emerald : AppTokens.amber),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          c.canConfirm
                              ? 'Ready to review: ${c.pendingDraft!.fields.medicineLabel ?? ''}'
                              : 'Draft needs your review — tap to clarify',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ]),
                  ),
                ),
              ),
            ),
          Expanded(
            child: msgs.isEmpty
                ? _EmptyState(onDemo: () => _input.text = _demoText)
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    itemCount: msgs.length,
                    itemBuilder: (context, i) =>
                        _Bubble(msg: msgs[i], controller: c, onPlay: _playEvidence),
                  ),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2)),
                SizedBox(width: 10),
                Text('Working on this device…'),
              ]),
            ),
          _Composer(
            controller: _input,
            recording: _recording,
            recSecs: _recSecs,
            onSend: _sendText,
            onCamera: () => _pickPhoto(ImageSource.camera),
            onGallery: () => _pickPhoto(ImageSource.gallery),
            onMic: _toggleRecord,
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onDemo});
  final VoidCallback onDemo;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.chat_bubble_outline_rounded,
                size: 56, color: AppTokens.emerald),
            const SizedBox(height: 16),
            const Text('Tell me what you were told to take',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            const Text(
              'Type it, snap the strip, or record a voice note. '
              'I’ll show everything back for your confirmation before saving — and I never guess a dose.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, height: 1.45),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: onDemo,
              icon: const Icon(Icons.auto_awesome_outlined),
              label: const Text('Try a sample instruction'),
            ),
          ]),
        ),
      );
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.msg, required this.controller, required this.onPlay});
  final Map<String, dynamic> msg;
  final AppController controller;
  final void Function(String evidenceId) onPlay;

  @override
  Widget build(BuildContext context) {
    final isUser = msg['role'] == 'user';
    final kind = (msg['kind'] ?? 'text').toString();
    final text = (msg['text'] ?? '').toString();
    final evidenceId = msg['evidence_id']?.toString();
    final align = isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start;
    final panel = isUser
        ? AppTokens.emerald
        : Theme.of(context).cardColor;
    final fg = isUser ? Colors.white : Theme.of(context).colorScheme.onSurface;
    return Column(crossAxisAlignment: align, children: [
      Container(
        constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.82),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft:
                Radius.circular(isUser ? 20 : 6),
            bottomRight:
                Radius.circular(isUser ? 6 : 20),
          ),
          border: isUser
              ? null
              : Border.all(
                  color: AppTokens.emerald.withValues(alpha: 0.18)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (kind == 'photo' && evidenceId != null)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Row(children: [
                Icon(Icons.photo_outlined, size: 18),
                SizedBox(width: 6),
                Text('Photo saved privately', style: TextStyle(fontSize: 12)),
              ]),
            ),
          if (kind == 'audio' && evidenceId != null) ...[
            Row(children: [
              IconButton(
                tooltip: 'Play original recording',
                onPressed: () => onPlay(evidenceId),
                icon: const Icon(Icons.play_circle_fill, size: 34),
                color: fg,
              ),
              const Expanded(
                child: Text('Original recording (not medical advice)',
                    style: TextStyle(fontSize: 12)),
              ),
            ]),
          ],
          Text(text, style: TextStyle(color: fg, fontSize: 15, height: 1.4)),
          if (!isUser)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Simulated AI • MOCK',
                  style: TextStyle(fontSize: 11, color: AppTokens.amber)),
            ),
        ]),
      ),
    ]);
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.recording,
    required this.recSecs,
    required this.onSend,
    required this.onCamera,
    required this.onGallery,
    required this.onMic,
  });
  final TextEditingController controller;
  final bool recording;
  final int recSecs;
  final VoidCallback onSend;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onMic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
              top: BorderSide(
                  color: AppTokens.emerald.withValues(alpha: 0.15))),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (recording)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.circle, color: Colors.red, size: 12),
                const SizedBox(width: 8),
                Text('Recording… 0:${recSecs.toString().padLeft(2, '0')}  (tap mic to stop)',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ]),
            ),
          Row(children: [
            IconButton(
                tooltip: 'Take photo',
                onPressed: onCamera,
                icon: const Icon(Icons.photo_camera_outlined)),
            IconButton(
                tooltip: 'Choose photo',
                onPressed: onGallery,
                icon: const Icon(Icons.attach_file_rounded)),
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: InputDecoration(
                  hintText: recording
                      ? 'Recording…'
                      : 'Type what you were told…',
                ),
              ),
            ),
            const SizedBox(width: 4),
            recording
                ? FilledButton(
                    onPressed: onMic,
                    style: FilledButton.styleFrom(
                        backgroundColor: Colors.red,
                        shape: const CircleBorder(),
                        padding: const EdgeInsets.all(14)),
                    child: const Icon(Icons.stop),
                  )
                : ValueListenableBuilder<TextEditingValue>(
                    valueListenable: controller,
                    builder: (context, v, _) => v.text.trim().isEmpty
                        ? IconButton(
                            tooltip: 'Record voice note',
                            onPressed: onMic,
                            icon: const Icon(Icons.mic_none_rounded,
                                color: AppTokens.emerald),
                          )
                        : FilledButton(
                            onPressed: onSend,
                            style: FilledButton.styleFrom(
                                shape: const CircleBorder(),
                                padding: const EdgeInsets.all(14)),
                            child: const Icon(Icons.arrow_upward_rounded),
                          ),
                  ),
          ]),
        ]),
      ),
    );
  }
}

/// Re-exported type used by review navigation typing.
typedef DraftFieldsAlias = DraftFields;
