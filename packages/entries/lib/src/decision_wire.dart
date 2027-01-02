/// A decision as the logbook entry the docking station sends, and back: the
/// JSON its class docs give, read strictly, since it is our own wire.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem, SourceMessageId;
import 'package:is_logbook_vocabulary/is_logbook_vocabulary.dart'
    show Kind, SenderWritableKind;
import 'package:is_refusal_vocabulary/is_refusal_vocabulary.dart' show Refusal;
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show DecidedBy, MissionId, TrajectoryId;

import 'decision.dart';

import 'package:is_content_id/is_content_id.dart' show ObjectId;

import 'event_entry.dart';
import 'decision_format.dart';
import 'operator_name.dart';
import 'refusal.dart';

/// [decision] as the entry the docking station sends: its kind, and its body.
(SenderWritableKind, Uint8List) encodeDecision(AdmissionDecision decision) {
  final json = <String, Object?>{
    decisionFormatField: decisionFormatWritten,
    if (decision case DecidedAtEvent(:final event)) eventField: event.hex,
    'by': decision.by.name,
  };
  switch (decision) {
    case EventAdmittedToMission():
      json['translatedEvent'] = encodeTranslatedEvent(decision.translatedEvent);
      switch (decision) {
        case SaidOnTrajectory(:final trajectory, :final startsTurn):
          json
            ..['trajectory'] = trajectory.hex
            ..['startsTurn'] = startsTurn;
        case SaidStartsTrajectory(:final mission, :final trajectoryMakeup):
          json['startsTrajectory'] = true;
          _mission(json, mission);
          json
            ..['trajectoryMakeup'] = trajectoryMakeup
            ..['startsTurn'] = true;
        case EventAboutEarlierMessageOnTrajectory(:final trajectory) ||
            ShownMessageJudgedOnTrajectory(:final trajectory):
          json['trajectory'] = trajectory.hex;
        case JoinIntoMission(:final mission):
          json['mission'] = mission.hex;
        case JoinStartsMission(:final trajectoryMakeup):
          json
            ..['startsMission'] = true
            ..['trajectoryMakeup'] = trajectoryMakeup;
      }
    case MissionEnded(:final mission):
      json['mission'] = mission.hex;
    case TrajectoryClosedBecausePersonAsked(
      :final translatedEvent,
      :final trajectory,
      :final mission,
    ):
      json
        ..['translatedEvent'] = encodeTranslatedEvent(translatedEvent)
        ..['trajectory'] = trajectory.hex
        ..['mission'] = mission.hex;
    case TrajectoryClosedByOperator(
      :final trajectory,
      :final mission,
      :final operator,
      :final reason,
    ):
      json
        ..['trajectory'] = trajectory.hex
        ..['mission'] = mission.hex
        ..['operator'] = operator.value
        ..['reason'] = reason;
    case TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt(
      :final trajectory,
      :final mission,
      :final deckChiefEntry,
    ):
      json
        ..['trajectory'] = trajectory.hex
        ..['mission'] = mission.hex
        ..[deckChiefEntryField] = deckChiefEntry.hex;
    case EventNotAdmittedToMission():
      json['why'] = _why(decision);
      if (decision case NotAdmittedKeyedEvent(
        :final addressInExternalSystem,
        :final key,
      )) {
        json
          ..['addressInExternalSystem'] = addressInExternalSystem.value
          ..['key'] = key.value;
      }
      switch (decision) {
        case DuplicateEvent(:final of):
          json['of'] = of.hex;
        case ChangeToUnadmittedMessage(:final message):
          json['message'] = message.value;
        case RelayedEventUnreadable() ||
            AddressNotAdmittedToMission() ||
            SaidStartsNoTurn() ||
            JudgedMessageHasNoTrajectory() ||
            SettingsChoiceHasNoTrajectory() ||
            CloseAskedForTrajectoryNotOpenAtAddress():
          break;
      }
  }
  final kind = switch (decision) {
    EventAdmittedToMission() => DockingStationEntryKind.eventAdmittedToMission,
    EventNotAdmittedToMission() =>
      DockingStationEntryKind.eventNotAdmittedToMission,
    MissionEnded() => DockingStationEntryKind.missionEnded,
    TrajectoryClosed() => DockingStationEntryKind.trajectoryClosed,
  };
  return (kind, Uint8List.fromList(utf8.encode(jsonEncode(json))));
}

