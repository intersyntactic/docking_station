import 'package:checked_json/checked_json.dart'
    show JsonFieldException, JsonObject;

/// A file the operator wrote (the config, the makeup file, a rules table)
/// refused at start. [why] may quote that file, which is the operator's own
/// text and never text a sender sent, so it goes back to the operator whole.
final class RefusalOfOperatorFile implements Exception {
  const RefusalOfOperatorFile(this.why);

  final String why;

  @override
  String toString() => why;
}

/// [text], an operator's file, as a JSON object. Throws a
/// [RefusalOfOperatorFile] for text that isn't one or names a key twice.
JsonObject operatorFileAsObject(String text) {
  try {
    return JsonObject.decode(text);
    // refusal-ok: the text decoded is the operator's own file, never sent text.
  } on FormatException catch (e) {
    throw RefusalOfOperatorFile(e.message);
  }
}

/// [read] of an operator's file, throwing only a [RefusalOfOperatorFile]:
/// checked_json's refusal of a field, or any other [FormatException], such as
/// flight_rules' naming a given tool, becomes one with its message, so the
/// operator learns which part to mend. Its caller names the file.
T readingOperatorFile<T>(T Function() read) {
  try {
    return read();
  } on JsonFieldException catch (e) {
    throw RefusalOfOperatorFile(e.message);
    // refusal-ok: what was read is the operator's own file, never sent text.
  } on FormatException catch (e) {
    throw RefusalOfOperatorFile(e.message);
  }
}
