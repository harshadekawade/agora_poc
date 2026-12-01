import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/strings/poc_strings.dart';
import '../../domain/exercise_video.dart';
import '../controllers/exercise_library_controller.dart';
import '../providers/video_share_providers.dart';

/// The doctor's exercise video library: search, scroll (more load on the
/// way down), tap to share. Switching videos while one is shared is allowed.
class ExerciseLibrarySheet extends ConsumerStatefulWidget {
  const ExerciseLibrarySheet({super.key});

  @override
  ConsumerState<ExerciseLibrarySheet> createState() =>
      _ExerciseLibrarySheetState();
}

class _ExerciseLibrarySheetState extends ConsumerState<ExerciseLibrarySheet> {
  /// Start loading the next page this far before the end of the list.
  static const _loadMoreExtent = 400.0;

  final _search = TextEditingController();
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _search.text = ref.read(exerciseLibraryControllerProvider).query;
    _scroll.addListener(_onScroll);
    // After the first frame: providers must not change during build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(exerciseLibraryControllerProvider.notifier).open();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    final position = _scroll.position;
    if (position.extentAfter < _loadMoreExtent) {
      ref.read(exerciseLibraryControllerProvider.notifier).loadMore();
    }
  }

  void _share(ExerciseVideo video) {
    Navigator.of(context).pop();
    ref.read(videoShareControllerProvider.notifier).share(video);
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(exerciseLibraryControllerProvider);
    final sharedId = ref.watch(
      videoShareControllerProvider.select(
        (s) => s.isSharing ? s.video?.id : null,
      ),
    );
    final controller = ref.read(exerciseLibraryControllerProvider.notifier);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    PocStrings.exerciseLibrary,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _search,
                    onChanged: controller.search,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: PocStrings.searchExercises,
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  if (library.total > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      PocStrings.exerciseCount(library.total),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: _LibraryBody(
                library: library,
                sharedId: sharedId,
                scroll: _scroll,
                onTap: _share,
                onRetry: controller.retry,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryBody extends StatelessWidget {
  const _LibraryBody({
    required this.library,
    required this.sharedId,
    required this.scroll,
    required this.onTap,
    required this.onRetry,
  });

  final ExerciseLibraryState library;
  final String? sharedId;
  final ScrollController scroll;
  final ValueChanged<ExerciseVideo> onTap;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (library.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (library.hasError && library.videos.isEmpty) {
      return _Message(text: PocStrings.libraryFailed, onRetry: onRetry);
    }
    if (library.isEmpty) {
      return const _Message(text: PocStrings.libraryEmpty);
    }
    final footer = library.isLoadingMore || library.hasError;
    return ListView.builder(
      controller: scroll,
      itemCount: library.videos.length + (footer ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == library.videos.length) {
          return library.hasError
              ? _Message(text: PocStrings.libraryFailed, onRetry: onRetry)
              : const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
        }
        final video = library.videos[index];
        return _VideoRow(
          video: video,
          isShared: video.id == sharedId,
          onTap: () => onTap(video),
        );
      },
    );
  }
}

class _VideoRow extends StatelessWidget {
  const _VideoRow({
    required this.video,
    required this.isShared,
    required this.onTap,
  });

  static const _thumbnailWidth = 96.0;
  static const _thumbnailAspectRatio = 16 / 9;

  final ExerciseVideo video;
  final bool isShared;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      onTap: onTap,
      selected: isShared,
      leading: SizedBox(
        width: _thumbnailWidth,
        child: AspectRatio(
          aspectRatio: _thumbnailAspectRatio,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: _Thumbnail(url: video.thumbnailUrl),
          ),
        ),
      ),
      title: Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: isShared ? const Text(PocStrings.nowSharing) : null,
      trailing: Icon(
        isShared ? Icons.cast_connected : Icons.play_circle_outline,
        color: scheme.primary,
      ),
    );
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.url});

  final Uri? url;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.surfaceContainerHighest,
      child: Icon(Icons.fitness_center, color: scheme.onSurfaceVariant),
    );
    final source = url;
    if (source == null) return placeholder;
    return Image.network(
      source.toString(),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => placeholder,
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : placeholder,
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final retry = onRetry;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (retry != null) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: retry,
              child: const Text(PocStrings.retry),
            ),
          ],
        ],
      ),
    );
  }
}