void _mission(Map<String, Object?> json, MissionPlacement mission) {
  switch (mission) {
    case InMission(:final mission):
      json['mission'] = mission.hex;
    case StartsMission():
      json['startsMission'] = true;
  }
}

String _why(EventNotAdmittedToMission declined) =>
    _NotAdmittedWhy.of(declined).wire;

/// Why an event was not admitted, as the `why` field writes it.
enum _NotAdmittedWhy {
  relayedEventUnreadable('relayed-event-unreadable'),
  duplicateEvent('duplicate-event'),
  addressNotAdmittedToMission('address-not-admitted-to-mission'),
  saidStartsNoTurn('said-starts-no-turn'),
  judgedMessageHasNoTrajectory('judged-message-has-no-trajectory'),
  settingsChoiceHasNoTrajectory('settings-choice-has-no-trajectory'),
  closeAskedForTrajectoryNotOpenAtAddress(
    'close-asked-for-trajectory-not-open-at-address',
  ),
  changeToUnadmittedMessage('change-to-unadmitted-message');

  const _NotAdmittedWhy(this.wire);

  final String wire;

  static final _byWire = {for (final why in values) why.wire: why};

  /// The reason [wire] names; null for any other string.
  static _NotAdmittedWhy? parse(String wire) => _byWire[wire];

  static _NotAdmittedWhy of(EventNotAdmittedToMission declined) =>
      switch (declined) {
        RelayedEventUnreadable() => relayedEventUnreadable,
        DuplicateEvent() => duplicateEvent,
        AddressNotAdmittedToMission() => addressNotAdmittedToMission,
        SaidStartsNoTurn() => saidStartsNoTurn,
        JudgedMessageHasNoTrajectory() => judgedMessageHasNoTrajectory,
        SettingsChoiceHasNoTrajectory() => settingsChoiceHasNoTrajectory,
        CloseAskedForTrajectoryNotOpenAtAddress() =>
          closeAskedForTrajectoryNotOpenAtAddress,
        ChangeToUnadmittedMessage() => changeToUnadmittedMessage,
      };
}

/// The entry of [kind] with [body], read back as the decision it holds.
/// Null for anything [encodeDecision] doesn't write, an extra field
/// included: it is our own wire, read strictly.
AdmissionDecision? decodeDecision(Kind kind, Uint8List body) {
  final JsonObject? json;
  try {
    json = withoutKnownDecisionFormat(JsonObject.decode(utf8.decode(body)));
  } on FormatException {
    return null;
  }
  if (json == null) return null;
  final by = _read(json.raw('by'), _decidedBy);
  if (by == null) return null;
  // A close at no event is an operator's, or answers the deck chief's entry.
  if (kind == DockingStationEntryKind.trajectoryClosed && !json.has('event')) {
    return json.has(deckChiefEntryField)
        ? _closedBecauseDeckChiefStoppedOrRefusedIt(by, json)
        : _closedByOperator(by, json);
  }
  final event = eventEntryIn(json);
  if (event == null) return null;
  if (kind == DockingStationEntryKind.eventAdmittedToMission) {
    return _admitted(event, by, json);
  }
  if (kind == DockingStationEntryKind.eventNotAdmittedToMission) {
    return _notAdmitted(event, by, json);
  }
  if (kind == DockingStationEntryKind.missionEnded) {
    final mission = _read(json.raw('mission'), MissionId.parse);
    if (mission == null || json.keys.length != 3) return null;
    return MissionEnded(event, by: by, mission: mission);
  }
  if (kind == DockingStationEntryKind.trajectoryClosed) {
    return _closed(event, by, json);
  }
  return null;
}

TrajectoryClosedBecausePersonAsked? _closed(
  ObjectId event,
  DecidedBy by,
  JsonObject json,
) {
  final translatedEvent = _translatedEvent(json);
  final trajectory = _read(json.raw('trajectory'), TrajectoryId.parse);
  final mission = _read(json.raw('mission'), MissionId.parse);
  if (translatedEvent is! PersonAskedToCloseTrajectory ||
      trajectory == null ||
      mission == null ||
      json.keys.length != 5) {
    return null;
  }
  return TrajectoryClosedBecausePersonAsked(
    event,
    by: by,
    translatedEvent: translatedEvent,
    trajectory: trajectory,
    mission: mission,
  );
}

