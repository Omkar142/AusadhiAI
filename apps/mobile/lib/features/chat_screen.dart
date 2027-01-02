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
  const ChatScreen({super.key, required this.controller, this.onOpenRoutine});
  final AppController controller;
  /// Shell callback: tapping the Today card opens Routine (index 2).
  final VoidCallback? onOpenRoutine;
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _picker = ImagePicker();
  final _recorder = AudioRecorder();
  bool _recording = false;
  int _recSecs = 0;
  Timer? _timer;
  String? _recPath;
  bool _busy = false;
  String? _pendingAudioId;

  AppController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    // Returning users (mostly seniors) must land on the latest message,
    // not the top of old history. Schedule a correction after layout
    // settles (tall cards grow the extent during the first frames).
    if (widget.controller.messages.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        void settle() {
          if (_scroll.hasClients &&
              _scroll.position.pixels < _scroll.position.maxScrollExtent) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
          }
        }

        settle();
        WidgetsBinding.instance.addPostFrameCallback((_) => settle());
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _recorder.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: MediaQuery.of(context).disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 300),
            curve: Curves.easeOut);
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

  void _cancelBusy() {
    c.cancelPending();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_busy) return;
    if (source == ImageSource.camera) {
      final status = await Permission.camera.request();
      if (!status.isGranted) {
        _snack('Camera permission was not granted. You can type instead.');
        return;
      }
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
      await _stopRecording(send: true);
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
      if (_recSecs >= 60) _stopRecording(send: true);
    });
  }

  Future<void> _stopRecording({required bool send}) async {
    _timer?.cancel();
    String? path;
    try {
      path = await _recorder.stop();
    } catch (_) {
      path = _recPath;
    }
    if (mounted) setState(() => _recording = false);
    final p = path ?? _recPath;
    if (p == null) return;
    if (!send) {
      _snack('Recording discarded.');
      return;
    }
    final f = File(p);
    if (!await f.exists()) {
      _snack('Recording could not be saved. Please try again.');
      return;
    }
    // Frictionless + zero-cost: stopping saves LOCALLY only. Nothing is
    // sent (no API tokens) until the user taps Send on the preview.
    setState(() => _busy = true);
    final bytes = await f.readAsBytes();
    final id = await c.saveRecordingLocally(bytes,
        durationSecs: _recSecs.toDouble());
    if (!mounted) return;
    setState(() => _busy = false);
    if (id != null) {
      _pendingAudioId = id;
      _snack('Saved on this phone. Tap Send when ready — nothing was sent yet.');
    }
    _scrollDown();
  }

  Future<void> _sendPendingAudio() async {
    final id = _pendingAudioId;
    if (id == null || _busy) return;
    setState(() {
      _busy = true;
      _pendingAudioId = null;
    });
    await c.sendRecordingForAnalysis(id);
    if (!mounted) return;
    setState(() => _busy = false);
    _scrollDown();
  }

  Future<void> _discardPendingAudio() async {
    final id = _pendingAudioId;
    if (id == null) return;
    setState(() => _pendingAudioId = null);
    await c.discardLocalRecording(id);
    if (!mounted) return;
    _snack('Recording deleted. It was never sent.');
    _scrollDown();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _openReview() {
    Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ReviewScreen(controller: c)));
  }

  Future<void> _speakReadBack() async {
    final d = c.pendingDraft;
    if (d == null) return;
    final text = renderReadBack(d.fields, c.locale).join('. ');
    final ok = await c.speakApproved(text);
    if (!ok) {
      _snack('Voice isn’t available yet in this demo — the text is shown above. '
          'Your own voice notes can always be replayed.');
    }
  }

  String get _greeting {
    final h = DateTime.now().hour;
    if (c.locale == 'hi') return h < 12 ? 'सुप्रभात' : h < 17 ? 'नमस्ते' : 'शुभ संध्या';
    return h < 12 ? 'Good morning' : h < 17 ? 'Hello' : 'Good evening';
  }

  @override
  Widget build(BuildContext context) {
    final locale = c.locale;
    final msgs = c.messages;
    return Scaffold(
      // Keyboard must push the composer up, never cover it (P1 review).
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        title: LayoutBuilder(builder: (context, constraints) {
          final narrow = constraints.maxWidth < 340;
          return Row(children: [
            const BrandMark(size: 38),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                  key: const ValueKey('chat-app-name'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Aushadhi AI',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800),
                        overflow: TextOverflow.ellipsis),
                    if (!narrow)
                      Text('Your medicine companion',
                          style: TextStyle(
                              fontSize: 13,
                              color: AppTokens.softText(context)),
                          overflow: TextOverflow.ellipsis),
                  ]),
            ),
            MockBadge(connected: c.connectedAiActive, locale: c.locale),
          ]);
        }),
        actions: [
          TextButton.icon(
            onPressed: c.pendingDraft == null ? null : _openReview,
            icon: Badge(
              isLabelVisible: c.pendingDraft != null && !c.canConfirm,
              label: const Text('!'),
              child: const Icon(Icons.fact_check_outlined, size: 22),
            ),
            label: Text(locale == 'hi' ? 'समीक्षा' : 'Review'),
          ),
        ],
      ),
      body: Column(children: [
        // One-tap AI connect: real users must never hunt through
        // Settings or paste invite codes. Shown only while
        // disconnected and only in gateway-configured builds.
        if (c.gateway != null && !c.connectedAiActive)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: c.gatewayBusy
                    ? null
                    : () async {
                        final ok = await c.quickConnect();
                        if (!mounted) return;
                        setState(() {});
                        _snack(ok
                            ? 'Aushadhi Saathi is on. You can now send photo, voice, or text.'
                            : (c.gatewayError ??
                                'Could not connect yet — check internet and try again.'));
                      },
                icon: Icon(c.gatewayBusy
                    ? Icons.hourglass_top_rounded
                    : Icons.cloud_done_outlined),
                label: Text(c.gatewayBusy
                    ? 'Connecting…'
                    : (locale == 'hi' ? 'AI जोड़ें' : 'Connect AI')),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(52, 56),
                  textStyle: const TextStyle(fontSize: 18),
                ),
              ),
            ),
          ),
        // Today / next-dose card: seniors must see "what's next"
        // without switching tabs. Live occurrences only.
        Builder(builder: (context) {
          final today = c.todaysOccurrences;
          if (today.isEmpty) return const SizedBox.shrink();
          final now = DateTime.now();
          final sorted = [...today]
            ..sort((a, b) => (c.occurrenceInstant(a) ?? now)
                .compareTo(c.occurrenceInstant(b) ?? now));
          final next = sorted.firstWhere(
              (o) => c.occurrenceInstant(o)?.isAfter(now) ?? false,
              orElse: () => sorted.last);
          final medName = c.medications
              .firstWhere((m) => m['id'] == next['medication_id'],
                  orElse: () => {'name': 'Medicine'})['name']
              .toString();
          final when = formatTime12h(
              (next['alert_local_time'] ?? next['alert_time'])?.toString());
          final done = today.where((o) => o['intake'] == 'taken').length;
          final total = today.length;
          // Attention = unlogged doses already due (past or due-now).
          final needsAttention = today.where((o) {
            if (o['intake'] != null) return false;
            final at = c.occurrenceInstant(o);
            return at != null && !at.isAfter(now.add(const Duration(minutes: 15)));
          }).length;
          return Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Card(
              child: InkWell(
                borderRadius: BorderRadius.circular(24),
                onTap: widget.onOpenRoutine,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(children: [
                    const Icon(Icons.alarm_on_outlined,
                        color: AppTokens.emerald, size: 28),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              locale == 'hi'
                                  ? 'आज की दवाइयां: $done/$total ली गईं'
                                  : 'Today: $done of $total taken',
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: AppTokens.inkSoft),
                            ),
                            if (needsAttention > 0)
                              Text(
                                locale == 'hi'
                                    ? '$needsAttention खुराक पर ध्यान चाहिए'
                                    : '$needsAttention dose${needsAttention == 1 ? '' : 's'} need${needsAttention == 1 ? 's' : ''} your attention',
                                style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w900,
                                    color: AppTokens.amber),
                              )
                            else
                              Text(
                                locale == 'hi'
                                    ? 'अगली खुराक: $medName — $when'
                                    : 'Next dose: $medName at $when',
                                style: const TextStyle(
                                    fontSize: 17, fontWeight: FontWeight.w900),
                              ),
                          ]),
                    ),
                    const Icon(Icons.chevron_right_rounded,
                        color: AppTokens.inkSoft),
                  ]),
                ),
              ),
            ),
          );
        }),
        Expanded(
          child: msgs.isEmpty
              ? _Welcome(
                  greeting: _greeting,
                  onCamera: () => _pickPhoto(ImageSource.camera),
                  onGallery: () => _pickPhoto(ImageSource.gallery),
                  onVoice: _toggleRecord,
                  onSample: () => _input.text = _demoText,
                  onMissed: () => _input.text = 'I missed a dose today, what should I do?',
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  itemCount: msgs.length + (_busy ? 1 : 0),
                  itemBuilder: (context, i) {
                    if (i >= msgs.length) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Row(children: [
                          TypingDots(),
                          SizedBox(width: 10),
                          Text('Reading carefully…', style: TextStyle(color: AppTokens.inkSoft)),
                        ]),
                      );
                    }
                    // Only the LATEST error bubble keeps Retry — older
                    // failures render without it (one recoverable
                    // message instead of a stack of dead buttons).
                    final isLatestError = msgs[i]['kind'] == 'error' &&
                        msgs.lastIndexWhere((m) => m['kind'] == 'error') == i;
                    // Quick replies only on the LATEST clarify bubble
                    // while a draft is still pending (no stale chips).
                    final isLatestClarify = msgs[i]['kind'] == 'clarify' &&
                        c.pendingDraft != null &&
                        msgs.lastIndexWhere((m) => m['kind'] == 'clarify') ==
                            i;
                    return _Bubble(
                      msg: msgs[i],
                      showRetry: isLatestError,
                      showQuickReplies: isLatestClarify,
                      showCapturePrompt: isLatestClarify,
                      onCapturePhoto: () => _pickPhoto(ImageSource.camera),
                      onCaptureVoice: _toggleRecord,
                      onQuickReply: (send) async {
                        setState(() => _busy = true);
                        await c.sendText(send);
                        if (mounted) setState(() => _busy = false);
                        _scrollDown();
                      },
                      controller: c,
                      onOpenReview: _openReview,
                      onListen: _speakReadBack,
                      onUnknown: () async {
                        await c.noteClarificationUnknown();
                        _scrollDown();
                      },
                      onRetry: () async {
                        setState(() => _busy = true);
                        await c.retryLastFailed();
                        if (mounted) setState(() => _busy = false);
                        _scrollDown();
                      },
                    );
                  },
                ),
        ),
        if (_busy && !_recording)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: TextButton.icon(
              onPressed: _cancelBusy,
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Cancel'),
            ),
          ),
        if (_pendingAudioId != null && !_recording)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                          'Recording saved on this phone. Not transcribed or sent yet — tap “Send for check” to process it, or Delete.',
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _busy ? null : _sendPendingAudio,
                            icon: const Icon(Icons.send_rounded),
                            label: const Text('Send for check'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _discardPendingAudio,
                          icon: const Icon(Icons.delete_outline),
                          label: const Text('Delete'),
                        ),
                      ]),
                    ]),
              ),
            ),
          ),
        // Quick replies live ONLY while the latest assistant message
        // is still an open clarification. Once the conversation moves
        // on (missed-dose answer, saved, error…), stale chips vanish.
        if (c.pendingDraft != null &&
            !_recording &&
            c.pendingBlockers.isNotEmpty &&
            msgs.isNotEmpty &&
            msgs.last['role'] == 'assistant' &&
            msgs.last['kind'] == 'clarify') ...[
          Builder(builder: (context) {
            List<({String label, String send})> replies = const [];
            for (final blocker in c.pendingBlockers) {
              replies = quickRepliesForBlocker(blocker, c.locale);
              if (replies.isNotEmpty) break;
            }
            if (replies.isEmpty) return const SizedBox.shrink();
            return Padding(
              key: const ValueKey('quick-replies-row'),
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  // ALL chips incl. don't-know (last) — one row, no
                  // duplicate full-width button (reviewer P0).
                  for (final chip in replies)
                    SizedBox(
                      height: 56,
                      child: ActionChip(
                        label: Text(chip.label,
                            style: const TextStyle(fontSize: 17)),
                        onPressed: _busy
                            ? null
                            : () async {
                                setState(() => _busy = true);
                                await c.sendText(chip.send);
                                if (mounted) {
                                  setState(() => _busy = false);
                                }
                                _scrollDown();
                              },
                      ),
                    ),
                ],
              ),
            );
          }),
        ],
        if (c.pendingDraft != null && !_recording)
          const Padding(
            padding: EdgeInsets.only(bottom: 2),
            child: Text('Check the medicine above — or type a correction.',
                style: TextStyle(fontSize: 12.5, color: AppTokens.inkSoft)),
          ),
        _Composer(
          controller: _input,
          recording: _recording,
          recSecs: _recSecs,
          onSend: _sendText,
          onCamera: () => _pickPhoto(ImageSource.camera),
          onGallery: () => _pickPhoto(ImageSource.gallery),
          onMic: _toggleRecord,
          onCancelRec: () => _stopRecording(send: false),
        ),
      ]),
    );
  }
}

