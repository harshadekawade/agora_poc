import 'package:flutter/material.dart';

import '../../../../core/strings/poc_strings.dart';
import '../../../pose/presentation/pose_labels.dart';
import '../controllers/pose_lab_state.dart';

/// One test's scores: every drawing setting of the same run, side by side.
class PoseLabResultCard extends StatelessWidget {
  const PoseLabResultCard({super.key, required this.result});

  final PoseLabResult result;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${PocStrings.poseLabResult}: ${result.clip.title}',
              style: textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            _ScoreTable(drawings: result.drawings),
            const SizedBox(height: 8),
            Text(PocStrings.poseLabScoreHint, style: textTheme.bodySmall),
            const SizedBox(height: 4),
            Text(
              PocStrings.poseLabSummary(
                processor: poseEngineLabel(result.processor, result.model),
                perSecond: result.detectionsPerSecond,
                latencyMs: result.detections.averageLatencyMs.round(),
                handsLost: result.detections.handsMissingShare,
                referenceBody: result.referenceBodyShare,
              ),
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(PocStrings.poseLabNote, style: textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _ScoreTable extends StatelessWidget {
  const _ScoreTable({required this.drawings});

  final List<PoseLabDrawingScore> drawings;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final header = textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600);
    final cell = textTheme.bodySmall;

    Widget text(String value, {TextStyle? style, bool isEnd = true}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        value,
        style: style ?? cell,
        textAlign: isEnd ? TextAlign.end : TextAlign.start,
      ),
    );

    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2.4),
        1: FlexColumnWidth(1.2),
        2: FlexColumnWidth(1.2),
        3: FlexColumnWidth(1.2),
        4: FlexColumnWidth(1.1),
        5: FlexColumnWidth(1.1),
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          children: [
            text(PocStrings.poseLabDrawing, style: header, isEnd: false),
            text(PocStrings.poseLabHands, style: header),
            text(PocStrings.poseLabHandsWorst, style: header),
            text(PocStrings.poseLabOnTarget, style: header),
            text(PocStrings.poseLabAngles, style: header),
            text(PocStrings.poseLabLag, style: header),
          ],
        ),
        for (final drawing in drawings)
          if (drawing.score case final score?)
            TableRow(
              children: [
                text(drawing.label, isEnd: false),
                text(PocStrings.poseLabPx(score.handErrorPx)),
                text(PocStrings.poseLabPx(score.handErrorP95Px)),
                text(PocStrings.poseLabPercent(score.handsWithinTolerance)),
                text(PocStrings.poseLabDegrees(score.angleErrorDeg)),
                text(PocStrings.poseLabMs(score.lagMs)),
              ],
            )
          else
            TableRow(
              children: [
                text(drawing.label, isEnd: false),
                text(PocStrings.poseLabNothing),
                const SizedBox.shrink(),
                const SizedBox.shrink(),
                const SizedBox.shrink(),
                const SizedBox.shrink(),
              ],
            ),
      ],
    );
  }
}
