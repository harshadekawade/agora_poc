import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/strings/poc_strings.dart';
import '../../providers/call_providers.dart';
import '../../state/participant_names.dart';
import '../participant_avatar.dart';

/// Doctor picks whose movement to track (one person at a time), or stops.
class TrackMovementSheet extends ConsumerWidget {
  const TrackMovementSheet({super.key});

  static const _avatarRadius = 18.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(callControllerProvider);
    final call = ref.read(callControllerProvider.notifier);
    final people = state.people.toList();
    final sharedVideos = state.remoteVideoShareUids.toList();
    final theme = Theme.of(context);

    void choose(int? uid) {
      Navigator.of(context).pop();
      call.trackMovement(uid);
    }

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                PocStrings.trackMovement,
                style: theme.textTheme.titleMedium,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                PocStrings.trackMovementHint,
                style: theme.textTheme.bodySmall,
              ),
            ),
            const SizedBox(height: 8),
            if (people.isEmpty && sharedVideos.isEmpty)
              const ListTile(title: Text(PocStrings.nobodyToTrack)),
            for (final person in people)
              ListTile(
                leading: ParticipantAvatar(
                  name: state.nameOfUid(person.uid),
                  seed: person.uid,
                  radius: _avatarRadius,
                ),
                title: Text(state.nameOfUid(person.uid)),
                trailing: state.trackedUid == person.uid
                    ? const Chip(label: Text(PocStrings.trackingNow))
                    : null,
                selected: state.trackedUid == person.uid,
                onTap: () => choose(person.uid),
              ),
            // For testing on a clip instead of a person.
            for (final uid in sharedVideos)
              ListTile(
                leading: const Icon(Icons.ondemand_video),
                title: Text(state.nameOfUid(uid)),
                trailing: state.trackedUid == uid
                    ? const Chip(label: Text(PocStrings.trackingNow))
                    : null,
                selected: state.trackedUid == uid,
                onTap: () => choose(uid),
              ),
            if (state.trackedUid != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: OutlinedButton.icon(
                  onPressed: () => choose(null),
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: const Text(PocStrings.stopTracking),
                ),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
