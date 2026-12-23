/// The typed values collected by a [Form], keyed by each field's `key`.
///
/// ```dart
/// final values = FormValues({'name': 'Ada', 'age': 36});
/// final age = values.get<int>('age'); // 36
/// ```
final class FormValues {
  /// Values keyed by field key. A [Form] makes its own; this is for tests.
  const FormValues(this._map);
  final Map<String, Object?> _map;

  /// The value for [key] cast to [T], or `null` when [key] is absent or unset.
  ///
  /// In [Form.values] a hidden field is absent, so it gives `null`; callbacks
  /// such as `hidden`, `titleFor` and `optionsFor` receive all keyed fields. A
  /// value of another type throws a `TypeError`, for example `get<int>` on a
  /// text field.
  T? get<T>(String key) => _map[key] as T?;

  /// Whether [key] is present. A visible, keyed field is present in
  /// [Form.values] even when its value is `''` or `null`.
  bool has(String key) => _map.containsKey(key);

  /// An unmodifiable copy of the underlying map.
  Map<String, Object?> toMap() => Map<String, Object?>.unmodifiable(_map);

  /// An empty value set.
  static const FormValues empty = FormValues({});
}

/// A selectable option: a display [label] and its typed [value].
final class Option<T> {
  /// An option that shows [label] and gives [value] when chosen.
  const Option(this.label, this.value);

  /// The text the user sees.
  final String label;

  /// The value the form returns when this option is chosen.
  final T value;
}
