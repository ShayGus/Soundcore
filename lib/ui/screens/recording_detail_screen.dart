import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../ai/apple_speech.dart';
import '../../ai/stt_types.dart';
import '../../state/export_catalog.dart';
import '../../state/recorder_controller.dart';
import '../../theme/app_theme.dart';
import '../widgets/inline_player.dart';
import '../widgets/scan_sheet.dart';

class RecordingDetailScreen extends StatefulWidget {
  const RecordingDetailScreen({super.key, required this.reference});

  final RecordingReference reference;

  @override
  State<RecordingDetailScreen> createState() => _RecordingDetailScreenState();
}

class _RecordingDetailScreenState extends State<RecordingDetailScreen> {
  bool _showTranslation = false;
  bool _selectionInitialized = false;
  String? _selectedRecordingLanguage;

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _share(RecordingViewData recording) async {
    final path = recording.path;
    if (path == null || recording.audioLocked) return;
    try {
      final paths = await context
          .read<RecorderController>()
          .prepareLocalSharePaths([path]);
      if (paths.isEmpty) throw StateError('Recording file not found');
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: paths.map(XFile.new).toList(),
          title: recording.title,
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (error) {
      _notice('Could not share. Try again.');
    }
  }

  Future<void> _save(RecordingViewData recording) async {
    if (recording.audioLocked || recording.path == null) return;
    if (Platform.isIOS) return _share(recording);
    try {
      final destination = await getDirectoryPath(
        confirmButtonText: 'Save',
        canCreateDirectories: true,
      );
      if (destination == null || !mounted) return;
      final result = await context.read<RecorderController>().saveLocalCopies([
        recording.path!,
      ], destination);
      _notice(
        result.failed.isEmpty
            ? 'Saved recording${result.transcripts > 0 ? ' and transcript' : ''}'
            : 'Save failed. Try again.',
      );
    } catch (error) {
      _notice('Could not save. Try again.');
    }
  }

  Future<void> _rename(RecordingViewData recording) async {
    final path = recording.path;
    if (path == null || recording.audioLocked) return;
    final label = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: 'Rename recording',
        label: 'Recording name',
        initialName: ExportCatalog.editableLabelFromPath(path),
        maxLength: 100,
        validate: (value) {
          ExportCatalog.renamedFileName(path, value);
          return value.trim();
        },
      ),
    );
    if (label == null || !mounted) return;
    try {
      await context.read<RecorderController>().renameLocalExport(path, label);
    } catch (error) {
      _notice('Could not rename the recording. Check the name and try again.');
    }
  }

  Future<void> _transcribe(
    RecordingViewData recording, {
    String? sourceLanguage,
    bool prepareLanguages = false,
  }) async {
    final controller = context.read<RecorderController>();
    if (recording.audioLocked ||
        recording.processing ||
        controller.fileProcessingBusy) {
      return;
    }
    final apple = controller.speechProvider == SttProvider.apple;
    if (recording.text.isNotEmpty) {
      if (apple) {
        final choice = await showDialog<(String, bool)>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Transcribe again?'),
            scrollable: true,
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('A successful transcription replaces the current text, speaker names, and translation. Existing results are kept if it fails.'),
                const SizedBox(height: 20),
                _AppleTranscriptionForm(
                  reference: widget.reference,
                  initialLanguage:
                      _selectedRecordingLanguage ?? recording.sourceLanguage,
                  enabled: true,
                  retranscribing: true,
                  onLanguageChanged: (language) =>
                      _selectedRecordingLanguage = language,
                  onSubmit: (language, prepare) async =>
                      Navigator.pop(dialogContext, (language, prepare)),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
            ],
          ),
        );
        if (choice == null || !mounted) return;
        sourceLanguage = choice.$1;
        prepareLanguages = choice.$2;
      } else {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Transcribe again?'),
            content: const Text('A successful transcription replaces the current text, speaker names, and translation. Existing results are kept if it fails.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Transcribe again'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
      }
    }
    if (apple && sourceLanguage == null) return;
    await controller.transcribeRecording(
      widget.reference,
      sourceLanguage: apple ? sourceLanguage : null,
      prepareLanguages: apple && prepareLanguages,
    );
  }

  Future<void> _speakers(RecordingViewData recording) async {
    final path = recording.path;
    if (path == null || recording.audioLocked) return;
    final controller = context.read<RecorderController>();
    final speaker = await showModalBottomSheet<TranscriptSpeaker>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .65,
          ),
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(
                  'Speaker names',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
                ),
              ),
              for (final speaker in controller.transcriptSpeakersForPath(path))
                ListTile(
                  title: Text(speaker.displayLabel),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => Navigator.pop(context, speaker),
                ),
            ],
          ),
        ),
      ),
    );
    if (speaker == null || !mounted) return;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        title: 'Rename speaker',
        label: 'Speaker name',
        initialName: speaker.displayLabel,
        maxLength: 40,
        inputKey: const ValueKey('speaker-name-input'),
        validate: (value) {
          final name = value
              .trim()
              .replaceFirst(RegExp(r'[:：]\s*$'), '')
              .trimRight();
          if (name.isEmpty) throw ArgumentError('Enter a speaker name');
          return name;
        },
      ),
    );
    if (name == null || !mounted) return;
    try {
      await controller.renameTranscriptSpeaker(path, speaker.id, name);
    } catch (error) {
      _notice('Could not save the name. Try again.');
    }
  }

  Future<void> _translate(RecordingViewData recording) async {
    final controller = context.read<RecorderController>();
    final languages = controller.appleCapabilities.translationLanguages;
    if (languages.isEmpty) {
      _notice('Apple translation is not supported on this device');
      return;
    }
    final pair = await showDialog<(String, String, bool)>(
      context: context,
      builder: (_) => _TranslationDialog(
        languages: languages,
        preparedSource:
            controller.appleCapabilities.translationStatus ==
                SpeechResourceStatus.ready
            ? controller.appleSourceLanguage
            : null,
        preparedTarget:
            controller.appleCapabilities.translationStatus ==
                SpeechResourceStatus.ready
            ? controller.translationTargetLanguage
            : null,
        source: recording.sourceLanguage ?? controller.appleSourceLanguage,
        target:
            recording.translation?.targetLanguage ??
            controller.translationTargetLanguage,
      ),
    );
    if (pair == null || !mounted) return;
    if (pair.$3) {
      await controller.prepareRecordingTranslation(
        widget.reference,
        sourceLanguage: pair.$1,
        targetLanguage: pair.$2,
      );
    } else {
      await controller.translateRecording(
        widget.reference,
        sourceLanguage: pair.$1,
        targetLanguage: pair.$2,
      );
    }
    if (mounted &&
        controller.recordingView(widget.reference).translation != null) {
      setState(() => _showTranslation = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();
    final recording = c.recordingView(widget.reference);
    if (!_selectionInitialized) {
      _selectionInitialized = true;
      _showTranslation =
          recording.live && recording.mode == SttDisplayMode.translation;
    }
    final translated = recording.translation?.text ?? '';
    final hasTranslation = translated.isNotEmpty;
    final source = normalizeSttText(recording.text);
    final text = _showTranslation && hasTranslation ? translated : source;
    final fileReady = recording.path != null && !recording.audioLocked;
    final canProcess = fileReady && !c.fileProcessingBusy && !c.isLiveSession;
    final canOfferTranslation =
        source.isNotEmpty && !recording.live && c.appleCapabilities.supported;
    final hasReaderHeader =
        recording.processing ||
        recording.error != null ||
        (source.isEmpty && translated.isEmpty) ||
        (recording.path == null && !recording.live && !recording.audioLocked);
    final hasSpeakers =
        recording.path != null &&
        c.transcriptSpeakersForPath(recording.path!).isNotEmpty;

    return Scaffold(
      key: ValueKey('recording-detail-${widget.reference.key}'),
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bgCard,
        title: Text(
          recording.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        titleTextStyle: Theme.of(context).textTheme.titleMedium?.copyWith(
          color: AppColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        actions: [
          IconButton(
            tooltip: 'Share recording',
            onPressed: fileReady ? () => _share(recording) : null,
            icon: const Icon(Icons.ios_share_rounded),
          ),
          PopupMenuButton<String>(
            tooltip: 'More options',
            onSelected: (action) {
              switch (action) {
                case 'rename':
                  _rename(recording);
                case 'save':
                  _save(recording);
                case 'transcribe':
                  _transcribe(recording);
                case 'speakers':
                  _speakers(recording);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'rename',
                enabled: fileReady,
                child: const Text('Rename'),
              ),
              PopupMenuItem(
                value: 'save',
                enabled: fileReady,
                child: const Text('Save recording'),
              ),
              if (source.isNotEmpty)
                PopupMenuItem(
                  value: 'transcribe',
                  enabled:
                      canProcess &&
                      (c.speechProvider == SttProvider.apple ||
                          c.sttConfigured),
                  child: const Text('Transcribe again'),
                ),
              if (hasSpeakers)
                PopupMenuItem(
                  value: 'speakers',
                  enabled: fileReady && !recording.processing,
                  child: const Text('Speaker names'),
                ),
            ],
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.center,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    if (hasTranslation)
                      Expanded(
                        child: SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(value: false, label: Text('Original')),
                            ButtonSegment(value: true, label: Text('Translation')),
                          ],
                          selected: {_showTranslation},
                          showSelectedIcon: false,
                          onSelectionChanged: (value) =>
                              setState(() => _showTranslation = value.first),
                        ),
                      )
                    else
                      Expanded(
                        child: Text(
                          recording.paused
                              ? 'Paused'
                              : recording.live
                              ? (recording.provider == SttProvider.moss
                                    ? 'Recording'
                                    : 'Live transcription')
                              : 'Transcript',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                    if (recording.processing) ...[
                      const SizedBox(width: 8),
                      const Tooltip(
                        message: 'Processing',
                        child: SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ),
                    ],
                    if (canOfferTranslation) ...[
                      const SizedBox(width: 8),
                      if (hasTranslation)
                        IconButton(
                          tooltip: 'Translate into another language',
                          onPressed: canProcess
                              ? () => _translate(recording)
                              : null,
                          icon: const Icon(Icons.translate_rounded),
                        )
                      else
                        TextButton.icon(
                          onPressed: canProcess
                              ? () => _translate(recording)
                              : null,
                          icon: const Icon(Icons.translate_rounded),
                          label: const Text('Translate'),
                        ),
                    ],
                    IconButton(
                      tooltip: _showTranslation && hasTranslation
                          ? 'Copy translation'
                          : 'Copy original',
                      onPressed: text.isEmpty
                          ? null
                          : () async {
                              await Clipboard.setData(
                                ClipboardData(text: text),
                              );
                              _notice(
                                _showTranslation && hasTranslation
                                    ? 'Translation copied'
                                    : 'Original copied',
                              );
                            },
                      icon: const Icon(Icons.copy_outlined),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _showTranslation && hasTranslation ? 1 : 0,
              children: [
                for (final translation in [false, true])
                  RecordingTextReader(
                    key: ValueKey(
                      translation ? 'translation-reader' : 'source-reader',
                    ),
                    text: translation ? translated : source,
                    live: recording.live,
                    visible:
                        translation == (_showTranslation && hasTranslation),
                    header: !hasReaderHeader || (translation && !hasTranslation)
                        ? null
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (recording.processing)
                                _ProcessingStatus(progress: recording.progress),
                              if (recording.error != null)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 16),
                                  child: Text(
                                    recording.error!,
                                    style: const TextStyle(
                                      color: AppColors.coral,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              if (source.isEmpty && translated.isEmpty)
                                _EmptyRecording(
                                  key: const ValueKey('empty-recording'),
                                  recording: recording,
                                  canTranscribe:
                                      canProcess &&
                                      (c.speechProvider == SttProvider.apple ||
                                          c.sttConfigured),
                                  configured: c.sttConfigured,
                                  onTranscribe: () => _transcribe(recording),
                                  appleForm:
                                      c.speechProvider == SttProvider.apple
                                      ? _AppleTranscriptionForm(
                                          reference: widget.reference,
                                          initialLanguage:
                                              _selectedRecordingLanguage ??
                                              recording.sourceLanguage,
                                          enabled: canProcess,
                                          onLanguageChanged: (language) =>
                                              _selectedRecordingLanguage =
                                                  language,
                                          onSubmit: (language, prepare) =>
                                              _transcribe(
                                                recording,
                                                sourceLanguage: language,
                                                prepareLanguages: prepare,
                                              ),
                                        )
                                      : null,
                                ),
                              if (recording.path == null &&
                                  !recording.live &&
                                  !recording.audioLocked)
                                _DeviceDownload(recording: recording),
                            ],
                          ),
                  ),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: recording.live || recording.audioLocked
          ? _LiveControls(recording: recording)
          : fileReady
          ? Material(
              color: AppColors.bgCard,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: InlinePlayer(
                        path: recording.path!,
                        fileId: recording.reference.fileId,
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

/// Paragraphs are created lazily, with independent source/translation positions.
class RecordingTextReader extends StatefulWidget {
  const RecordingTextReader({
    super.key,
    required this.text,
    required this.live,
    this.visible = true,
    this.header,
  });
  final String text;
  final bool live;
  final bool visible;
  final Widget? header;

  @override
  State<RecordingTextReader> createState() => _RecordingTextReaderState();
}

class _RecordingTextReaderState extends State<RecordingTextReader> {
  final _scroll = ScrollController();
  bool _following = true;
  late List<String> _paragraphs;

  @override
  void initState() {
    super.initState();
    _paragraphs = _split(widget.text);
    _follow();
  }

  static List<String> _split(String text) {
    final paragraphs = <String>[];
    for (final line in text.split(RegExp(r'\n+'))) {
      if (line.trim().isEmpty) continue;
      // Some services emit an entire recording as one line. Bound paragraph
      // size too, so a long unpunctuated transcript still lays out lazily.
      var runes = line.runes.toList();
      while (runes.length > 1200) {
        var end = 1200;
        for (var index = 1199; index > 800; index--) {
          if (' 。！？.!?'.runes.contains(runes[index])) {
            end = index + 1;
            break;
          }
        }
        paragraphs.add(String.fromCharCodes(runes.take(end)));
        runes = runes.sublist(end);
      }
      if (runes.isNotEmpty) paragraphs.add(String.fromCharCodes(runes));
    }
    return paragraphs;
  }

  @override
  void didUpdateWidget(RecordingTextReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text) {
      _paragraphs = _split(widget.text);
      _follow();
    } else if (!oldWidget.visible && widget.visible) {
      _follow();
    }
  }

  void _follow([int remaining = 6]) {
    if (!widget.live || !widget.visible || !_following) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || !_following || !widget.visible) {
        return;
      }
      final target = _scroll.position.maxScrollExtent;
      if ((_scroll.offset - target).abs() < 1) return;
      _scroll.jumpTo(target);
      // Lazy variable-height paragraphs can refine their extent after a jump.
      if (remaining > 0) _follow(remaining - 1);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        NotificationListener<UserScrollNotification>(
          onNotification: (notification) {
            if (notification.depth == 0 && widget.live && _scroll.hasClients) {
              final following =
                  notification.direction == ScrollDirection.forward
                  ? false
                  : _scroll.position.extentAfter < 96;
              if (_following != following) {
                setState(() => _following = following);
              }
            }
            return false;
          },
          child: Scrollbar(
            controller: _scroll,
            child: SelectionArea(
              child: ListView.builder(
                key: ValueKey('recording-text-scroll-${widget.key}'),
                controller: _scroll,
                padding: EdgeInsets.fromLTRB(20, 12, 20, widget.live ? 80 : 20),
                itemCount: _paragraphs.length + (widget.header == null ? 0 : 1),
                itemBuilder: (context, index) => Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: SizedBox(
                      width: double.infinity,
                      child: Padding(
                        padding: EdgeInsets.only(
                          bottom:
                              (widget.header != null && index == 0) ||
                                  index ==
                                      _paragraphs.length +
                                          (widget.header == null ? 0 : 1) -
                                          1
                              ? 0
                              : 16,
                        ),
                        child: widget.header != null && index == 0
                            ? widget.header!
                            : Text(
                                _paragraphs[index -
                                    (widget.header == null ? 0 : 1)],
                                style: const TextStyle(
                                  fontSize: 18,
                                  height: 1.65,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (widget.live && !_following)
          Positioned(
            right: 20,
            bottom: 16,
            child: FilledButton.icon(
              key: const ValueKey('follow-latest'),
              onPressed: () {
                setState(() => _following = true);
                _follow();
              },
              icon: const Icon(Icons.arrow_downward_rounded),
              label: const Text('Latest'),
            ),
          ),
      ],
    );
  }
}

class _LiveControls extends StatelessWidget {
  const _LiveControls({required this.recording});
  final RecordingViewData recording;
  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();
    return Material(
      color: AppColors.bgCard,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  recording.live
                      ? (recording.paused ? 'Paused' : 'Recording')
                      : 'Saving recording',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
              if (recording.error != null)
                IconButton(
                  tooltip: 'View processing error',
                  color: AppColors.coral,
                  icon: const Icon(Icons.error_outline_rounded),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Processing incomplete'),
                      scrollable: true,
                      content: Text(recording.error!),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ),
                ),
              if (recording.live && c.recording)
                FilledButton.icon(
                  key: const ValueKey('pause-recording'),
                  onPressed: c.phase == AppPhase.busy ? null : c.pauseRecord,
                  icon: const Icon(Icons.pause_rounded),
                  label: const Text('Pause'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyRecording extends StatelessWidget {
  const _EmptyRecording({
    super.key,
    required this.recording,
    required this.canTranscribe,
    required this.configured,
    required this.onTranscribe,
    this.appleForm,
  });
  final RecordingViewData recording;
  final bool canTranscribe;
  final bool configured;
  final VoidCallback onTranscribe;
  final Widget? appleForm;
  @override
  Widget build(BuildContext context) {
    final local = recording.path != null;
    final message = recording.processing
        ? 'Generating transcript'
        : recording.live
        ? (!recording.transcriptionEnabled
              ? 'Auto-transcribe is off'
              : !recording.speechReady
              ? (recording.provider == SttProvider.apple
                    ? 'Download and prepare a speech language in Settings'
                    : 'Set up ${recording.provider.label} in Settings')
              : recording.provider == SttProvider.moss
              ? 'Transcribe after recording'
              : 'Start speaking to see the transcript here')
        : !local
        ? 'Download this recording to play or transcribe it'
        : !configured && appleForm == null
        ? 'Set up a speech provider in Settings to transcribe'
        : 'This recording has no transcript yet';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
          if (local && !recording.live && appleForm != null) ...[
            const SizedBox(height: 20),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: appleForm!,
            ),
          ] else if (local && !recording.live && !recording.processing) ...[
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: canTranscribe ? onTranscribe : null,
              icon: const Icon(Icons.subtitles_outlined),
              label: const Text('Transcribe recording'),
            ),
          ],
        ],
      ),
    );
  }
}

/// A manual recording choice is independent of the next-live-recording settings.
class _AppleTranscriptionForm extends StatefulWidget {
  const _AppleTranscriptionForm({
    required this.reference,
    required this.initialLanguage,
    required this.enabled,
    required this.onLanguageChanged,
    required this.onSubmit,
    this.retranscribing = false,
  });

  final RecordingReference reference;
  final String? initialLanguage;
  final bool enabled;
  final bool retranscribing;
  final ValueChanged<String> onLanguageChanged;
  final Future<void> Function(String language, bool prepareLanguages) onSubmit;

  @override
  State<_AppleTranscriptionForm> createState() =>
      _AppleTranscriptionFormState();
}

class _AppleTranscriptionFormState extends State<_AppleTranscriptionForm> {
  String? _language;
  SpeechResourceStatus? _status;
  bool _checking = false;
  bool _submitting = false;
  String? _error;
  int _requestRevision = 0;

  static String _normalized(String value) =>
      value.replaceAll('_', '-').toLowerCase();

  String? _supportedLanguage(String? code) {
    if (code == null) return null;
    final languages = context
        .read<RecorderController>()
        .appleCapabilities
        .speechLanguages;
    return languages
        .where((language) => _normalized(language.code) == _normalized(code))
        .firstOrNull
        ?.code;
  }

  @override
  void initState() {
    super.initState();
    _initializeLanguage();
  }

  @override
  void didUpdateWidget(_AppleTranscriptionForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_language == null) _initializeLanguage();
  }

  void _initializeLanguage() {
    final known = _supportedLanguage(widget.initialLanguage);
    if (known == null) return;
    _language = known;
    _checkLanguage();
  }

  Future<void> _checkLanguage() async {
    final language = _language;
    if (language == null) return;
    final revision = ++_requestRevision;
    setState(() {
      _checking = true;
      _status = null;
      _error = null;
    });
    try {
      final status = await context
          .read<RecorderController>()
          .recordingSpeechStatus(language);
      if (!mounted || revision != _requestRevision || language != _language) {
        return;
      }
      setState(() {
        _checking = false;
        _status = status;
      });
    } catch (_) {
      if (!mounted || revision != _requestRevision || language != _language) {
        return;
      }
      setState(() {
        _checking = false;
        _error = 'Could not check languages. Try again.';
      });
    }
  }

  void _selectLanguage(String language) {
    setState(() => _language = language);
    widget.onLanguageChanged(language);
    _checkLanguage();
  }

  Future<void> _submit() async {
    final language = _language;
    if (language == null ||
        _checking ||
        _submitting ||
        _status == null ||
        _status == SpeechResourceStatus.unsupported) {
      return;
    }
    final c = context.read<RecorderController>();
    if (!widget.enabled ||
        c.fileProcessingBusy ||
        c.recordingView(widget.reference).audioLocked ||
        c.speechProvider != SttProvider.apple) {
      return;
    }
    widget.onLanguageChanged(language);
    setState(() => _submitting = true);
    try {
      await widget.onSubmit(
        language,
        _status == SpeechResourceStatus.needsDownload,
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
        if (!widget.retranscribing) await _checkLanguage();
      }
    }
  }

  @override
  void dispose() {
    _requestRevision++;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();
    final languages = c.appleCapabilities.speechLanguages;
    final selected = _supportedLanguage(_language);
    final enabled =
        widget.enabled &&
        !c.fileProcessingBusy &&
        !c.recordingView(widget.reference).audioLocked &&
        c.speechProvider == SttProvider.apple;
    final canSubmit =
        enabled &&
        selected != null &&
        !_checking &&
        !_submitting &&
        (_status == SpeechResourceStatus.ready ||
            _status == SpeechResourceStatus.needsDownload);
    final submitIcon = Icon(
      _status == SpeechResourceStatus.needsDownload
          ? Icons.download_rounded
          : Icons.subtitles_outlined,
    );
    final submitLabel = Text(
      _submitting
          ? 'Processing…'
          : _status == SpeechResourceStatus.needsDownload
          ? 'Download language and transcribe'
          : widget.retranscribing
          ? 'Transcribe again'
          : 'Transcribe recording',
      textAlign: TextAlign.center,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        KeyedSubtree(
          key: ValueKey(
            'recording-language-${widget.retranscribing ? 'retranscribe' : 'transcribe'}',
          ),
          child: DropdownButtonFormField<String>(
            key: ValueKey(selected),
            initialValue: selected,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Recording language'),
            hint: const Text('Choose recording language'),
            items: [
              for (final language in languages)
                DropdownMenuItem(
                  value: language.code,
                  child: Text(language.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: enabled && !_submitting && languages.isNotEmpty
                ? (language) {
                    if (language != null) _selectLanguage(language);
                  }
                : null,
          ),
        ),
        if (_checking) ...[
          const SizedBox(height: 12),
          const Row(
            children: [
              SizedBox.square(
                dimension: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Checking languages…',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            ],
          ),
        ] else if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: AppColors.coral)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: enabled ? _checkLanguage : null,
              child: const Text('Retry'),
            ),
          ),
        ] else if (_status == SpeechResourceStatus.unsupported) ...[
          const SizedBox(height: 12),
          const Text(
            'This recording language is not supported. Choose another language.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
        ] else if (languages.isEmpty) ...[
          const SizedBox(height: 12),
          Text(
            c.appleCapabilitiesLoading
                ? 'Loading supported languages…'
                : c.appleSetupError ?? 'Apple on-device transcription is currently unavailable',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          if (!c.appleCapabilitiesLoading)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: enabled ? c.refreshAppleCapabilities : null,
                child: const Text('Check again'),
              ),
            ),
        ],
        const SizedBox(height: 20),
        if (widget.retranscribing)
          FilledButton(
            key: const ValueKey('apple-retranscribe'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              padding: const EdgeInsets.all(12),
            ),
            onPressed: canSubmit ? _submit : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [submitIcon, const SizedBox(height: 6), submitLabel],
            ),
          )
        else
          FilledButton.icon(
            key: const ValueKey('apple-transcribe'),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            onPressed: canSubmit ? _submit : null,
            icon: submitIcon,
            label: submitLabel,
          ),
      ],
    );
  }
}

class _DeviceDownload extends StatelessWidget {
  const _DeviceDownload({required this.recording});
  final RecordingViewData recording;
  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();
    final id = recording.reference.fileId;
    if (id == null) return const SizedBox.shrink();
    final file = c.files.where((file) => file.fileId == id).firstOrNull;
    final downloading = c.activeBleDownloadFileId == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        children: [
          FilledButton.icon(
            onPressed: c.connected
                ? (file != null && c.canDownloadOverBle && !downloading
                      ? () => c.downloadFileOverBle(file)
                      : null)
                : () => showScanDevicesSheet(context),
            icon: Icon(
              c.connected ? Icons.download_rounded : Icons.radar_rounded,
            ),
            label: Text(
              !c.connected
                  ? 'Connect recorder'
                  : downloading
                  ? 'Downloading…'
                  : 'Download recording',
            ),
          ),
          if (downloading) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(minHeight: 3),
          ],
        ],
      ),
    );
  }
}

class _ProcessingStatus extends StatelessWidget {
  const _ProcessingStatus({this.progress});
  final SttFileProgress? progress;
  @override
  Widget build(BuildContext context) {
    final stage = progress?.stage;
    final label = switch (stage) {
      SttFileStage.preparing => 'Preparing audio…',
      SttFileStage.uploading => 'Uploading…',
      SttFileStage.queued => 'Waiting to process…',
      SttFileStage.fetching => 'Fetching results…',
      _ => 'Processing…',
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: progress?.fraction, minHeight: 3),
        ],
      ),
    );
  }
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.label,
    required this.initialName,
    required this.maxLength,
    required this.validate,
    this.inputKey,
  });
  final String title;
  final String label;
  final String initialName;
  final int maxLength;
  final String Function(String) validate;
  final Key? inputKey;
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _input = TextEditingController(text: widget.initialName);
  String? _error;
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    try {
      Navigator.pop(context, widget.validate(_input.text));
    } on ArgumentError catch (error) {
      setState(() => _error = error.message?.toString());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: widget.inputKey,
      controller: _input,
      autofocus: true,
      maxLength: widget.maxLength,
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: _error,
        counterText: '',
      ),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Save')),
    ],
  );
}

