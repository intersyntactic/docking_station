/// Reading a subscription's backlog: every entry up to the logbook's
/// `caught-up`, or nothing when the subscription ends before it.
library;

import 'package:is_logbook_client/is_logbook_client.dart'
    show CaughtUp, Entry, Subscribed;

/// The entries [subscription] sends before `caught-up`, in order, or null
/// when it ends first: a backlog cut short is not the logbook's state, so a
/// caller can't take its last entry for the newest.
Future<List<Entry>?> readUntilCaughtUp(Stream<Subscribed> subscription) async {
  final entries = <Entry>[];
  await for (final item in subscription) {
    switch (item) {
      case Entry():
        entries.add(item);
      case CaughtUp():
        return entries;
    }
  }
  return null;
}
