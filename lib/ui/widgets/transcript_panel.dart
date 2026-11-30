import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../state/recorder_controller.dart';
import '../../theme/app_theme.dart';
import 'widgets.dart';

/// Live / final transcript card.
///
/// Use [compact] on the live home view to avoid duplicating large chrome.
class TranscriptPanel extends StatelessWidget {
  const TranscriptPanel({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.watch<RecorderController>();
    final hasText =
        c.transcript.isNotEmpty || (c.transcriptPartial?.isNotEmpty ?? false);
    final show =
        c.autoTranscribe ||
        c.transcribing ||
        hasText ||
        c.transcriptError != null ||
        !c.sttConfigured;

    if (!show) return const SizedBox.shrink();

    final draft = c.transcript.isNotEmpty
        ? c.transcript
        : (c.transcriptPartial ?? '');

    if (compact) {
      if (!hasText && c.sttConfigured) return const SizedBox.shrink();
      return SurfaceCard(
        borderColor: AppColors.violet.withValues(alpha: 0.25),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!c.sttConfigured)
              Text(
                'Set up a speech provider in Settings',
                style: const TextStyle(color: AppColors.amber, fontSize: 12),
              )
            else if (hasText)
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Transcription',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: draft));
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(const SnackBar(content: Text('Transcript copied')));
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy'),
                  ),
                ],
              ),
          ],
        ),
      );
    }

    return SurfaceCard(
      borderColor: AppColors.violet.withValues(alpha: 0.35),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.subtitles_outlined,
                color: AppColors.violet,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  c.streamingSttActive
                      ? 'Live transcription'
                      : c.transcribing
                      ? 'Transcribing…'
                      : 'Transcription',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              if (c.streamingSttActive || c.transcribing)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.violet,
                  ),
                ),
              const SizedBox(width: 6),
              Switch.adaptive(
                value: c.autoTranscribe,
                activeTrackColor: AppColors.violet.withValues(alpha: 0.45),
                activeThumbColor: AppColors.violet,
                onChanged: c.setAutoTranscribe,
              ),
            ],
          ),
          if (!c.sttConfigured) ...[
            const SizedBox(height: 8),
            Text(
              'Set up a speech provider in Settings',
              style: const TextStyle(
                color: AppColors.amber,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
          if (c.transcriptError != null) ...[
            const SizedBox(height: 8),
            Text(
              c.transcriptError!,
              style: const TextStyle(
                color: AppColors.coral,
                fontSize: 11,
                height: 1.35,
              ),
            ),
          ],
          if (draft.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              constraints: const BoxConstraints(maxHeight: 160),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.bgElevated,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: SingleChildScrollView(
                child: Text(
                  draft,
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: draft));
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('Transcript copied')));
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: const Text('Copy'),
                ),
                TextButton(
                  onPressed: c.clearTranscript,
                  child: const Text('Clear'),
                ),
              ],
            ),
          ] else if (c.sttConfigured && c.autoTranscribe) ...[
            const SizedBox(height: 8),
            Text(
              c.streamingSttActive
                  ? 'Transcribing…'
                  : c.speechProvider == SttProvider.moss
                  ? 'Transcribe after recording'
                  : 'Waiting for speech',
              style: const TextStyle(
                color: AppColors.textMuted,
                fontSize: 12,
                height: 1.35,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
