/// Checking a given tool's proposal when the makeup file is read.
library;

import 'package:checked_json/checked_json.dart'
    show JsonFieldException, JsonObject;
import 'package:is_action_vocabulary/is_action_vocabulary.dart'
    show Action, NotAnAction;
import 'package:is_tool_definition_vocabulary/is_tool_definition_vocabulary.dart'
    show ProposalCheck;
import 'package:is_tool_expression_language/is_tool_expression_language.dart'
    show Evaluated, Refused, evaluate;

/// Accepts a tool whose fixed proposal works out to an action the flight
/// director's own reader reads. Without it, a tool with a mistyped origin or
/// path would be offered to the model and refused on every call.
///
/// It says only that the proposal is an action, not that the rules table
/// allows it: the table can change while the makeup stays. A tool whose
/// proposal takes the model's input isn't checked, since there is nothing to
/// work out until it is called; [ProposalCheck] accepts it unasked.
final proposesAnActionTheFlightDirectorReads = ProposalCheck.withProgram((
  action,
  program,
  input,
) {
  switch (evaluate(input)) {
    case Refused():
      return false;
    case Evaluated(:final value):
      final JsonObject proposed;
      try {
        proposed = JsonObject.of({
          'action': action.value,
          if (program != null) 'executable': program.toJson(),
          'input': value.toJson(),
        });
      } on JsonFieldException {
        return false;
      }
      return switch (Action.read(proposed)) {
        Action<Object>() => true,
        NotAnAction() => false,
      };
  }
});