TrajectoryClosedByOperator? _closedByOperator(DecidedBy by, JsonObject json) {
  final trajectory = _read(json.raw('trajectory'), TrajectoryId.parse);
  final mission = _read(json.raw('mission'), MissionId.parse);
  final operator = _read(json.raw('operator'), OperatorName.parse);
  final reason = json.raw('reason');
  if (by != DecidedBy.person ||
      trajectory == null ||
      mission == null ||
      operator == null ||
      reason is! String ||
      reason.trim().isEmpty ||
      json.keys.length != 5) {
    return null;
  }
  return TrajectoryClosedByOperator(
    trajectory: trajectory,
    mission: mission,
    operator: operator,
    reason: reason,
  );
}

TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt?
_closedBecauseDeckChiefStoppedOrRefusedIt(DecidedBy by, JsonObject json) {
  final trajectory = _read(json.raw('trajectory'), TrajectoryId.parse);
  final mission = _read(json.raw('mission'), MissionId.parse);
  final deckChiefEntry = deckChiefEntryIn(json);
  if (by != DecidedBy.rules ||
      trajectory == null ||
      mission == null ||
      deckChiefEntry == null ||
      json.keys.length != 4) {
    return null;
  }
  return TrajectoryClosedBecauseDeckChiefStoppedOrRefusedIt(
    trajectory: trajectory,
    mission: mission,
    deckChiefEntry: deckChiefEntry,
  );
}

/// The `translatedEvent` field read back; null when it isn't one
/// [encodeTranslatedEvent] writes.
AddressedEvent? _translatedEvent(JsonObject json) {
  try {
    return decodeTranslatedEvent(
      JsonObject.parse(json.raw('translatedEvent')) ??
          (throw Refusal.of(DockingStationPart.translatedEvent)),
    );
  } on FormatException {
    return null;
  }
}

/// The [DecidedBy] named [name]; null for any other name.
DecidedBy? _decidedBy(String name) => DecidedBy.values.asNameMap()[name];

/// The admission [json] writes: each case's fields, and only those, for the
/// one kind of event that case holds. Any other combination is null.
EventAdmittedToMission? _admitted(
  ObjectId event,
  DecidedBy by,
  JsonObject json,
) {
  // The case's own fields are these, beside `event`, `by` and
  // `translatedEvent`.
  bool exactly(Set<String> fields) =>
      json.keys.length == 3 + fields.length && fields.every(json.has);
  final trajectory = _read(json.raw('trajectory'), TrajectoryId.parse);
  final trajectoryMakeup = JsonObject.parse(json.raw('trajectoryMakeup'));
  final startsTurn = json.raw('startsTurn');

  switch (_translatedEvent(json)) {
    case final MessageSaid said:
      if (trajectory != null &&
          startsTurn is bool &&
          exactly({'trajectory', 'startsTurn'})) {
        return SaidOnTrajectory(
          event,
          by: by,
          translatedEvent: said,
          trajectory: trajectory,
          startsTurn: startsTurn,
        );
      }
      final (mission, missionField) = _readMission(json) ?? (null, null);
      if (mission == null ||
          missionField == null ||
          trajectoryMakeup == null ||
          json.raw('startsTrajectory') != true ||
          startsTurn != true ||
          !exactly({
            'startsTrajectory',
            missionField,
            'trajectoryMakeup',
            'startsTurn',
          })) {
        return null;
      }
      return SaidStartsTrajectory(
        event,
        by: by,
        translatedEvent: said,
        mission: mission,
        trajectoryMakeup: trajectoryMakeup,
      );
    case final EventAboutEarlierMessage about:
      if (trajectory == null || !exactly({'trajectory'})) return null;
      return EventAboutEarlierMessageOnTrajectory(
        event,
        by: by,
        translatedEvent: about,
        trajectory: trajectory,
      );
    case final ShownMessageJudged judged:
      if (trajectory == null || !exactly({'trajectory'})) return null;
      return ShownMessageJudgedOnTrajectory(
        event,
        by: by,
        translatedEvent: judged,
        trajectory: trajectory,
      );
    case final ActorsJoinedAddress joined:
      if (_read(json.raw('mission'), MissionId.parse) case final mission?
          when exactly({'mission'})) {
        return JoinIntoMission(
          event,
          by: by,
          translatedEvent: joined,
          mission: mission,
        );
      }
      if (json.raw('startsMission') != true ||
          trajectoryMakeup == null ||
          !exactly({'startsMission', 'trajectoryMakeup'})) {
        return null;
      }
      return JoinStartsMission(
        event,
        by: by,
        translatedEvent: joined,
        trajectoryMakeup: trajectoryMakeup,
      );
    case PersonAskedToCloseTrajectory() || null:
      return null;
  }
}