class _TranslationDialog extends StatefulWidget {
  const _TranslationDialog({
    required this.languages,
    required this.source,
    required this.target,
    this.preparedSource,
    this.preparedTarget,
  });
  final List<SpeechLanguage> languages;
  final String source;
  final String target;
  final String? preparedSource;
  final String? preparedTarget;
  @override
  State<_TranslationDialog> createState() => _TranslationDialogState();
}

class _TranslationDialogState extends State<_TranslationDialog> {
  String? _source;
  String? _target;
  @override
  void initState() {
    super.initState();
    _source = _supported(widget.source);
    _target = _supported(widget.target);
  }

  String? _supported(String? code) {
    if (code == null) return null;
    final normalized = code.toLowerCase();
    final exact = widget.languages
        .where((language) => language.code.toLowerCase() == normalized)
        .firstOrNull;
    if (exact != null) return exact.code;
    // A bare language may suggest a region; explicit scripts/regions must not
    // silently switch to a different dialect or writing system.
    if (normalized.contains('-')) return null;
    final candidates = widget.languages
        .where(
          (language) =>
              language.code.toLowerCase().split('-').first == normalized,
        )
        .toList();
    return candidates.length == 1 ? candidates.single.code : null;
  }

  bool get _needsPreparation =>
      _source != _supported(widget.preparedSource) ||
      _target != _supported(widget.preparedTarget);
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Translate transcript'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<String>(
            initialValue: _source,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Source language'),
            items: [
              for (final language in widget.languages)
                DropdownMenuItem(
                  value: language.code,
                  child: Text(language.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => setState(() => _source = value),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _target,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Target language'),
            items: [
              for (final language in widget.languages)
                DropdownMenuItem(
                  value: language.code,
                  child: Text(language.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => setState(() => _target = value),
          ),
          const SizedBox(height: 12),
          Text(
            _needsPreparation ? 'Download the selected languages to translate on this device.' : 'Translate on this device using the downloaded languages.',
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _source != null && _target != null && _source != _target
            ? () => Navigator.pop(context, (
                _source!,
                _target!,
                _needsPreparation,
              ))
            : null,
        child: Text(_needsPreparation ? 'Download and translate' : 'Translate'),
      ),
    ],
  );
}
