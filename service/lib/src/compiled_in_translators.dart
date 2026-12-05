/// The translators compiled into the service, one per event source.
library;

import 'package:is_docking_station_api/is_docking_station_api.dart'
    show TranslatesRelayedEvents;
import 'package:is_teams_module/is_teams_module.dart' show TeamsEventTranslator;
import 'package:is_whatsapp_module/is_whatsapp_module.dart'
    show WhatsAppEventTranslator;

/// The translators bin/docking_station.dart runs with, and whose sources'
/// kinds bin/subscribed_kinds.dart prints.
const compiledInTranslators = <TranslatesRelayedEvents<Object?>>[
  TeamsEventTranslator(),
  WhatsAppEventTranslator(),
];
