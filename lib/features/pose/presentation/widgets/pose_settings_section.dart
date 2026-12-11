import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/strings/poc_strings.dart';
import '../../domain/pose_detector.dart';
import '../controllers/pose_settings_controller.dart';
import '../pose_labels.dart';
import '../providers/pose_providers.dart';

/// GPU/CPU, model, rate and smoothing knobs for testing pose tracking on
/// different phones.
/// Hidden where pose tracking is not supported.
class PoseSettingsSection extends ConsumerWidget {
  const PoseSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(isPoseSupportedProvider)) return const SizedBox.shrink();
    final settings = ref.watch(poseSettingsProvider);
    final controller = ref.read(poseSettingsProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            PocStrings.poseSettings,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              SegmentedButton<PoseProcessor>(
                segments: const [
                  ButtonSegment(
                    value: PoseProcessor.gpu,
                    label: Text(PocStrings.poseOnGpu),
                  ),
                  ButtonSegment(
                    value: PoseProcessor.cpu,
                    label: Text(PocStrings.poseOnCpu),
                  ),
                ],
                selected: {settings.processor},
                onSelectionChanged: (selection) =>
                    controller.setProcessor(selection.single),
              ),
              SegmentedButton<PoseModel>(
                segments: [
                  for (final model in PoseModel.values)
                    ButtonSegment(value: model, label: Text(model.label)),
                ],
                selected: {settings.model},
                onSelectionChanged: (selection) =>
                    controller.setModel(selection.single),
              ),
              SegmentedButton<int>(
                segments: [
                  for (final rate in PoseSettings.rates)
                    ButtonSegment(
                      value: rate,
                      label: Text(PocStrings.posePerSecond(rate)),
                    ),
                ],
                selected: {settings.maxDetectionsPerSecond},
                onSelectionChanged: (selection) =>
                    controller.setMaxDetectionsPerSecond(selection.single),
              ),
              FilterChip(
                label: const Text(PocStrings.poseSmoothed),
                selected: settings.isSmoothed,
                onSelected: controller.setSmoothed,
              ),
              FilterChip(
                label: const Text(PocStrings.poseAnglesShown),
                selected: settings.areAnglesShown,
                onSelected: controller.setAnglesShown,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
