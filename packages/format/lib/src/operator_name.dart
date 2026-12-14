/// The name of whoever operates the docking station's machine. It imports
/// nothing, so trajectory_followers.dart can read an operator's close
/// without reaching what decodes what people said.
library;

/// The name of a person who operates the docking station's machine, as a
/// user name is written: a lowercase letter or `_`, then up to 31 lowercase
/// letters, digits, `_` and `-`.
final class OperatorName {
  const OperatorName._(this.value);

  final String value;

  static final _name = RegExp(r'^[a-z_][a-z0-9_-]{0,31}$');

  /// [s] as an operator's name; null unless it is one.
  static OperatorName? parse(String s) =>
      _name.hasMatch(s) ? OperatorName._(s) : null;

  @override
  bool operator ==(Object other) =>
      other is OperatorName && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}