/// The mission [json] names, and the field it names it by; null unless
/// exactly one of `mission` and `startsMission` is there and well formed.
(MissionPlacement, String)? _readMission(JsonObject json) {
  final inMission = json.has('mission');
  if (inMission == json.has('startsMission')) return null;
  if (inMission) {
    final mission = _read(json.raw('mission'), MissionId.parse);
    return mission == null ? null : (InMission(mission), 'mission');
  }
  if (json.raw('startsMission') != true) return null;
  return (const StartsMission(), 'startsMission');
}

EventNotAdmittedToMission? _notAdmitted(
  ObjectId event,
  DecidedBy by,
  JsonObject json,
) {
  final why = _read(json.raw('why'), _NotAdmittedWhy.parse);
  if (why == null) return null;
  // The reasons with no address: the event never became one.
  final unaddressed = switch (why) {
    _NotAdmittedWhy.relayedEventUnreadable => RelayedEventUnreadable.new,
    _NotAdmittedWhy.duplicateEvent ||
    _NotAdmittedWhy.addressNotAdmittedToMission ||
    _NotAdmittedWhy.saidStartsNoTurn ||
    _NotAdmittedWhy.judgedMessageHasNoTrajectory ||
    _NotAdmittedWhy.settingsChoiceHasNoTrajectory ||
    _NotAdmittedWhy.closeAskedForTrajectoryNotOpenAtAddress ||
    _NotAdmittedWhy.changeToUnadmittedMessage => null,
  };
  if (unaddressed != null) {
    return json.keys.length == 3 ? unaddressed(event, by: by) : null;
  }
  final addressInExternalSystem = _read(
    json.raw('addressInExternalSystem'),
    AddressInExternalSystem.parse,
  );
  final key = _read(json.raw('key'), EventKey.parse);
  if (addressInExternalSystem == null || key == null) return null;
  switch (why) {
    case _NotAdmittedWhy.relayedEventUnreadable:
      return null;
    case _NotAdmittedWhy.duplicateEvent:
      final of = _read(json.raw('of'), ObjectId.parse);
      if (of == null || json.keys.length != 6) return null;
      return DuplicateEvent(
        event,
        by: by,
        addressInExternalSystem: addressInExternalSystem,
        key: key,
        of: of,
      );
    case _NotAdmittedWhy.changeToUnadmittedMessage:
      final message = _read(json.raw('message'), SourceMessageId.parse);
      if (message == null || json.keys.length != 6) return null;
      return ChangeToUnadmittedMessage(
        event,
        by: by,
        addressInExternalSystem: addressInExternalSystem,
        key: key,
        message: message,
      );
    case _NotAdmittedWhy.addressNotAdmittedToMission:
      if (json.keys.length != 5) return null;
      return AddressNotAdmittedToMission(
        event,
        by: by,
        addressInExternalSystem: addressInExternalSystem,
        key: key,
      );
    case _NotAdmittedWhy.saidStartsNoTurn:
      if (json.keys.length != 5) return null;
      return SaidStartsNoTurn(
        event,
        by: by,
        addressInExternalSystem: addressInExternalSystem,
        key: key,
      );
    case _NotAdmittedWhy.judgedMessageHasNoTrajectory:
      if (json.keys.length != 5) return null;
      return JudgedMessageHasNoTrajectory(
        event,
        by: by,
        addressInExternalSystem: addressInExternalSystem,
        key: key,
      );
    case _NotAdmittedWhy.settingsChoiceHasNoTrajectory:
      if (json.keys.length != 5) return null;
      return SettingsChoiceHasNoTrajectory(
        event,
        by: by,
        addressInExternalSystem: addressInExternalSystem,
        key: key,
      );
    case _NotAdmittedWhy.closeAskedForTrajectoryNotOpenAtAddress:
      if (json.keys.length != 5) return null;
      return CloseAskedForTrajectoryNotOpenAtAddress(
        event,
        by: by,
        addressInExternalSystem: addressInExternalSystem,
        key: key,
      );
  }
}

/// [value] parsed by [parse] when it is a string; null otherwise.
T? _read<T>(Object? value, T? Function(String) parse) =>
    value is String ? parse(value) : null;
