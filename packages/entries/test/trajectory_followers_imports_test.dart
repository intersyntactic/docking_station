// The flight director is the trusted base, and imports
// trajectory_followers.dart so that what strangers sent is never decoded in it.
// That holds only while nothing trajectory_followers.dart reaches, in this
// package or
// any other, imports the packages that decode it. This walks the whole
// graph, so it is a check and not a hope.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:test/test.dart';

/// The packages trajectory_followers.dart may reach: this one, the four it
/// names, and what they import. checked_json is trusted: it decodes JSON
/// text and reads fields, and decodes no node type a stranger defined; meta
/// under it holds only annotations. is_model_vocabulary, for a settings
/// choice's model and effort, holds the words of model calls the flight
/// director already reads, and decodes nothing people said in a
/// conversation. is_account_vocabulary, under it for the account a choice
/// names, parses account and bot-pool names by one pattern and imports
/// nothing. is_logbook_vocabulary, under is_model_vocabulary for the entries
/// that stream a call's text, reads the logbook's own framing, which the
/// flight director reads directly too, and decodes nothing people said.
const _allowed = {
  'checked_json',
  'meta',
  'is_docking_station_entries',
  'is_node_vocabulary',
  'is_content_id',
  'is_conversation_vocabulary',
  'is_web_address_vocabulary',
  'is_model_vocabulary',
  'is_account_vocabulary',
  'is_relayed_event_vocabulary',
  'is_refusal_vocabulary',
  'is_logbook_vocabulary',
};

/// is_relayed_event_vocabulary holds the translated event and its decoder,
/// which reads what strangers sent; trajectory_followers.dart may reach only
/// its three narrow libraries and their sources: a translated event's case
/// names, which import nothing, a settings choice's parts, and the refusal
/// types. None of them decodes the translated event.
const _allowedRelayedEventVocabularyFiles = {
  'translated_event_case.dart',
  'call_settings.dart',
  'refusal.dart',
};

/// is_conversation_vocabulary also holds what people said, decoded from
/// what strangers sent; trajectory_followers.dart may reach only its post
/// endpoint library: the endpoint, its pin and platform names (which
/// import nothing), an address, the id a server gave a post (which imports
/// nothing), the sha256 of an approval card's secret (which imports only
/// is_content_id), and the closed set of reasons those refuse with, which
/// imports nothing. None of them reads what people said.
const _allowedConversationVocabularyFiles = {
  'post_endpoint.dart',
  'shape_names.dart',
  'platform_name.dart',
  'address_in_external_system.dart',
  'approval_card_secret_sha256.dart',
  'refused.dart',
  'server_assigned_message_id.dart',
};

/// is_logbook_vocabulary's files, each named so that one added later is read
/// before the flight director reaches it. They parse entry kinds, user ids,
/// which kinds each user may send, the heads of attached, decision and take
/// bodies, which trajectory an admission is to, the agent's own text on its
/// way to a driver, and the logbook's answers to a write. None decodes what
/// people said: the rest of a body is passed on as unread bytes, or its other
/// fields are never read.
const _allowedLogbookVocabularyFiles = {
  'is_logbook_vocabulary.dart',
  'admission_trajectory.dart',
  'attached_body.dart',
  'body_lines.dart',
  'dispatch.dart',
  'kind.dart',
  'kinds_each_user_may_send.dart',
  'live_text.dart',
  'take_body.dart',
  'user_id.dart',
  'write_answer.dart',
};

/// The files of this package trajectory_followers.dart may reach: itself,
/// the operator's name, which imports nothing, the decision format, which
/// imports only checked_json, the settings choice and this package's
/// refusable parts, which import only what is allowed above.
const _allowedOwnFiles = {
  'trajectory_followers.dart',
  'call_settings_chosen.dart',
  'event_entry.dart',
  'operator_name.dart',
  'decision_format.dart',
  'refusal.dart',
};

/// A whole import, export or part directive, up to its semicolon, with its
/// first URI.
final _directive = RegExp(
  r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"][^;]*;''',
  multiLine: true,
);

/// A conditional import's alternative, `if (dart.library.x) 'uri'`, looked
/// for only inside a directive [_directive] matched.
final _conditional = RegExp(r'''\bif\s*\([^)]*\)\s*['"]([^'"]+)['"]''');

void main() {
  test('trajectory_followers.dart reaches no package that decodes what '
      'strangers '
      'sent', () {
    // The package config this test runs under: at the workspace root, not
    // beside this package.
    final configUri = Isolate.packageConfigSync!;
    final config = jsonDecode(
      File.fromUri(configUri).readAsStringSync(),
    ) as Map<String, Object?>;
    final libs = {
      for (final p in (config['packages'] as List).cast<Map<String, Object?>>())
        // A root has no trailing `/`, so resolving against it as it is
        // would drop its last segment.
        p['name'] as String: configUri
            .resolve('${p['rootUri']}/')
            .resolve('${p['packageUri'] ?? 'lib/'}'),
    };

    Uri resolve(Uri from, String target) {
      final uri = Uri.parse(target);
      if (uri.scheme != 'package') return from.resolveUri(uri);
      final [name, ...rest] = uri.pathSegments;
      return libs[name]!.resolve(rest.join('/'));
    }

    String? packageOf(Uri file) {
      for (final MapEntry(key: name, value: lib) in libs.entries) {
        if (file.toString().startsWith(lib.toString())) return name;
      }
      return null;
    }

    final start = libs['is_docking_station_entries']!.resolve(
      'trajectory_followers.dart',
    );
    final seen = <Uri>{};
    final reached = <String>{};
    final todo = [start];
    while (todo.isNotEmpty) {
      final file = todo.removeLast();
      if (!seen.add(file)) continue;
      reached.add(packageOf(file) ?? '$file');
      final source = File.fromUri(file).readAsStringSync();
      for (final directive in _directive.allMatches(source)) {
        for (final target in [
          directive[1]!,
          for (final alternative in _conditional.allMatches(directive[0]!))
            alternative[1]!,
        ]) {
          if (target.startsWith('dart:')) continue;
          todo.add(resolve(file, target));
        }
      }
    }

    // The walk followed imports at all: a walk that stopped at the start
    // file would pass every check below.
    expect(
      reached,
      containsAll(['is_node_vocabulary', 'is_conversation_vocabulary']),
      reason: '$reached',
    );
    expect(reached.difference(_allowed), isEmpty, reason: '$reached');
    // And within this package, only the files allowed above.
    final own = seen
        .where((f) => packageOf(f) == 'is_docking_station_entries')
        .map((f) => f.pathSegments.last)
        .toSet();
    expect(own.difference(_allowedOwnFiles), isEmpty, reason: '$own');
    final conversation = seen
        .where((f) => packageOf(f) == 'is_conversation_vocabulary')
        .map((f) => f.pathSegments.last)
        .toSet();
    expect(
      conversation.difference(_allowedConversationVocabularyFiles),
      isEmpty,
      reason: '$conversation',
    );
    final relayedEvent = seen
        .where((f) => packageOf(f) == 'is_relayed_event_vocabulary')
        .map((f) => f.pathSegments.last)
        .toSet();
    expect(
      relayedEvent.difference(_allowedRelayedEventVocabularyFiles),
      isEmpty,
      reason: '$relayedEvent',
    );
    final logbook = seen
        .where((f) => packageOf(f) == 'is_logbook_vocabulary')
        .map((f) => f.pathSegments.last)
        .toSet();
    expect(
      logbook.difference(_allowedLogbookVocabularyFiles),
      isEmpty,
      reason: '$logbook',
    );
  });
}
