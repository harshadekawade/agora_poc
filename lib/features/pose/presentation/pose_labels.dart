import '../../../core/strings/poc_strings.dart';
import '../domain/pose_detector.dart';
import 'controllers/pose_tracking_state.dart';

extension PoseModelLabel on PoseModel {
  String get label => switch (this) {
    PoseModel.lite => PocStrings.poseModelLite,
    PoseModel.full => PocStrings.poseModelFull,
    PoseModel.heavy => PocStrings.poseModelHeavy,
  };
}

/// "GPU · Lite": where the model runs and which one, for the stats lines.
String poseEngineLabel(PoseProcessor? processor, PoseModel? model) =>
    PocStrings.poseEngine(
      processor: processor?.name.toUpperCase() ?? '',
      model: model?.label ?? '',
    );

extension PoseTrackingEngineLabel on PoseTrackingState {
  String get engineLabel => poseEngineLabel(processor, model);
}