class _Welcome extends StatelessWidget {
  const _Welcome({
    required this.greeting,
    required this.onCamera,
    required this.onGallery,
    required this.onVoice,
    required this.onSample,
    required this.onMissed,
  });
  final String greeting;
  final VoidCallback onCamera, onGallery, onVoice, onSample, onMissed;

  @override
  Widget build(BuildContext context) => ListView(
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 16),
        children: [

          const Text('What did the doctor or pharmacist tell you\nto take?',
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, height: 1.2, letterSpacing: -0.3)),
          const SizedBox(height: 10),
          const Text(
            'Tell me in your own words — by photo, voice, or text. '
            'I’ll read it back and you confirm before anything is saved. I never guess a dose.',
            style: TextStyle(fontSize: 15.5, height: 1.5, color: AppTokens.inkSoft),
          ),
          const SizedBox(height: 20),
          _ActionTile(
              icon: Icons.photo_camera_outlined,
              tint: const Color(0xFFE7F4EE),
              title: 'Snap the medicine strip',
              body: 'Keep your own photo as proof of what was handed to you',
              onTap: onCamera),
          _ActionTile(
              icon: Icons.mic_none_rounded,
              tint: const Color(0xFFFFF1DC),
              title: 'Send a voice note',
              body: 'Just like WhatsApp — say it naturally',
              onTap: onVoice),
          _ActionTile(
              icon: Icons.photo_library_outlined,
              tint: const Color(0xFFEAF0FE),
              title: 'Choose a photo',
              body: 'From your gallery, saved privately on this phone',
              onTap: onGallery),
          const SizedBox(height: 16),
          const Text('Quick starts',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            ActionChip(
              avatar: const Icon(Icons.auto_awesome_outlined, size: 18, color: AppTokens.emerald),
              label: const Text('Try a sample instruction'),
              onPressed: onSample,
            ),
            ActionChip(
              avatar: const Icon(Icons.help_outline_rounded, size: 18, color: AppTokens.amber),
              label: const Text('I missed a dose'),
              onPressed: onMissed,
            ),
          ]),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppTokens.amber.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTokens.amber.withValues(alpha: 0.35)),
            ),
            child: const Row(children: [
              Icon(Icons.shield_outlined, color: AppTokens.amber),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Demo version: the assistant runs on this phone only. Nothing you add is uploaded.',
                  style: TextStyle(fontSize: 13.5, height: 1.4),
                ),
              ),
            ]),
          ),
        ],
      );
}

