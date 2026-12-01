import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/strings/poc_strings.dart';
import '../../../pose/presentation/providers/pose_providers.dart';
import '../../../pose/presentation/widgets/pose_settings_section.dart';
import '../../../pose/presentation/widgets/skeleton_view.dart';
import '../controllers/pose_lab_state.dart';
import '../providers/pose_lab_providers.dart';
import '../video/agora_test_clip_view.dart';
import '../widgets/pose_lab_result_card.dart';

/// Tests movement tracking on stock exercise clips: no person in front of
/// the camera and no call needed. See PoseLabController.
class PoseLabScreen extends ConsumerWidget {
  const PoseLabScreen({super.key});

  static Route<void> route() =>
      MaterialPageRoute<void>(builder: (_) => const PoseLabScreen());

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(poseLabControllerProvider.select((s) => s.result));
    return Scaffold(
      appBar: AppBar(title: const Text(PocStrings.poseLab)),
      body: SafeArea(
        child: Column(
          children: [
            const Expanded(flex: 5, child: _ClipStage()),
            const _StatusBar(),
            Expanded(
              flex: 4,
              child: ListView(
                children: [
                  const PoseSettingsSection(),
                  if (result != null) PoseLabResultCard(result: result),
                  const _ClipList(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The playing clip with the tracked skeleton over it.
class _ClipStage extends ConsumerWidget {
  const _ClipStage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phase = ref.watch(poseLabControllerProvider.select((s) => s.phase));
    final sample = ref.watch(poseLabControllerProvider.select((s) => s.sample));
    final isSmoothed = ref.watch(
      poseSettingsProvider.select((s) => s.isSmoothed),
    );
    final isShowingClip =
        phase == PoseLabPhase.playing || phase == PoseLabPhase.done;
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (isShowingClip) const AgoraTestClipView(),
          if (phase == PoseLabPhase.playing)
            SkeletonView(
              sample: sample,
              clock: ref.watch(poseClockProvider),
              isMirrored: false,
              isSmoothed: isSmoothed,
              areAnglesShown: ref.watch(
                poseSettingsProvider.select((s) => s.areAnglesShown),
              ),
              fit: BoxFit.contain,
            ),
          if (!isShowingClip)
            const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  PocStrings.poseLabIdle,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// What the lab is doing now, with a stop button while busy.
class _StatusBar extends ConsumerWidget {
  const _StatusBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lab = ref.watch(poseLabControllerProvider);
    final text = switch (lab.phase) {
      PoseLabPhase.idle => PocStrings.poseLabPickClip,
      PoseLabPhase.downloading => PocStrings.poseLabDownloading,
      PoseLabPhase.analysing => PocStrings.poseLabAnalysing(lab.progress),
      PoseLabPhase.playing => PocStrings.poseLabPlaying(
        lab.detectionsPerSecond,
        lab.averageLatencyMs.round(),
      ),
      PoseLabPhase.done => lab.clip?.title ?? '',
      PoseLabPhase.failed => '${PocStrings.poseLabFailed}: ${lab.failure}',
    };
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(text)),
                if (lab.isBusy)
                  TextButton(
                    onPressed: () =>
                        ref.read(poseLabControllerProvider.notifier).cancel(),
                    child: const Text(PocStrings.poseLabStop),
                  ),
              ],
            ),
            if (lab.phase == PoseLabPhase.analysing)
              LinearProgressIndicator(value: lab.progress.clamp(0.0, 1.0)),
          ],
        ),
      ),
    );
  }
}

/// The stock clips; tapping one runs the test on it.
class _ClipList extends ConsumerWidget {
  const _ClipList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clips = ref.watch(poseTestClipCatalogProvider).clips;
    final current = ref.watch(poseLabControllerProvider.select((s) => s.clip));
    final isBusy = ref.watch(poseLabControllerProvider.select((s) => s.isBusy));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final clip in clips)
          ListTile(
            title: Text(clip.title),
            subtitle: Text(clip.tests),
            selected: clip.id == current?.id,
            trailing: const Icon(Icons.play_circle_outline),
            onTap: isBusy && clip.id == current?.id
                ? null
                : () => ref.read(poseLabControllerProvider.notifier).run(clip),
          ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            PocStrings.poseLabCredit,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}
