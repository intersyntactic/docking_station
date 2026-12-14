/// The docking station's contract: what other parts of intersyntactic import
/// to speak with the docking station, and nothing of how it decides.
///
/// Events in: [TranslatesRelayedEvents], which a module implements, the
/// [StepTaken] it gives for each relayed event, the [TranslatedEvent] inside
/// one (`RelayedEvent`,
/// `RelayedEventSource` and `EventKey` come from
/// is_relayed_event_vocabulary, which a module depends on itself; they are
/// not exported here). Decisions out:
/// [AdmissionDecision] and its cases, which the docking station records one
/// entry each. And the logbook encoding of both: [encodeTranslatedEvent] and
/// [decodeTranslatedEvent], [encodeDecision] and [decodeDecision], with the
/// entry kinds in [DockingStationEntryKind]. And a person's choice of a
/// trajectory's call settings, [CallSettingsChosen], with its own JSON.
///
/// A decoder here that refuses by throwing throws a [RefusalHoldingNoSentText],
/// whose message names the [RefusedPart] and never repeats what the sender
/// wrote.
///
/// A follower of trajectories, which needs only where each event goes,
/// imports `trajectory_followers.dart` instead, which never decodes what
/// strangers sent.
library;

export 'src/call_settings_chosen.dart';
export 'src/decision.dart';
export 'src/decision_wire.dart';
export 'src/operator_name.dart';
export 'src/refusal.dart' show RefusalHoldingNoSentText, RefusedPart;
export 'src/translated_event.dart';
export 'src/translated_event_wire.dart';
export 'src/whether_for_the_agent.dart';
export 'src/whether_said_by_a_person.dart';