class _ActionTile extends StatelessWidget {
  const _ActionTile(
      {required this.icon, required this.tint, required this.title, required this.body, required this.onTap});
  final IconData icon;
  final Color tint;
  final String title;
  final String body;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.symmetric(vertical: 6),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(color: tint, borderRadius: BorderRadius.circular(16)),
                child: Icon(icon, size: 26, color: AppTokens.emeraldDeep),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5)),
                  Text(body, style: const TextStyle(color: AppTokens.inkSoft, fontSize: 14)),
                ]),
              ),
              const Icon(Icons.arrow_forward_ios_rounded, size: 18, color: AppTokens.inkSoft),
            ]),
          ),
        ),
      );
}

class _Bubble extends StatelessWidget {
  const _Bubble({
    required this.msg,
    required this.controller,
    required this.onOpenReview,
    required this.onListen,
    required this.onUnknown,
    required this.onRetry,
    this.showRetry = true,
    this.showQuickReplies = false,
    this.onQuickReply,
    this.showCapturePrompt = false,
    this.onCapturePhoto,
    this.onCaptureVoice,
  });
  final Map<String, dynamic> msg;
  final AppController controller;
  final VoidCallback onOpenReview, onListen, onUnknown, onRetry;
  final bool showRetry;
  final bool showQuickReplies;
  final void Function(String send)? onQuickReply;
  final bool showCapturePrompt;
  final VoidCallback? onCapturePhoto;
  final VoidCallback? onCaptureVoice;

