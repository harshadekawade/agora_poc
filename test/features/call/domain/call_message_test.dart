import 'dart:convert';
import 'dart:typed_data';

import 'package:agora_poc/features/call/domain/call_message.dart';
import 'package:agora_poc/features/call/domain/call_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  CallMessage? roundTrip(CallMessage message) =>
      CallMessageCodec.decode(CallMessageCodec.encode(message));

  Uint8List raw(Object json) =>
      Uint8List.fromList(utf8.encode(jsonEncode(json)));

  test('a presence with a video uid that is not a number is dropped', () {
    expect(
      CallMessageCodec.decode(
        raw({'v': 1, 't': 'p', 'n': 'Dr', 'r': 'host', 'h': false, 'vs': 'x'}),
      ),
      isNull,
    );
  });

  test('a presence with a tracked uid that is not a number is dropped', () {
    expect(
      CallMessageCodec.decode(
        raw({'v': 1, 't': 'p', 'n': 'Dr', 'r': 'host', 'h': false, 'tk': 'x'}),
      ),
      isNull,
    );
  });

  test('every message type survives encode → decode', () {
    final presence = roundTrip(
      const PresenceMessage(
        name: 'Dr Rao',
        role: ParticipantRole.host,
        isHandRaised: true,
        screenShareUid: 42,
        videoShareUid: 43,
        trackedUid: 44,
      ),
    );
    expect(presence, isA<PresenceMessage>());
    presence as PresenceMessage;
    expect(presence.name, 'Dr Rao');
    expect(presence.role, ParticipantRole.host);
    expect(presence.isHandRaised, isTrue);
    expect(presence.screenShareUid, 42);
    expect(presence.videoShareUid, 43);
    expect(presence.trackedUid, 44);

    expect(
      (roundTrip(const ChatMessageSent('hi')) as ChatMessageSent).text,
      'hi',
    );
    expect(
      (roundTrip(const HandRaisedMessage(isRaised: true)) as HandRaisedMessage)
          .isRaised,
      isTrue,
    );
    expect(
      (roundTrip(const MuteRequestMessage(targetUid: 7)) as MuteRequestMessage)
          .targetUid,
      7,
    );
    expect(
      (roundTrip(const RemoveRequestMessage(targetUid: 8))
              as RemoveRequestMessage)
          .targetUid,
      8,
    );
  });

  test('the longest chat in 4-byte characters fits Agora\'s 1 KB limit', () {
    final emoji = '😀' * (CallMessageCodec.maxChatLength + 50);
    final bytes = CallMessageCodec.encode(ChatMessageSent(emoji));

    expect(bytes.length, lessThanOrEqualTo(CallMessageCodec.maxBytes));
    final decoded = CallMessageCodec.decode(bytes) as ChatMessageSent;
    expect(decoded.text.runes.length, CallMessageCodec.maxChatLength);
  });

  test('garbage, wrong versions and bad fields decode to null', () {
    expect(CallMessageCodec.decode(Uint8List.fromList([0xff, 0x00])), isNull);
    expect(CallMessageCodec.decode(raw({'v': 2, 't': 'c', 'x': 'hi'})), isNull);
    expect(CallMessageCodec.decode(raw({'v': 1, 't': 'zz'})), isNull);
    expect(CallMessageCodec.decode(raw({'v': 1, 't': 'm', 'u': 'x'})), isNull);
    expect(CallMessageCodec.decode(raw({'v': 1, 't': 'c', 'x': '  '})), isNull);
    expect(
      CallMessageCodec.decode(
        raw({'v': 1, 't': 'p', 'n': 'A', 'r': 'admin', 'h': false}),
      ),
      isNull,
    );
    expect(CallMessageCodec.decode(raw([1, 2, 3])), isNull);
  });

  group('pose message', () {
    const valueCount =
        PoseMessage.landmarkCount * PoseMessage.valuesPerLandmark;

    test('round-trips, and a cleared pose carries no values', () {
      final values = [for (var i = 0; i < valueCount; i++) i];
      final decoded =
          roundTrip(
                PoseMessage(imageWidth: 180, imageHeight: 320, values: values),
              )!
              as PoseMessage;
      expect(decoded.imageWidth, 180);
      expect(decoded.imageHeight, 320);
      expect(decoded.values, values);

      final cleared =
          roundTrip(
                const PoseMessage(imageWidth: 1, imageHeight: 1, values: null),
              )!
              as PoseMessage;
      expect(cleared.values, isNull);
    });

    test('carries how old the pose is, clamped; missing means fresh', () {
      final values = [for (var i = 0; i < valueCount; i++) i];
      PoseMessage withAge(int ageMs) =>
          roundTrip(
                PoseMessage(
                  imageWidth: 180,
                  imageHeight: 320,
                  values: values,
                  ageMs: ageMs,
                ),
              )!
              as PoseMessage;

      expect(withAge(85).ageMs, 85);
      expect(withAge(0).ageMs, 0);
      expect(withAge(999999).ageMs, PoseMessage.maxAgeMs);
    });

    test('worst case still fits one data-stream message', () {
      const widest = -PoseMessage.coordinateMargin;
      final bytes = CallMessageCodec.encode(
        PoseMessage(
          imageWidth: 99999,
          imageHeight: 99999,
          values: List.filled(valueCount, widest),
          ageMs: PoseMessage.maxAgeMs,
        ),
      );
      expect(bytes.length, lessThanOrEqualTo(CallMessageCodec.maxBytes));
    });

    test('wrong length, non-numbers or bad sizes decode to null', () {
      expect(
        CallMessageCodec.decode(
          raw({
            'v': 1,
            't': 'b',
            'w': 1,
            'g': 1,
            'b': [1, 2],
          }),
        ),
        isNull,
      );
      expect(
        CallMessageCodec.decode(
          raw({
            'v': 1,
            't': 'b',
            'w': 1,
            'g': 1,
            'b': List.filled(valueCount, 'x'),
          }),
        ),
        isNull,
      );
      expect(
        CallMessageCodec.decode(raw({'v': 1, 't': 'b', 'w': 0, 'g': 1})),
        isNull,
      );
    });
  });
}
