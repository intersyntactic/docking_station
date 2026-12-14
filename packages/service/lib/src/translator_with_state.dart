/// A module's translator stepped as the docking station steps it, keeping
/// the state it returned last.
library;

import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem;
import 'package:is_docking_station_format/is_docking_station_format.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart'
    show EventKey, RelayedEvent, RelayedEventSource;

/// One module's translator, with the state it returned last, which it is
/// given with each event.
///
/// The state is kept from an [EventTranslated] the first time its address
/// and key are seen, and from nothing else. A redelivery's state is
/// discarded, since stepping back to it would undo what came between, such
/// as an edit. An [EventUnreadable] read nothing, and a
/// [TranslatorBehindRelay] could read nothing, so neither changes it.
final class TranslatorWithState<S> {
  TranslatorWithState(this._translator) : _state = _translator.start;

  final TranslatesRelayedEvents<S> _translator;
  S _state;
  final _seen = <(AddressInExternalSystem, EventKey)>{};

  RelayedEventSource get source => _translator.source;

  /// What the translator made of [event], given the state kept so far.
  StepTaken<S> step(RelayedEvent event) {
    final taken = _translator.step(_state, event);
    if (taken case EventTranslated(:final state, :final event)) {
      final firstTime = switch (event) {
        AddressedEvent(:final addressInExternalSystem, :final key) => _seen.add(
          (addressInExternalSystem, key),
        ),
        NothingToAdmit() => true,
      };
      if (firstTime) _state = state;
    }
    return taken;
  }
}