  @override
  Widget build(BuildContext context) {
    final isUser = msg['role'] == 'user';
    final kind = (msg['kind'] ?? 'text').toString();
    final text = (msg['text'] ?? '').toString();
    final evidenceId = msg['evidence_id']?.toString();

    if (!isUser && kind == 'review' && controller.pendingDraft != null) {
      return _ConfirmCard(
        draft: controller.pendingDraft!,
        locale: controller.locale,
        onReview: onOpenReview,
        onListen: onListen,
        onConfirm: () async {
          final ok = await controller.confirmAndSave();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(ok
                    ? (controller.notice ??
                        'Saved privately — reminders are set on this device.')
                    : 'Not saved yet — please complete the review.')));
          }
        },
      );
    }

    final isAlert = kind == 'urgent' || kind == 'missed_dose';
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.86),
        margin: const EdgeInsets.symmetric(vertical: 5),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 11),
        decoration: BoxDecoration(
          gradient: isUser
              ? const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                  colors: [Color(0xFF12876A), Color(0xFF0B5C45)])
              : null,
          color: isUser
              ? null
              : isAlert
                  ? AppTokens.amber.withValues(alpha: 0.12)
                  : Theme.of(context).cardColor,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(22),
            topRight: const Radius.circular(22),
            bottomLeft: Radius.circular(isUser ? 22 : 7),
            bottomRight: Radius.circular(isUser ? 7 : 22),
          ),
          border: isUser
              ? null
              : Border.all(
                  color: isAlert
                      ? AppTokens.amber.withValues(alpha: 0.5)
                      : AppTokens.accent(context).withValues(alpha: 0.22)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (kind == 'photo' && evidenceId != null)
            _PhotoThumb(controller: controller, evidenceId: evidenceId),
          if (kind == 'audio' && evidenceId != null)
            _VoiceBubble(controller: controller, evidenceId: evidenceId),
          if (text.isNotEmpty)
            Text(text,
                style: TextStyle(
                    color: isUser ? Colors.white : null, fontSize: 15.5, height: 1.42)),
          // Clarification offer (V1.4): mockup buttons — set a separate
          // clarification reminder, or confirm later. Only on the
          // latest offer bubble (no stale actions).
          if (!isUser && kind == 'clarify_offer' && showCapturePrompt) ...[
            const SizedBox(height: 12),
            for (final choice in clarificationChoices(controller.locale)) ...[
              SizedBox(
                width: double.infinity,
                height: 56,
                child: choice.send == '__clarify_reminder__'
                    ? FilledButton(
                        onPressed: onQuickReply == null
                            ? null
                            : () => onQuickReply!(choice.send),
                        child: Text(choice.label,
                            style: const TextStyle(fontSize: 17)),
                      )
                    : OutlinedButton(
                        onPressed: onQuickReply == null
                            ? null
                            : () => onQuickReply!(choice.send),
                        child: Text(choice.label,
                            style: const TextStyle(fontSize: 17)),
                      ),
              ),
              const SizedBox(height: 10),
            ],
          ],
          // V1.5 partial-understanding card (latest clarify only,
          // mockup-exact): unconfirmed purpose rows + targeted
          // ambiguity choices + safety footer. Never merged/confirmed.
          if (!isUser &&
              kind == 'clarify' &&
              showCapturePrompt &&
              controller.queuedDrafts.isNotEmpty) ...[
            const SizedBox(height: 12),
            _PartialCard(
              controller: controller,
              onChoice: onQuickReply,
            ),
          ],
          if (!isUser &&
              kind == 'clarify' &&
              controller.pendingDraft != null) ...[
            const SizedBox(height: 12),
            // Mockup capture prompt (latest clarify only): big Photo /
            // Voice choices + quiet Review path. Quick answers live in
            // the dedicated row above the composer.
            if (showCapturePrompt) ...[
              Container(
                key: const ValueKey('capture-prompt-card'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTokens.softFill(context),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                      color: AppTokens.accent(context).withValues(alpha: 0.25)),
                ),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        styleText(controller.locale,
                            'You can also send a photo of the strip or a voice note.',
                            'आप स्ट्रिप की फोटो या वॉयस नोट भी भेज सकते हैं।',
                            'Aap strip ki photo ya voice note bhi bhej sakte hain.',
                            'Apana strip ra photo ki voice note pathai paribe.'),
                        style: TextStyle(
                            fontSize: 14.5,
                            height: 1.4,
                            color: AppTokens.softText(context)),
                      ),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          child: SizedBox(
                            height: 64,
                            child: OutlinedButton.icon(
                              onPressed: onCapturePhoto,
                              icon: const Icon(Icons.photo_camera_outlined),
                              label: const Text('Photo',
                                  style: TextStyle(fontSize: 17)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SizedBox(
                            height: 64,
                            child: OutlinedButton.icon(
                              onPressed: onCaptureVoice,
                              icon: const Icon(Icons.mic_none_rounded),
                              label: const Text('Voice',
                                  style: TextStyle(fontSize: 17)),
                            ),
                          ),
                        ),
                      ]),
                    ]),
              ),
              const SizedBox(height: 8),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onOpenReview,
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Review & complete'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: AppTokens.accentStrong(context),
                ),
              ),
            ),
          ],
          if (!isUser && kind == 'error' && showRetry)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.tonalIcon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
                style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Mockup-exact partial-understanding card: purpose rows with amber
