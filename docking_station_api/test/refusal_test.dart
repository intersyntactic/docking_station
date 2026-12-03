// What an entry or a module holds is a stranger's text, and a refusal's
// message ends up in logs. These hold that no refusal repeats it: by where
// refusals are built and passed on, and by planting a marker in each place a
// sender writes and finding it in no refusal.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_docking_station_api/is_docking_station_api.dart';
import 'package:is_docking_station_api/trajectory_followers.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndSignIn, ModelName, ModelSignInName;
import 'package:is_shapes/is_shapes.dart' show ActorId, DecidedBy;
import 'package:test/test.dart';

import 'decision_wire_test.dart' show event, makeup, said, translatedEvents;

/// Where [source] breaks the rules on refusals, one line per break: a
/// `FormatException` or `JsonFieldException` built anywhere, a
/// `RefusalHoldingNoSentText` built outside `refused`, a `FormatException`
/// subclass other than it, and a catch that binds an exception of any other
/// type, so could pass its message on.
List<String> refusalBreaks(String source) {
  final unit = parseString(content: source, throwIfDiagnostics: false).unit;
  final found = <String>[];
  unit.accept(_RefusalBreakFinder(found));
  return found;
}

final class _RefusalBreakFinder extends RecursiveAstVisitor<void> {
  _RefusalBreakFinder(this.found);

  final List<String> found;

  static String _within(AstNode node) =>
      switch (node.thisOrAncestorOfType<FunctionDeclaration>()) {
        final FunctionDeclaration f => f.name.lexeme,
        null => '<outside a function>',
      };

  void _built(String type, AstNode node) {
    if (type == 'FormatException' || type == 'JsonFieldException') {
      found.add('$type built in ${_within(node)}');
    } else if (type == 'RefusalHoldingNoSentText' &&
        _within(node) != 'refused') {
      found.add('$type built in ${_within(node)}');
    }
  }

  // Without `new` or `const`, the unresolved tree reads a construction as a
  // call: `FormatException(...)`, `RefusalHoldingNoSentText._(...)`, or
  // through an import prefix `core.FormatException(...)`, where the class
  // is the method's name. So both names are checked.
  @override
  void visitMethodInvocation(MethodInvocation node) {
    switch (node.target) {
      case null:
        _built(node.methodName.name, node);
      case SimpleIdentifier(:final name):
        _built(name, node);
        _built(node.methodName.name, node);
    }
    super.visitMethodInvocation(node);
  }

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    _built(node.constructorName.type.name.lexeme, node);
    super.visitInstanceCreationExpression(node);
  }

  @override
  void visitCatchClause(CatchClause node) {
    final caught = node.exceptionType?.toSource();
    if (node.exceptionParameter != null &&
        caught != 'RefusalHoldingNoSentText') {
      found.add('catch binds a ${caught ?? 'anything'} in ${_within(node)}');
    }
    super.visitCatchClause(node);
  }

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    final superclass = node.extendsClause?.superclass.name.lexeme;
    if ((superclass == 'FormatException' ||
            superclass == 'JsonFieldException') &&
        node.namePart.typeName.lexeme != 'RefusalHoldingNoSentText') {
      found.add('${node.namePart.typeName.lexeme} extends $superclass');
    }
    super.visitClassDeclaration(node);
  }
}

const _sent = 'SENT-TEXT-7f3a';

final _choice = CallSettingsChosen(
  event: ObjectId.parse('a' * 64)!,
  chooser: ActorId.parse('teams:t/p')!,
  settings: ModelAndSignIn(
    signIn: ModelSignInName.parse('anthropic-api')!,
    model: ModelName.parse('claude-opus-5-5')!,
  ),
  effort: Effort.high,
  how: const ChosenInDialog(),
);

/// The message of what [decode] throws, or the reason a follower gives;
/// null when it reads.
String? _refusal(Object? Function() decode) {
  try {
    return switch (decode()) {
      UnreadableForTrajectoryFollowers(:final why) => why,
      _ => null,
    };
  } on FormatException catch (e) {
    return e.message;
  }
}

DecisionReadForTrajectoryFollowers<JsonObject, JsonObject> _follow(
  String kind,
  Object? json, {
  JsonObject Function(JsonObject json)? makeupParser,
  JsonObject Function(JsonObject json)? tableParser,
}) {
  final entry = Uint8List.fromList(
    utf8.encode('$kind\n-\n${json is String ? json : jsonEncode(json)}'),
  );
  return readForTrajectoryFollowers(
    entry,
    logbookId: ObjectId.of(entry),
    trajectoryMakeup: makeupParser ?? (json) => json,
    rulesTable: tableParser ?? (json) => json,
  );
}

