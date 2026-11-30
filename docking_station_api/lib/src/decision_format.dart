/// Which format a decision entry is written in, so a field can be added
/// reader first: every reader learns a new format, and only then does the
/// docking station write it.
library;

import 'package:checked_json/checked_json.dart' show JsonObject;

/// The field a decision entry names its format in.
const decisionFormatField = 'decisionFormat';

/// The format the docking station writes: 2, an admission holding
/// `trajectoryMakeup` and its reply endpoint only inside the translated
/// event. Format 1 held `rules` and a second copy of the endpoint, and no
/// logbook holds both.
const decisionFormatWritten = 2;

/// [json] without its [decisionFormatField], when it names the format this
/// reads. Null for any other format, or none, so an entry of another shape
/// is refused for its format rather than for a field it happens to lack.
JsonObject? withoutKnownDecisionFormat(JsonObject json) =>
    switch (json.raw(decisionFormatField)) {
      decisionFormatWritten => json.without(const {decisionFormatField}),
      _ => null,
    };
