/// The format of the logbook entries the docking station writes, and
/// nothing of how it decides.
///
/// [AdmissionDecision] and its cases, which the docking station records one
/// entry each, with the entry kinds in [DockingStationEntryKind] and their
/// encoding in [encodeDecision] and [decodeDecision]. And a person's choice
/// of a trajectory's call settings, [CallSettingsChosen], with its own JSON.
///
/// The translated event an admission carries, and the interface a module
/// implements to make one, are is_relayed_event_vocabulary's, which a
/// dependent imports itself; they are not exported here.
///
/// A decoder here that refuses by throwing throws is_relayed_event_vocabulary's
/// `RefusalHoldingNoSentText`, whose message names a [DockingStationPart] or
/// a part of the translated event and never repeats what the sender wrote.
///
/// A follower of trajectories, which needs only where each event goes,
/// imports `trajectory_followers.dart` instead, which never decodes what
/// strangers sent.
library;

export 'src/call_settings_chosen.dart';
export 'src/decision.dart';
export 'src/decision_wire.dart';
export 'src/delivery_item.dart';
export 'src/operator_name.dart';
export 'src/refusal.dart' show DockingStationPart;