/// Unconfirmed pills, targeted ambiguity buttons, safety footer.
/// Drafts behind it stay unconfirmed — nothing activates from taps
/// except recorded clarification answers.
class _PartialCard extends StatelessWidget {
  const _PartialCard({required this.controller, this.onChoice});
  final AppController controller;
  final void Function(String send)? onChoice;

  @override
  Widget build(BuildContext context) {
    final drafts = [
      if (controller.pendingDraft != null) controller.pendingDraft!,
      ...controller.queuedDrafts,
    ];
    final locale = controller.locale;
    return Container(
      key: const ValueKey('partial-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTokens.softFill(context),
        borderRadius: BorderRadius.circular(18),
        border:
            Border.all(color: AppTokens.accent(context).withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final d in drafts)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Theme.of(context).cardColor,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(children: [
                Icon(Icons.link_rounded,
                    size: 16, color: AppTokens.accent(context)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    d.fields.medicineLabel ?? 'Medicine',
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w600),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTokens.amber.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    styleText(locale, 'Unconfirmed', 'अपू पुष्टि',
                        'Unconfirmed', 'Unconfirmed'),
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppTokens.amber),
                  ),
                ),
              ]),
            ),
          const SizedBox(height: 4),
          for (final choice in ambiguityChoices(locale)) ...[
            SizedBox(
              width: double.infinity,
              height: 56,
              child: OutlinedButton(
                onPressed:
                    onChoice == null ? null : () => onChoice!(choice.send),
                child: Text(choice.label,
                    style: const TextStyle(fontSize: 17)),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            width: double.infinity,
            height: 56,
            child: OutlinedButton(
              onPressed: onChoice == null
                  ? null
                  : () => onChoice!('Alaga instructions achhi'),
              child: Text(
                styleText(locale, 'There are different instructions',
                    'अलग निर्देश हैं', 'Alaga instructions achhi',
                    'Alaga instructions achhi'),
                style: const TextStyle(fontSize: 17),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            styleText(
              locale,
              'Medicine identity and instructions must be clarified before medication reminders are activated.',
              'दवा रिमाइंडर चालू करने से पहले पहचान और निर्देश स्पष्ट करने होंगे।',
              'Medicine identity au instructions must be clarified before medication reminders activate.',
              'Medicine identity au instructions spashta nahale medication reminders activate heba nahi.',
            ),
            style: TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppTokens.softText(context)),
          ),
        ],
      ),
    );
  }
}

