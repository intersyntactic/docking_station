// What an entry or a module holds is a stranger's text, and a refusal's
// message ends up in logs. These hold that no refusal repeats it: by where
// refusals are built and passed on, and by planting a marker in each place a
// sender writes and finding it in no refusal.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart' show Token;
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:checked_json/checked_json.dart' show JsonObject;
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_docking_station_entries/is_docking_station_entries.dart';
import 'package:is_relayed_event_vocabulary/is_relayed_event_vocabulary.dart';
import 'package:is_docking_station_entries/trajectory_followers.dart';
import 'package:is_account_vocabulary/is_account_vocabulary.dart' show Account;
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndAccount, ModelName;
import 'package:is_node_vocabulary/is_node_vocabulary.dart'
    show ActorId, DecidedBy;
import 'package:test/test.dart';

import 'decision_wire_test.dart' show event, makeup, said, translatedEvents;

/// Where [source] breaks the rules on refusals, one line per break: a
/// `FormatException` or `JsonFieldException` built anywhere, a
/// `RefusalHoldingNoSentText` built outside `refused`, an
/// `UnreadableForTrajectoryFollowers` built outside `unreadable`, any type
/// declared as one of these other than `RefusalHoldingNoSentText` itself, a
/// catch that binds an exception of any other type, so could pass its
/// message on, and an `unreadable` call given anything but literal text.
///
/// The text given to `unreadable` may interpolate only the `message` of a
/// caught `RefusalHoldingNoSentText` and the names in [constants]. A call
/// with `// no-sent-text: <why>` on its line or the line above is not
/// checked.
List<String> refusalBreaks(String source, {Set<String> constants = const {}}) {
  final parsed = parseString(content: source, throwIfDiagnostics: true);
  final found = <String>[];
  parsed.unit.accept(
    _RefusalBreakFinder(
      found,
      constants: constants,
      lines: source.split('\n'),
      lineOf: (offset) => parsed.lineInfo.getLocation(offset).lineNumber,
    ),
  );
  return found;
}

/// The names of the top-level constants [source] declares.
Set<String> topLevelConstants(String source) => {
  for (final declaration in parseString(
    content: source,
    throwIfDiagnostics: true,
  ).unit.declarations)
    if (declaration case TopLevelVariableDeclaration(
      variables: VariableDeclarationList(
        keyword: Token(lexeme: 'const'),
        :final variables,
      ),
    ))
      for (final variable in variables) variable.name.lexeme,
};

/// The clauses through which a declared type takes on a supertype.
enum _Clause {
  extended('extends'),
  mixedIn('with'),
  implemented('implements'),
  constrained('on');

  const _Clause(this.keyword);

  final String keyword;
}

final class _RefusalBreakFinder extends RecursiveAstVisitor<void> {
  _RefusalBreakFinder(
    this.found, {
    required this.constants,
    required this.lines,
    required this.lineOf,
  });

  final List<String> found;
  final Set<String> constants;
  final List<String> lines;
  final int Function(int offset) lineOf;

  static const _refusalTypes = {
    'FormatException',
    'JsonFieldException',
    'RefusalHoldingNoSentText',
    'UnreadableForTrajectoryFollowers',
  };

  static String _within(AstNode node) =>
      switch (node.thisOrAncestorOfType<FunctionDeclaration>()) {
        final FunctionDeclaration f => f.name.lexeme,
        null => '<outside a function>',
      };

  void _built(String type, AstNode node) {
    final builtIn = _within(node);
    final allowed = switch (type) {
      'FormatException' || 'JsonFieldException' => false,
      'RefusalHoldingNoSentText' => builtIn == 'refused',
      'UnreadableForTrajectoryFollowers' => builtIn == 'unreadable',
      _ => true,
    };
    if (!allowed) found.add('$type built in $builtIn');
  }

  // Without `new` or `const`, the unresolved tree holds the class as an
  // identifier, in a call (`FormatException(...)`, `checked.X.at(...)`) or
  // a tear-off (`X.new`), so any use of the name counts, except where it
  // declares a constructor, names an import, or is a doc reference.
  @override
  void visitSimpleIdentifier(SimpleIdentifier node) {
    final declares = switch (node.parent) {
      ConstructorDeclaration(:final typeName) => typeName == node,
      CommentReference() || Combinator() => true,
      _ => false,
    };
    if (!declares) _built(node.name, node);
    super.visitSimpleIdentifier(node);
  }

  // Unresolved, `const JsonFieldException.at(...)` reads the class as an
  // import prefix and `at` as the type, so the prefix is checked too.
  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    final type = node.constructorName.type;
    if (type.importPrefix case final prefix?) _built(prefix.name.lexeme, node);
    _built(type.name.lexeme, node);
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

