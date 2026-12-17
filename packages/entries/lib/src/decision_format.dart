/// Which format a decision entry is written in, so a field can be added
/// reader first: every reader learns a new format, and only then does the
/// docking station write it.
library;

import 'package:checked_json/checked_json.dart' show JsonObject;

/// The field a decision entry names its format in.
const decisionFormatField = 'decisionFormat';

/// The format the docking station writes: 4, a decision at an event naming
/// its delivery item, `event` and `position`, whose translated event names
/// where the trajectory posts as `postEndpoint`. A reader of another format
/// refuses the entry rather than read a start as naming nowhere to post.
const decisionFormatWritten = 4;

/// [json] without its [decisionFormatField], when it names the format this
/// reads. Null for any other format, or none, so an entry of another shape
/// is refused for its format rather than for a field it happens to lack.
JsonObject? withoutKnownDecisionFormat(JsonObject json) =>
    switch (json.raw(decisionFormatField)) {
      decisionFormatWritten => json.without(const {decisionFormatField}),
      _ => null,
    };