void main() {
  test('every refusal in lib/ is built by `refused`, and only its message '
      'is passed on', () {
    final breaks = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final b in refusalBreaks(file.readAsStringSync()))
            '${file.path}: $b',
    ];
    expect(breaks, isEmpty);
  });

  test('the finder sees each way a refusal rule is broken', () {
    expect(
      refusalBreaks('''
        f() => FormatException('a');
        g() => new FormatException('b');
        h() => const JsonFieldException('c', 'd');
        p() => core.FormatException('p');
        q() => new core.FormatException('q');
        i() => RefusalHoldingNoSentText._('e', 'f');
        refused(a, b) => RefusalHoldingNoSentText._(a, b);
        j() { try {} on FormatException catch (e) {} }
        k() { try {} catch (e) {} }
        l() { try {} on RefusalHoldingNoSentText catch (e) {} }
        m() { try {} on FormatException {} }
        class Leaky extends FormatException {}
        final class RefusalHoldingNoSentText extends FormatException {}
      '''),
      [
        'FormatException built in f',
        'FormatException built in g',
        'JsonFieldException built in h',
        'FormatException built in p',
        'FormatException built in q',
        'RefusalHoldingNoSentText built in i',
        'catch binds a FormatException in j',
        'catch binds a anything in k',
        'Leaky extends FormatException',
      ],
    );
  });

  test('the choice key list a refusal names is the keys a choice writes', () {
    expect(
      RegExp(r'`(\w+)`')
          .allMatches(RefusedPart.choiceFields.wanted)
          .map((m) => m[1])
          .toSet(),
      _choice.toJson().keys.toSet(),
    );
  });

  test('no refusal repeats what a sender wrote', () {
    final good = _choice.toJson();
    final settings = good.object('settings');
    final admitted = encodeDecision(
      SaidStartsTrajectory(
        event,
        by: DecidedBy.rules,
        translatedEvent: said,
        mission: const StartsMission(),
        trajectoryMakeup: makeup,
      ),
    );
    final start = JsonObject.decode(utf8.decode(admitted.$2));
    final translated = start.object('translatedEvent');
    Never parserRefuses(JsonObject _) => throw const FormatException(_sent);

    final refusals = <String, String?>{
      'choice format': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({'choiceFormat': _sent}),
        ),
      ),
      'choice key': _refusal(
        () => CallSettingsChosen.fromJson(good.withFields({_sent: 1})),
      ),
      'choice how': _refusal(
        () => CallSettingsChosen.fromJson(good.withFields({'how': _sent})),
      ),
      'choice how object': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({
            'how': {_sent: 1},
          }),
        ),
      ),
      'choice sign-in': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({
            'settings': settings.withFields({'signIn': _sent}),
          }),
        ),
      ),
      'choice model': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({
            'settings': settings.withFields({'model': '$_sent with spaces'}),
          }),
        ),
      ),
      'choice settings key': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({
            'settings': settings.withFields({_sent: 1}),
          }),
        ),
      ),
      'followed choice': _refusal(
        () => _follow('call-settings-chosen', good.withFields({'how': _sent})),
      ),
      'event case': _refusal(
        () => decodeTranslatedEvent(translated.withFields({'case': _sent})),
      ),
      'event key': _refusal(
        () => decodeTranslatedEvent(translated.withFields({_sent: 1})),
      ),
      'said node shape': _refusal(
        () => decodeTranslatedEvent(
          translated.withFields({
            'node': {'shape': _sent},
          }),
        ),
      ),
      'said node key': _refusal(
        () => decodeTranslatedEvent(
          translated.withFields({
            'node': translated.object('node').withFields({_sent: 1}),
          }),
        ),
      ),
      'change shape': _refusal(
        () => decodeTranslatedEvent(
          encodeTranslatedEvent(
            translatedEvents.whereType<MessageChanged>().first,
          ).withFields({
            'change': {'shape': _sent},
          }),
        ),
      ),
      'verdict shape': _refusal(
        () => decodeTranslatedEvent(
          encodeTranslatedEvent(
            translatedEvents.whereType<ShownMessageJudged>().first,
          ).withFields({
            'verdict': {'shape': _sent},
          }),
        ),
      ),
      'event reply endpoint': _refusal(
        () => decodeTranslatedEvent(
          translated.withFields({
            'replyEndpoint': {_sent: 1},
          }),
        ),
      ),
      'not JSON': _refusal(
        () => _follow('event-admitted-to-mission', '{"$_sent"'),
      ),
      'decision format': _refusal(
        () => _follow(
          'event-admitted-to-mission',
          start.withFields({'decisionFormat': _sent}),
        ),
      ),
      'decision key': _refusal(
        () =>
            _follow('event-admitted-to-mission', start.withFields({_sent: 1})),
      ),
      'makeup parser': _refusal(
        () => _follow(
          'event-admitted-to-mission',
          start,
          makeupParser: parserRefuses,
        ),
      ),
      'reply endpoint': _refusal(
        () => _follow(
          'event-admitted-to-mission',
          start.withFields({
            'translatedEvent': translated.withFields({'replyEndpoint': _sent}),
          }),
        ),
      ),
      'rules table parser': _refusal(
        () => _follow('rules-version', {
          'rows': <Object?>[],
        }, tableParser: parserRefuses),
      ),
    };
    expect(
      refusals.entries.where((r) => r.value == null).map((r) => r.key),
      isEmpty,
      reason: 'each of these must be refused for the test to mean anything',
    );
    expect({
      for (final MapEntry(:key, :value) in refusals.entries)
        if (value!.contains(_sent)) key: value,
    }, isEmpty);
  });
}