  // A type is a refusal whichever clause names one, so each is read.
  void _declared(String name, List<(_Clause, NamedType?)> supertypes) {
    for (final (clause, type) in supertypes) {
      final supertype = type?.name.lexeme;
      if (supertype == null || !_refusalTypes.contains(supertype)) continue;
      if (name == 'RefusalHoldingNoSentText' &&
          clause == _Clause.extended &&
          supertype == 'FormatException') {
        continue;
      }
      found.add('$name ${clause.keyword} $supertype');
    }
  }

  static List<(_Clause, NamedType?)> _clauses({
    NamedType? extended,
    WithClause? withClause,
    ImplementsClause? implemented,
    MixinOnClause? on,
  }) => [
    (_Clause.extended, extended),
    for (final type in withClause?.mixinTypes ?? <NamedType>[])
      (_Clause.mixedIn, type),
    for (final type in implemented?.interfaces ?? <NamedType>[])
      (_Clause.implemented, type),
    for (final type in on?.superclassConstraints ?? <NamedType>[])
      (_Clause.constrained, type),
  ];

  @override
  void visitClassDeclaration(ClassDeclaration node) {
    _declared(
      node.namePart.typeName.lexeme,
      _clauses(
        extended: node.extendsClause?.superclass,
        withClause: node.withClause,
        implemented: node.implementsClause,
      ),
    );
    super.visitClassDeclaration(node);
  }

  @override
  void visitClassTypeAlias(ClassTypeAlias node) {
    _declared(
      node.name.lexeme,
      _clauses(
        extended: node.superclass,
        withClause: node.withClause,
        implemented: node.implementsClause,
      ),
    );
    super.visitClassTypeAlias(node);
  }

  @override
  void visitMixinDeclaration(MixinDeclaration node) {
    _declared(
      node.name.lexeme,
      _clauses(implemented: node.implementsClause, on: node.onClause),
    );
    super.visitMixinDeclaration(node);
  }

  @override
  void visitEnumDeclaration(EnumDeclaration node) {
    _declared(
      node.namePart.typeName.lexeme,
      _clauses(withClause: node.withClause, implemented: node.implementsClause),
    );
    super.visitEnumDeclaration(node);
  }

  @override
  void visitExtensionTypeDeclaration(ExtensionTypeDeclaration node) {
    _declared(
      node.namePart.typeName.lexeme,
      _clauses(implemented: node.implementsClause),
    );
    super.visitExtensionTypeDeclaration(node);
  }

  @override
  void visitMethodInvocation(MethodInvocation node) {
    if (node.target == null &&
        node.methodName.name == 'unreadable' &&
        !_optedOut(node)) {
      for (final Argument(argumentExpression: text)
          in node.argumentList.arguments) {
        if (!_holdsNoSentText(text)) {
          found.add('unreadable given ${text.toSource()} in ${_within(node)}');
        }
      }
    }
    super.visitMethodInvocation(node);
  }

  bool _optedOut(AstNode node) {
    final line = lineOf(node.offset);
    return [
      lines[line - 1],
      if (line > 1) lines[line - 2],
    ].any((l) => l.contains('// no-sent-text:'));
  }

  bool _holdsNoSentText(Expression text) => switch (text) {
    SimpleStringLiteral() => true,
    AdjacentStrings(:final strings) => strings.every(_holdsNoSentText),
    StringInterpolation(:final elements) => elements.every(
      (element) => switch (element) {
        InterpolationString() => true,
        InterpolationExpression(:final expression) => _named(expression),
      },
    ),
    _ => _named(text),
  };

  // A constant, or the message of a refusal caught around [expression].
  bool _named(Expression expression) => switch (expression) {
    SimpleIdentifier(:final name) => constants.contains(name),
    PrefixedIdentifier(
      :final prefix,
      identifier: SimpleIdentifier(name: 'message'),
    ) =>
      _caughtRefusal(prefix.name, expression),
    _ => false,
  };

  static bool _caughtRefusal(String name, AstNode node) {
    for (AstNode? n = node.parent; n != null; n = n.parent) {
      if (n case CatchClause(:final exceptionType?, :final exceptionParameter?)
          when exceptionParameter.name.lexeme == name) {
        return exceptionType.toSource() == 'RefusalHoldingNoSentText';
      }
    }
    return false;
  }
}

const _sent = 'SENT-TEXT-7f3a';

