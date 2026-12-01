import '../domain/pose_test_clip.dart';

/// Stock clips from Pexels (free to use under the Pexels licence, no
/// attribution required; checked 2026-11-30). 720p versions: enough for the
/// model, which sees about 256 px, and light enough for low-cost phones.
/// Each was checked to show one person, whole body unless noted.
class PexelsTestClips implements PoseTestClipCatalog {
  const PexelsTestClips();

  static PoseTestClip _clip(
    String id,
    String file,
    String title,
    String tests,
    String slug,
  ) => PoseTestClip(
    id: 'pexels-$id',
    title: title,
    tests: tests,
    videoUrl: Uri.parse('https://videos.pexels.com/video-files/$id/$file'),
    sourcePage: Uri.parse('https://www.pexels.com/video/$slug-$id/'),
  );

  static final _clips = [
    _clip(
      '7746545',
      '7746545-hd_720_1280_30fps.mp4',
      'Jumping jacks (portrait)',
      'Fast arms and legs, filmed like a phone',
      'a-woman-doing-jumping-jacks',
    ),
    _clip(
      '4764177',
      '4764177-hd_1280_720_30fps.mp4',
      'Jumping jacks (landscape)',
      'Fast arms and legs, wide view',
      'video-of-woman-doing-jumping-jacks',
    ),
    _clip(
      '6296168',
      '6296168-hd_720_1280_25fps.mp4',
      'Shadow boxing',
      'Very fast hands, dim light',
      'a-man-doing-shadow-boxing',
    ),
    _clip(
      '6326808',
      '6326808-hd_720_1280_25fps.mp4',
      'High knees',
      'Fast legs',
      'man-exercising-high-knees',
    ),
    _clip(
      '8837221',
      '8837221-hd_720_1366_25fps.mp4',
      'Squats at home',
      'Moderate pace, home setting',
      'a-woman-in-activewear-doing-squats-at-home',
    ),
    _clip(
      '5510124',
      '5510124-hd_1080_1920_25fps.mp4',
      'Lunges',
      'Moderate pace, one leg forward',
      'a-woman-doing-lunges',
    ),
    _clip(
      '6767732',
      '6767732-hd_1280_720_25fps.mp4',
      'Glute bridge (floor)',
      'Lying on the floor, side view',
      'a-female-exercising-on-the-floor',
    ),
    _clip(
      '8480544',
      '8480544-hd_720_1280_25fps.mp4',
      'Arm raise (upper body)',
      'Slow arms; legs out of frame',
      'a-man-raising-his-arms-and-putting-his-hands-together',
    ),
    _clip(
      '6980132',
      '6980132-hd_720_1366_30fps.mp4',
      'Squats, far away',
      'Small person in the picture',
      'a-man-doing-doing-squats-in-the-gym',
    ),
  ];

  @override
  List<PoseTestClip> get clips => _clips;
}