class _ConfirmCard extends StatelessWidget {
  const _ConfirmCard({
    required this.draft,
    required this.locale,
    required this.onReview,
    required this.onListen,
    required this.onConfirm,
  });
  final ProposalDraft draft;
  final String locale;
  final VoidCallback onReview, onListen, onConfirm;

  @override
  Widget build(BuildContext context) {
    final f = draft.fields;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.92),
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppTokens.emerald.withValues(alpha: 0.30), width: 1.4),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(locale == 'hi' ? 'कृपया जांचें' : 'Please check',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppTokens.emeraldDeep,
                    letterSpacing: 0.4)),
            const Spacer(),
            IconButton(
              onPressed: onListen,
              tooltip: locale == 'hi' ? 'सुनें' : 'Listen',
              icon: const Icon(Icons.volume_up_outlined,
                  color: AppTokens.emerald),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
          ]),
          const SizedBox(height: 4),
          Text(f.medicineLabel ?? 'Medicine',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
          if (f.printedStrength != null)
            Text('Printed strength: ${f.printedStrength}',
                style: const TextStyle(color: AppTokens.inkSoft)),
          const SizedBox(height: 10),
          for (final a in f.administrations)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                  color: AppTokens.mintSoft, borderRadius: BorderRadius.circular(16)),
              child: Row(children: [
                const Icon(Icons.schedule_rounded, color: AppTokens.emerald),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${doseSummary(a.doseQuantity, a.doseUnit, a.route, a.mealRelation == MealRelation.unknown ? null : mealToJson(a.mealRelation), locale)}'
                    '${a.alertLocalTime != null ? ' • ${a.alertLocalTime}' : ''}',
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
          Text(
              f.ongoingExplicit == true
                  ? '${recurrenceText(f, locale)} • ongoing'
                  : '${recurrenceText(f, locale)} • ${friendlyDate(f.startDate)} to ${friendlyDate(f.endDate)}',
              style: const TextStyle(color: AppTokens.inkSoft, fontSize: 14.5)),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: onConfirm,
                icon: const Icon(Icons.check),
                label: const Text('Yes, save it'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onReview,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Change something'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _PhotoThumb extends StatelessWidget {
  const _PhotoThumb({required this.controller, required this.evidenceId});
  final AppController controller;
  final String evidenceId;
  @override
  Widget build(BuildContext context) => FutureBuilder<List<int>?>(
        future: controller.loadEvidenceBytes(evidenceId),
        builder: (context, snap) {
          final bytes = snap.data;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: bytes == null
                  ? Container(
                      height: 110,
                      width: 180,
                      color: Colors.black.withValues(alpha: 0.18),
                      child: const Center(
                          child: Icon(Icons.photo_outlined, color: Colors.white70, size: 36)),
                    )
                  : Image.memory(Uint8List.fromList(bytes),
                      height: 150, width: 220, fit: BoxFit.cover),
            ),
          );
        },
      );
}