final _choice = CallSettingsChosen(
  event: DeliveryItem.first(ObjectId.parse('a' * 64)!),
  chooser: ActorId.parse('teams:t/p')!,
  settings: ModelAndAccount(
    account: Account.parse('nick-claude-personal')!,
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
    final files = [
      for (final file in Directory('lib').listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart')) file,
    ];
    final constants = {
      for (final file in files) ...topLevelConstants(file.readAsStringSync()),
    };
    final breaks = [
      for (final file in files)
        for (final b in refusalBreaks(
          file.readAsStringSync(),
          constants: constants,
        ))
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
        n() => JsonFieldException.at(path, 'w');
        o() => const JsonFieldException.at(path, 'w');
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
        'JsonFieldException built in n',
        'JsonFieldException built in o',
        'FormatException built in p',
        'FormatException built in q',
        'RefusalHoldingNoSentText built in i',
        'catch binds a FormatException in j',
        'catch binds a anything in k',
        'Leaky extends FormatException',
      ],
    );
  });

  test('the finder sees each way a type becomes a refusal', () {
    expect(
      refusalBreaks('''
        class A implements FormatException {}
        class B extends Object with JsonFieldException {}
        class C extends RefusalHoldingNoSentText {}
        class D = Object with M implements FormatException;
        mixin E on FormatException {}
        mixin F implements JsonFieldException {}
        enum G implements FormatException { g }
        extension type H(FormatException e) implements FormatException {}
        final class I extends UnreadableForTrajectoryFollowers {}
        class J implements Exception {}
        final class RefusalHoldingNoSentText extends FormatException {}
      '''),
      [
        'A implements FormatException',
        'B with JsonFieldException',
        'C extends RefusalHoldingNoSentText',
        'D implements FormatException',
        'E on FormatException',
        'F implements JsonFieldException',
        'G implements FormatException',
        'H implements FormatException',
        'I extends UnreadableForTrajectoryFollowers',
      ],
    );
  });

  test('the finder sees text that may be sent reach `unreadable`', () {
    expect(
      refusalBreaks(
        constants: {'field'},
        r'''
        a() => unreadable('literal');
        b() => unreadable('adjacent ' 'literals');
        c() => unreadable('`$field` names a constant');
        d() { try {} on RefusalHoldingNoSentText catch (e) {
          return unreadable(e.message);
        } }
        e() { try {} on RefusalHoldingNoSentText catch (e) {
          return unreadable('wrapped: ${e.message}');
        } }
        f(json) => unreadable('`${json.raw('kind')}` is no kind');
        g(json) => unreadable(json.raw('kind'));
        h(String sent) => unreadable('says $sent');
        i() { try {} on FormatException catch (e) {
          return unreadable(e.message);
        } }
        j(e) => unreadable(e.message);
        k(json) => unreadable('a' '$json');
        // no-sent-text: these are the names of fields, not their values.
        l(fields) => unreadable('${fields.join(', ')}');
        m(json) => UnreadableForTrajectoryFollowers(json);
        unreadable(why) => UnreadableForTrajectoryFollowers(why);
      ''',
      ),
      [
        "unreadable given '`\${json.raw('kind')}` is no kind' in f",
        "unreadable given json.raw('kind') in g",
        "unreadable given 'says \$sent' in h",
        'catch binds a FormatException in i',
        'unreadable given e.message in i',
        'unreadable given e.message in j',
        "unreadable given 'a' '\$json' in k",
        'UnreadableForTrajectoryFollowers built in m',
      ],
    );
  });

  test(
    'the finder sees every spelling of building or tearing off an exception',
    () {
      final spellings = [
        for (final keyword in ['', 'new ', 'const '])
          for (final prefix in ['', 'checked.'])
            for (final constructor in ['', '.at'])
              '$keyword${prefix}JsonFieldException$constructor(a, b)',
      ];
      spellings.addAll([
        'JsonFieldException.at',
        'checked.JsonFieldException.at',
        'JsonFieldException.new',
      ]);
      expect([
        for (final spelling in spellings)
          if (!refusalBreaks('f() => $spelling;')
              .contains('JsonFieldException built in f'))
            spelling,
      ], isEmpty);
    },
  );

  test('the choice key list a refusal names is the keys a choice writes', () {
    expect(
      RegExp(r'`(\w+)`')
          .allMatches(DockingStationPart.choiceFields.wanted)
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
      'choice account': _refusal(
        () => CallSettingsChosen.fromJson(
          good.withFields({
            'settings': settings.withFields({'account': _sent}),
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
      'said by a person': _refusal(
        () =>
            decodeTranslatedEvent(translated.withFields({'byAPerson': _sent})),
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
      'event post endpoint': _refusal(
        () => decodeTranslatedEvent(
          translated.withFields({
            'postEndpoint': {_sent: 1},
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
      'post endpoint': _refusal(
        () => _follow(
          'event-admitted-to-mission',
          start.withFields({
            'translatedEvent': translated.withFields({'postEndpoint': _sent}),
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