class _VoiceBubble extends StatefulWidget {
  const _VoiceBubble({required this.controller, required this.evidenceId});
  final AppController controller;
  final String evidenceId;
  @override
  State<_VoiceBubble> createState() => _VoiceBubbleState();
}

class _VoiceBubbleState extends State<_VoiceBubble> {
  final _player = AudioPlayer();
  bool _playing = false;
  bool _loaded = false;
  Duration _pos = Duration.zero;
  Duration _dur = Duration.zero;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration>? _durSub;
  StreamSubscription<void>? _doneSub;

  @override
  void initState() {
    super.initState();
    _posSub = _player.onPositionChanged.listen((d) {
      if (mounted) setState(() => _pos = d);
    });
    _durSub = _player.onDurationChanged.listen((d) {
      if (mounted) setState(() => _dur = d);
    });
    _doneSub = _player.onPlayerComplete.listen((_) {
      _player.stop(); // dismiss playback notification promptly
      if (mounted) {
        setState(() {
          _playing = false;
          _pos = Duration.zero;
        });
      }
    });
  }

  @override
  void dispose() {
    _posSub?.cancel();
    _durSub?.cancel();
    _doneSub?.cancel();
    _player.dispose();
    super.dispose();
  }

  String _fmt(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }
    if (!_loaded) {
      final bytes = await widget.controller.loadEvidenceBytes(widget.evidenceId);
      if (bytes == null) return;
      await _player.play(BytesSource(Uint8List.fromList(bytes)));
      _loaded = true;
    } else {
      await _player.resume();
    }
    if (mounted) setState(() => _playing = true);
  }

  @override
  Widget build(BuildContext context) {
    final progress = _dur.inMilliseconds > 0
        ? (_pos.inMilliseconds / _dur.inMilliseconds).clamp(0.0, 1.0)
        : 0.0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        IconButton.filled(
          onPressed: _toggle,
          icon: Icon(_playing ? Icons.pause : Icons.play_arrow_rounded, size: 26),
          style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.22),
              foregroundColor: Colors.white,
              fixedSize: const Size(48, 48)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            WaveformBars(seed: widget.evidenceId, color: Colors.white),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: Colors.white.withValues(alpha: 0.25),
                valueColor: const AlwaysStoppedAnimation(Colors.white),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '${_fmt(_pos)} / ${_dur == Duration.zero ? 'Original recording' : _fmt(_dur)}',
              style: const TextStyle(fontSize: 11.5, color: Colors.white70),
            ),
          ]),
        ),
      ]),
    );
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
    required this.onCancelRec,
  });
  final TextEditingController controller;
  final bool recording;
  final int recSecs;
  final VoidCallback onSend, onCamera, onGallery, onMic, onCancelRec;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Explicit keyboard inset: the composer must ALWAYS sit above the
    // IME, on every keyboard/OEM (reviewer P1 overlap report).
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      top: false,
      bottom: bottomInset <= 0,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(32),
          border: Border.all(
              color: AppTokens.accent(context).withValues(alpha: 0.3)),
          boxShadow: [
            BoxShadow(
                color: Colors.black.withValues(alpha: 0.06),
                blurRadius: 16,
                offset: const Offset(0, 6)),
          ],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (recording)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Semantics(
                  label:
                      'Recording $recSecs seconds. Tap Stop to save on this phone.',
                  child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.circle, color: Colors.red, size: 12),
                        const SizedBox(width: 8),
                        Text(
                            'Recording ${recSecs ~/ 60}:${(recSecs % 60).toString().padLeft(2, '0')}',
                            style: const TextStyle(
                                fontWeight: FontWeight.w800, fontSize: 16)),
                      ]),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: onMic,
                      style: FilledButton.styleFrom(
                          backgroundColor: Colors.red,
                          minimumSize: const Size(52, 52)),
                      icon: const Icon(Icons.stop_rounded),
                      label: const Text('Stop — save on phone'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: onCancelRec,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Discard'),
                  ),
                ]),
                const SizedBox(height: 4),
                const Text('Nothing is sent or charged while recording.',
                    style: TextStyle(fontSize: 13)),
              ]),
            ),
          Row(children: [
            IconButton(
                tooltip: 'Take photo',
                onPressed: onCamera,
                icon: const Icon(Icons.photo_camera_outlined, size: 26)),
            IconButton(
                tooltip: 'Choose photo',
                onPressed: onGallery,
                icon: const Icon(Icons.attach_file_rounded, size: 24)),
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                style: const TextStyle(fontSize: 16),
                decoration: InputDecoration(
                  hintText: recording ? 'Recording…' : 'Message your companion…',
                  filled: false,
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                ),
              ),
            ),
            recording
                ? FilledButton(
                    onPressed: onMic,
                    style: FilledButton.styleFrom(
                        backgroundColor: Colors.red,
                        shape: const CircleBorder(),
                        padding: const EdgeInsets.all(13)),
                    child: const Icon(Icons.stop),
                  )
                : ValueListenableBuilder<TextEditingValue>(
                    valueListenable: controller,
                    builder: (context, v, _) => v.text.trim().isEmpty
                        ? IconButton(
                            tooltip: 'Record voice note',
                            onPressed: onMic,
                            icon: const Icon(Icons.mic_none_rounded,
                                color: AppTokens.emerald, size: 27),
                          )
                        : FilledButton(
                            onPressed: onSend,
                            style: FilledButton.styleFrom(
                                shape: const CircleBorder(),
                                padding: const EdgeInsets.all(13)),
                            child: const Icon(Icons.arrow_upward_rounded),
                          ),
                  ),
          ]),
        ]),
        ),
      ),
    );
  }
}
