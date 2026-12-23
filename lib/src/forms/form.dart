import 'dart:math' as math;

import '../bubbles/style.dart';
import '../cmd.dart';
import '../layout.dart';
import '../model.dart';
import '../msg.dart';
import '../program.dart';
import '../view.dart';
import 'field.dart';
import 'form_styles.dart';
import 'values.dart';

/// A page of [FormField]s within a [Form].
///
/// ```dart
/// Group([
///   Field.input(key: 'name', title: 'Name'),
/// ], title: 'About you')
/// ```
final class Group {
  /// A page with the [fields] below each other.
  Group(this.fields, {this.title, this.hidden})
      : minColumnWidth = 24,
        _rows = const [];

  /// A page with the fields of each row side by side, in equal columns:
  ///
  /// ```dart
  /// Group.rows([
  ///   [Field.input(key: 'name', title: 'Name')],
  ///   [
  ///     Field.date(key: 'day', title: 'Day'),
  ///     Field.time(key: 'start', title: 'Start'),
  ///   ],
  /// ])
  /// ```
  ///
  /// Tab goes through each row from left to right. Hidden fields leave their
  /// space to the others in the row. A row whose columns would be narrower
  /// than [minColumnWidth] cells (default 24) is drawn below each other, as is
  /// every row until the form knows its width (see [Form]) and in plain mode.
  Group.rows(
    List<List<FormField>> rows, {
    this.title,
    this.hidden,
    this.minColumnWidth = 24,
  })  : fields = [for (final row in rows) ...row],
        _rows = [for (final row in rows) row.length];

  Group._(
      this.fields, this.title, this.hidden, this.minColumnWidth, this._rows);

  /// The fields of this page, in order.
  final List<FormField> fields;

  /// The heading of the page, or null for none.
  final String? title;

  /// Hides this page while it returns true for the values of the form, or null
  /// for a page that always shows. A hidden page is skipped, and its fields
  /// are omitted from [Form.values].
  final bool Function(FormValues)? hidden;

  /// The narrowest column of [Group.rows], in cells.
  final int minColumnWidth;

  /// The number of fields in each row. Fields after them have their own row.
  final List<int> _rows;

  Group _withFields(List<FormField> fields) =>
      Group._(fields, title, hidden, minColumnWidth, _rows);

  /// The fields that [isShown] allows, as rows of positions in [fields].
  List<List<int>> _shownRows(bool Function(FormField) isShown) {
    final rows = <List<int>>[];
    var start = 0;
    for (var r = 0; start < fields.length; r++) {
      final end =
          math.min(fields.length, start + (r < _rows.length ? _rows[r] : 1));
      final row = [
        for (var i = start; i < end; i++)
          if (isShown(fields[i])) i,
      ];
      if (row.isNotEmpty) rows.add(row);
      start = end;
    }
    return rows;
  }
}

/// Where the [AsyncCheck] of a field is, for [value]. The state of an older
/// value does not count (see [Form._checkOf]).
final class _Check {
  const _Check(this.token, this.value, this.status);

  /// Names one run, so that the messages of an older one are ignored.
  final Object token;
  final Object? value;
  final _CheckStatus status;

  bool get isPending =>
      status == _CheckStatus.due || status == _CheckStatus.running;
}

enum _CheckStatus { due, running, passed, failed }

/// The value has not changed for [AsyncCheck.debounce].
final class _CheckDueMsg extends Msg {
  _CheckDueMsg(this.token);
  final Object token;
}

final class _CheckDoneMsg extends Msg {
  _CheckDoneMsg(this.token, this.error);
  final Object token;
  final String? error;
}

/// The columns between two fields in a row.
const _columnGap = 2;

/// An immutable form: pages ([Group]s) of [FormField]s made with [Field].
///
/// ```dart
/// final form = Form([
///   Group([
///     Field.input(key: 'name', title: 'Name'),
///     Field.confirm(key: 'news', title: 'Subscribe?'),
///   ]),
/// ]);
/// final values = await form.run();
/// final name = values?.get<String>('name');
/// ```
///
/// [run] shows it on its own. To use it as a part of a larger model, give it
/// every message, not only keys: it takes its size from [WindowSizeMsg], and an
/// [AsyncCheck] or a file field answers with messages of its own. Run the
/// commands that [init] and [update] return. The form does not end your
/// program: look at [submitted] and [cancelled].
///
/// Until it gets a size, each field is drawn as wide as it needs, and its text
/// is not cut or wrapped. With a size, it wraps and cuts to the width, and a
/// page taller than the height scrolls so that the active field stays visible.
/// When the form is only a part of the screen, send it a [WindowSizeMsg] with
/// the size of that part.
///
/// The [View] has the text cursor of the active field, relative to the form's
/// top left corner: move it when you draw the form somewhere else.
final class Form extends Model implements OutcomeModel<FormValues> {
  /// A form with the pages [groups].
  ///
  /// [validate] is for rules between fields. It gets the [values] and returns
  /// error messages by field key, where null means no error:
  ///
  /// ```dart
  /// Form(
  ///   [
  ///     Group([
  ///       Field.date(key: 'departure', title: 'Departure'),
  ///       Field.date(key: 'return', title: 'Return', optional: true),
  ///     ]),
  ///   ],
  ///   validate: (v) {
  ///     final departure = v.get<CalendarDate>('departure')!;
  ///     final back = v.get<CalendarDate>('return');
  ///     return {
  ///       'return': back != null && back.compareTo(departure) < 0
  ///           ? 'Must be on or after the departure.'
  ///           : null,
  ///     };
  ///   },
  /// )
  /// ```
  ///
  /// It runs when the user leaves a page, for the fields of that page, and on
  /// submit, for all fields. By then each of those fields has passed its own
  /// `validate`; the form waits for an [AsyncCheck] only when these rules hold
  /// too. Fields on other pages can still be empty, and hidden fields have no
  /// value. It can run often, so it must be quick.
  ///
  /// The form shows every error it returns for those fields and goes to the
  /// first one, in plain mode by asking that field again. Any changed value
  /// clears these errors until the rules run again, because the form cannot
  /// know which fields a rule reads. An error for a hidden field is ignored,
  /// and one for a field on another page shows when the user leaves that page
  /// or submits.
  ///
  /// A key that no field has throws an [ArgumentError], so that a typing
  /// mistake cannot turn a rule off. Exceptions of [validate] are not caught.
  ///
  /// Throws [ArgumentError] when a page is empty, there is no page, or two
  /// fields have the same key.
  factory Form(
    List<Group> groups, {
    FormStyles styles = FormStyles.defaults,
    Map<String, String?> Function(FormValues values)? validate,
  }) {
    final keys = <String>{};
    if (groups.isEmpty) {
      throw ArgumentError('a Form needs at least one group');
    }
    for (final g in groups) {
      if (g.fields.isEmpty) {
        throw ArgumentError('a Form group needs at least one field');
      }
      for (final f in g.fields) {
        final k = f.key;
        if (k != null && !keys.add(k)) {
          throw ArgumentError('duplicate field key: $k');
        }
      }
    }
    return Form._(groups, styles, validate, 0, 0, false, false, const {},
            const {}, false, 0, 0)
        ._recompute()
        ._normalizeFocus();
  }

  Form._(
      this.groups,
      this.styles,
      this._validate,
      this.groupIndex,
      this.fieldIndex,
      this.submitted,
      this.cancelled,
      this._checks,
      this._ruleErrors,
      this._isWaiting,
      this._width,
      this._height);

  /// The pages, in order.
  final List<Group> groups;

  /// The colours of the form. Defaults to [FormStyles.defaults].
  final FormStyles styles;

  final Map<String, String?> Function(FormValues)? _validate;

  /// The index of the page with the focus, from 0.
  final int groupIndex;

  /// The index of the field with the focus, from 0, within its page.
  final int fieldIndex;

  /// Whether the user submitted the form, and every field passed its checks.
  final bool submitted;

  /// Whether the user cancelled with Esc or ctrl+c. Then [outcome] and [run]
  /// return null.
  final bool cancelled;

  /// The async checks by field key.
  final Map<String, _Check> _checks;

  /// The errors of [_validate] that the fields show, by field key.
  final Map<String, String> _ruleErrors;

  /// Whether the user asked to leave the page, and checks hold that up.
  final bool _isWaiting;

  /// The size in cells, or 0 when it is not known.
  final int _width, _height;

  Form _copy({
    List<Group>? groups,
    FormStyles? styles,
    int? groupIndex,
    int? fieldIndex,
    bool? submitted,
    bool? cancelled,
    Map<String, _Check>? checks,
    Map<String, String>? ruleErrors,
    bool? isWaiting,
    int? width,
    int? height,
  }) =>
      Form._(
        groups ?? this.groups,
        styles ?? this.styles,
        _validate,
        groupIndex ?? this.groupIndex,
        fieldIndex ?? this.fieldIndex,
        submitted ?? this.submitted,
        cancelled ?? this.cancelled,
        checks ?? _checks,
        ruleErrors ?? _ruleErrors,
        isWaiting ?? _isWaiting,
        width ?? _width,
        height ?? _height,
      );

  /// This form with other [styles], for example after a change of theme.
  ///
  /// The page, the focus, the answers and the errors stay as they are.
  Form withStyles(FormStyles styles) => _copy(styles: styles);

  /// Whether an [AsyncCheck] is running, or will after its debounce.
  bool get isChecking =>
      _visibleFields([for (var i = 0; i < groups.length; i++) i]).any(
          (at) => _checkOf(groups[at.$1].fields[at.$2])?.isPending ?? false);

  /// The values of every visible, keyed field (hidden fields excluded).
  FormValues get values {
    final rv = _rawValues;
    final out = <String, Object?>{};
    for (final g in groups) {
      if (g.hidden?.call(rv) ?? false) continue;
      for (final f in g.fields) {
        final k = f.key;
        if (k != null && !f.isHidden(rv)) out[k] = f.value;
      }
    }
    return FormValues(out);
  }

  /// Values of every keyed field, including hidden ones. They drive
  /// `hidden()`, `optionsFor()` and `recompute()`. The public [values] leaves
  /// hidden fields out.
  FormValues get _rawValues {
    final raw = <String, Object?>{};
    for (final g in groups) {
      for (final f in g.fields) {
        if (f.key != null) raw[f.key!] = f.value;
      }
    }
    return FormValues(raw);
  }

  /// The [values] once [submitted], or null before that (including when
  /// [cancelled]). Unlike [run], [update] does not emit `quit` on cancel, so
  /// use [run] instead of `Program.runForResult`.
  @override
  FormValues? get outcome => submitted ? values : null;

  @override
  Cmd? init() {
    final cmds = <Cmd?>[];
    for (final g in groups) {
      for (final f in g.fields) {
        cmds.add(f.init());
      }
    }
    return batch(cmds);
  }

  /// Run the form as a one-shot program; returns the values, or `null` if
  /// cancelled. Safe to call from a script.
  ///
  /// In plain mode (see [withPlainMode]) it asks one plain line question per
  /// visible field, in order: group titles are headings, notes are text, and
  /// hidden fields are skipped. Dynamic titles and options follow the answers
  /// so far, and a multi-select takes comma-separated numbers. Dates and times
  /// are typed in the format the question shows, and an [AsyncCheck] is awaited
  /// after its answer. [Group.rows] makes no difference. The values equal what
  /// the terminal form returns for the same answers. The end of input cancels
  /// there; the terminal form goes on when its input stream closes.
  Future<FormValues?> run({List<ProgramOption> options = const []}) async {
    final program = Program(options: options);
    final plain = PlainSession.open(program);
    if (plain != null) return plain.run(_runPlain);
    final result = await program.run(_FormRunner(this));
    final f = (result as _FormRunner).form;
    return f.submitted ? f.values : null;
  }

  Future<FormValues?> _runPlain(PlainSession io) async {
    var form = this;
    for (var gi = 0; gi < form.groups.length; gi++) {
      if (form.groups[gi].hidden?.call(form._rawValues) ?? false) continue;
      final title = form.groups[gi].title;
      if (title != null && title.isNotEmpty) io.writeln(title);
      for (var fi = 0; fi < form.groups[gi].fields.length; fi++) {
        if (form.groups[gi].hidden?.call(form._rawValues) ?? false) break;
        final values = form._rawValues;
        final field = form.groups[gi].fields[fi];
        if (field.isHidden(values)) continue;
        final answered = await askPlainField(field, io, values);
        if (answered == null) return null;
        form = form._answered(gi, fi, answered);
      }
      if (_validate == null || gi == form.groups.length - 1) continue;
      final settled = await form._settlePlain(io, [gi]);
      if (settled == null) return null;
      form = settled;
    }
    final settled = await form
        ._settlePlain(io, [for (var i = 0; i < form.groups.length; i++) i]);
    return settled?.values;
  }

  /// As in the terminal when the user leaves [pages]: a visible field that
  /// fails validation (one that was hidden when its turn came, or one that
  /// breaks a rule) is asked again. Returns null at the end of input.
  Future<Form?> _settlePlain(PlainSession io, Iterable<int> pages) async {
    var form = this;
    while (true) {
      final values = form._rawValues;
      if (form._firstProblem(pages) ?? form._brokenRules(pages).firstOrNull
          case (final gi, final fi, final error)?) {
        io.writeln('✗ $error');
        final field = form.groups[gi].fields[fi];
        if (!canAskPlain(field)) return null; // Nothing can make it right.
        final answered = await askPlainField(field, io, values);
        if (answered == null) return null;
        form = form._answered(gi, fi, answered);
      } else if (form._unchecked(pages).firstOrNull
          case (final gi, final fi)?) {
        final field = form.groups[gi].fields[fi];
        final (:error, ran: _) = await checkPlainField(field, io, values);
        form = form._withResult(gi, fi, error);
      } else {
        return form;
      }
    }
  }

  /// This form with [field] answered and checked in plain mode.
  Form _answered(int gi, int fi, FormField field) =>
      _replace(gi, fi, field)._withResult(gi, fi, null)._recompute();

  Form _replace(int gi, int fi, FormField field) {
    final fields = [...groups[gi].fields]..[fi] = field;
    return _copy(groups: [...groups]..[gi] = groups[gi]._withFields(fields));
  }

  /// Deliver a non-key message (file-picker loads, ticks) to every field.
  (Form, Cmd?) _broadcast(Msg msg) {
    final cmds = <Cmd?>[];
    FormField edit(FormField field) {
      final (next, cmd) = editField(field, msg, 0);
      cmds.add(cmd);
      return next;
    }

    final next = [
      for (final g in groups)
        g._withFields([for (final f in g.fields) edit(f)]),
    ];
    return (_copy(groups: next), batch(cmds));
  }

  // ── Async checks ──────────────────────────────────────────────────────────

  /// The check of [field], or null when its current value has none yet.
  _Check? _checkOf(FormField field) {
    final check = _checks[field.key];
    return check != null && check.value == field.value ? check : null;
  }

  Form _withCheck(FormField field, _Check? check) => _copy(checks: {
        for (final MapEntry(:key, :value) in _checks.entries)
          if (key != field.key) key: value,
        if (check != null) field.key!: check,
      });

  /// Runs the check of a field now.
  (Form, Cmd?) _startCheck(int gi, int fi) {
    final field = groups[gi].fields[fi];
    final (check, value, token) = (field.asyncCheck!, field.value, Object());
    return (
      _withCheck(field, _Check(token, value, _CheckStatus.running)),
      () async => _CheckDoneMsg(token, (await check.run(value)).error),
    );
  }

  /// After an edit: runs the check once the value stays the same for a while.
  (Form, Cmd?) _scheduleCheck(int gi, int fi) {
    final field = groups[gi].fields[fi];
    final check = field.asyncCheck;
    if (check == null || _checkOf(field) != null) return (this, null);
    if (field.value == null ||
        field.validate() != null ||
        !_visibleFields([gi]).contains((gi, fi))) {
      return (_withCheck(field, null), null);
    }
    final token = Object();
    return (
      _withCheck(field, _Check(token, field.value, _CheckStatus.due)),
      tick(check.debounce, (_) => _CheckDueMsg(token)),
    );
  }

  /// Records [error] as the answer of the check, if the field has one.
  Form _withResult(int gi, int fi, String? error) {
    final field = groups[gi].fields[fi];
    if (field.asyncCheck == null) return this;
    final status = error == null ? _CheckStatus.passed : _CheckStatus.failed;
    return _replace(gi, fi, field.withError(error ?? _ruleErrors[field.key]))
        ._withCheck(field, _Check(Object(), field.value, status));
  }

  /// The field whose current value is being checked by the run [token].
  (int, int)? _locate(Object token) {
    for (final (gi, g) in groups.indexed) {
      for (final (fi, field) in g.fields.indexed) {
        if (identical(_checkOf(field)?.token, token)) return (gi, fi);
      }
    }
    return null;
  }

  (Form, Cmd?) _onCheckDone(_CheckDoneMsg msg) {
    final at = _locate(msg.token);
    if (at == null) return (this, null); // For a value that has changed.
    final (gi, fi) = at;
    final next = _withResult(gi, fi, msg.error);
    if (!_isWaiting) return (next, null);
    final onWaitedPage =
        gi == next.groupIndex || next._nextGroup(next._rawValues) == null;
    if (msg.error != null &&
        onWaitedPage &&
        next._visibleFields([gi]).contains(at)) {
      return (
        next._copy(groupIndex: gi, fieldIndex: fi, isWaiting: false),
        null
      );
    }
    return next._advance();
  }

  /// The visible fields of the visible [pages].
  Iterable<(int, int)> _visibleFields(Iterable<int> pages) sync* {
    final rv = _rawValues;
    for (final gi in pages) {
      if (groups[gi].hidden?.call(rv) ?? false) continue;
      for (final (fi, field) in groups[gi].fields.indexed) {
        if (!field.isHidden(rv)) yield (gi, fi);
      }
    }
  }

  /// The first visible field with a value that is not good, and its error.
  /// With [asyncOnly], looks only at fields with an [AsyncCheck].
  (int, int, String)? _firstProblem(
    Iterable<int> pages, {
    bool asyncOnly = false,
  }) {
    for (final (gi, fi) in _visibleFields(pages)) {
      final field = groups[gi].fields[fi];
      if (asyncOnly && field.asyncCheck == null) continue;
      final hasFailed = _checkOf(field)?.status == _CheckStatus.failed;
      final error = field.validate() ?? (hasFailed ? field.error : null);
      if (error != null) return (gi, fi, error);
    }
    return null;
  }

  /// The visible fields of [pages] that break a rule of the form.
  List<(int, int, String)> _brokenRules(Iterable<int> pages) {
    final errors = _validate?.call(values) ?? const {};
    for (final key in errors.keys) {
      if (!groups.any((g) => g.fields.any((field) => field.key == key))) {
        throw ArgumentError.value(key, 'validate', 'no field has this key');
      }
    }
    return [
      for (final (gi, fi) in _visibleFields(pages))
        if (errors[groups[gi].fields[fi].key] case final error?)
          (gi, fi, error),
    ];
  }

  Form _clearRuleErrors() {
    if (_ruleErrors.isEmpty) return this;
    // An async check can have put its own error there since.
    bool isRule(FormField field) =>
        field.error != null &&
        field.error == _ruleErrors[field.key] &&
        _checkOf(field)?.status != _CheckStatus.failed;
    return _copy(ruleErrors: const {}, groups: [
      for (final g in groups)
        g._withFields([
          for (final field in g.fields)
            isRule(field) ? field.withError(null) : field,
        ]),
    ]);
  }

  /// The visible fields whose check has not passed.
  Iterable<(int, int)> _unchecked(Iterable<int> pages) =>
      _visibleFields(pages).where((at) {
        final field = groups[at.$1].fields[at.$2];
        return field.asyncCheck != null &&
            field.value != null &&
            _checkOf(field)?.status != _CheckStatus.passed;
      });

  /// What keeps the user on this page, or null when nothing does: goes to the
  /// first problem on [pages], or starts the missing checks and waits.
  (Form, Cmd?)? _holdUp(Iterable<int> pages, {bool asyncOnly = false}) {
    final problem = _firstProblem(pages, asyncOnly: asyncOnly);
    final broken =
        problem == null ? _brokenRules(pages) : <(int, int, String)>[];
    if (problem ?? broken.firstOrNull case (final gi, final fi, _)?) {
      var form = _copy(
        groupIndex: gi,
        fieldIndex: fi,
        isWaiting: false,
        ruleErrors: {
          for (final (gi, fi, error) in broken)
            groups[gi].fields[fi].key!: error,
        },
      );
      for (final (gi, fi, error) in [if (problem != null) problem, ...broken]) {
        form =
            form._replace(gi, fi, form.groups[gi].fields[fi].withError(error));
      }
      return (form, null);
    }
    final open = _unchecked(pages).toList();
    if (open.isEmpty) return null;
    var form = _copy(isWaiting: true);
    final cmds = <Cmd?>[];
    for (final (gi, fi) in open) {
      if (_checkOf(groups[gi].fields[fi])?.status == _CheckStatus.running) {
        continue;
      }
      final (next, cmd) = form._startCheck(gi, fi);
      form = next;
      cmds.add(cmd);
    }
    return (form, batch(cmds));
  }

  // Focus targets in a group, given current values.
  List<int> _focusable(Group g, FormValues v) => [
        for (var i = 0; i < g.fields.length; i++)
          if (g.fields[i].acceptsInput && !g.fields[i].isHidden(v)) i,
      ];

  List<int> _visibleGroups(FormValues values) => [
        for (var i = 0; i < groups.length; i++)
          if (!(groups[i].hidden?.call(values) ?? false)) i
      ];

  int? _firstFocusable(int gi, FormValues values) {
    final t = _focusable(groups[gi], values);
    return t.isEmpty ? null : t.first;
  }

  int? _lastFocusable(int gi, FormValues values) {
    final t = _focusable(groups[gi], values);
    return t.isEmpty ? null : t.last;
  }

  Form _setActiveError(String? error) => _replace(groupIndex, fieldIndex,
      groups[groupIndex].fields[fieldIndex].withError(error));

  // Refresh dynamic options/selection against the current raw values. Groups
  // whose fields are unchanged are kept as-is, so a static form still observes
  // mutations of the caller-owned field lists. Later fields see selections
  // normalized from earlier fields in declaration order.
  Form _recompute() {
    final rv = Map<String, Object?>.of(_rawValues.toMap());
    var changed = false;
    Map<String, _Check>? checks;
    final next = <Group>[];
    for (final g in groups) {
      List<FormField>? updatedFields;
      for (var i = 0; i < g.fields.length; i++) {
        final field = (updatedFields ?? g.fields)[i];
        final updated = field.recompute(FormValues(rv));
        if (!identical(updated, field)) {
          updatedFields ??= List<FormField>.of(g.fields);
          updatedFields[i] = updated;
        }
        final key = updated.key;
        if (key != null) {
          rv[key] = updated.value;
          if (_checks[key] case final check?
              when check.value != updated.value) {
            (checks ??= Map<String, _Check>.of(_checks)).remove(key);
          }
        }
      }
      if (updatedFields == null) {
        next.add(g);
      } else {
        changed = true;
        next.add(g._withFields(updatedFields));
      }
    }
    return changed || checks != null
        ? _copy(groups: next, checks: checks)
        : this;
  }

  Form _normalizeFocus() {
    final values = _rawValues;
    final active = groups[groupIndex].fields[fieldIndex];
    final groupVisible = !(groups[groupIndex].hidden?.call(values) ?? false);
    if (groupVisible && active.acceptsInput && !active.isHidden(values)) {
      return this;
    }

    final visible = _visibleGroups(values);
    if (groupVisible) {
      final sameGroup =
          _focusable(groups[groupIndex], values).where((i) => i > fieldIndex);
      if (sameGroup.isNotEmpty) return _copy(fieldIndex: sameGroup.first);
    }
    for (final gi in visible.where((i) => i > groupIndex)) {
      final field = _firstFocusable(gi, values);
      if (field != null) return _copy(groupIndex: gi, fieldIndex: field);
    }
    for (final gi in visible.where((i) => i < groupIndex).toList().reversed) {
      final field = _lastFocusable(gi, values);
      if (field != null) return _copy(groupIndex: gi, fieldIndex: field);
    }
    if (groupVisible) {
      final remaining = _focusable(groups[groupIndex], values);
      if (remaining.isNotEmpty) return _copy(fieldIndex: remaining.last);
    }
    return this;
  }

  (Form, Cmd?) _advance() {
    var current = _normalizeFocus()._copy(isWaiting: false);
    final (gi, fi) = (current.groupIndex, current.fieldIndex);
    final active = current.groups[gi].fields[fi];
    final values = current._rawValues;
    final groupVisible = !(current.groups[gi].hidden?.call(values) ?? false);
    Cmd? cmd;
    if (groupVisible && active.acceptsInput && !active.isHidden(values)) {
      final err = active.validate();
      if (err != null) return (current._setActiveError(err), null);
      final check = current._checkOf(active);
      if (check?.status != _CheckStatus.failed &&
          active.error != null &&
          active.error != _ruleErrors[active.key]) {
        current = current._setActiveError(null);
      }
      // Leaving the field ends the debounce, and a failed check runs again.
      if (active.asyncCheck != null &&
          active.value != null &&
          check?.status != _CheckStatus.passed &&
          check?.status != _CheckStatus.running) {
        (current, cmd) = current._startCheck(gi, fi);
      }
    }

    final (next, nextCmd) = current._leave(groupVisible);
    return (next, batch([cmd, nextCmd]));
  }

  (int, int)? _nextGroup(FormValues values) {
    for (final gi in _visibleGroups(values)) {
      if (gi <= groupIndex) continue;
      final field = _firstFocusable(gi, values);
      if (field != null) return (gi, field);
    }
    return null;
  }

  /// Goes from the active field to the next one, or submits.
  (Form, Cmd?) _leave(bool groupVisible) {
    final values = _rawValues;
    final sameGroup = groupVisible
        ? _focusable(groups[groupIndex], values).where((i) => i > fieldIndex)
        : const <int>[];
    if (sameGroup.isNotEmpty) {
      return (_copy(fieldIndex: sameGroup.first), null);
    }
    final next = _nextGroup(values);
    final pages = next != null
        ? [groupIndex]
        : [for (var i = 0; i < groups.length; i++) i];
    final fresh = _clearRuleErrors();
    if (fresh._holdUp(pages, asyncOnly: next != null && _validate == null)
        case final held?) {
      return held;
    }
    return next != null
        ? (fresh._copy(groupIndex: next.$1, fieldIndex: next.$2), null)
        : (fresh._copy(submitted: true, checks: const {}), null);
  }

  (Form, Cmd?) _back() {
    final values = _rawValues;
    final targets = _focusable(groups[groupIndex], values);
    final pos = targets.indexOf(fieldIndex);
    if (pos > 0) return (_copy(fieldIndex: targets[pos - 1]), null);
    // before the first field of this group → previous visible group's last field
    final vg = _visibleGroups(values);
    final gp = vg.indexOf(groupIndex);
    for (var j = gp - 1; j >= 0; j--) {
      final lf = _lastFocusable(vg[j], values);
      if (lf != null) return (_copy(groupIndex: vg[j], fieldIndex: lf), null);
    }
    return (this, null); // no-op at the very first field
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case _CheckDueMsg(:final token):
        final at = _locate(token);
        if (at == null) return (this, null);
        if (!_visibleFields([at.$1]).contains(at)) {
          return (_withCheck(groups[at.$1].fields[at.$2], null), null);
        }
        return _startCheck(at.$1, at.$2);
      case _CheckDoneMsg():
        return _onCheckDone(msg);
      case WindowSizeMsg(:final width, :final height):
        return _copy(width: math.max(0, width), height: math.max(0, height))
            ._broadcast(msg);
      case KeyReleaseMsg():
        return (this, null);
      // Pastes are input: they go to the active field only, like keys.
      case KeyMsg() || PasteMsg():
        break;
      default:
        return _broadcast(msg);
    }
    final current = _normalizeFocus()._copy(isWaiting: false);
    final active =
        current.groups[current.groupIndex].fields[current.fieldIndex];
    final values = current._rawValues;
    final canEdit =
        !(current.groups[current.groupIndex].hidden?.call(values) ?? false) &&
            active.acceptsInput &&
            !active.isHidden(values);
    var isChoice = false;
    if (msg is KeyMsg) {
      switch (msg.key) {
        case 'esc':
        case 'ctrl+c':
          return (current._copy(cancelled: true, checks: const {}), null);
        case 'ctrl+d':
        case 'tab':
          return _advance();
        case 'shift+tab':
          return current._back();
        case 'enter':
          final enter = canEdit ? enterKeyOf(active) : EnterKey.submit;
          if (enter == EnterKey.submit) return _advance();
          isChoice = enter == EnterKey.choose;
      }
    }
    // delegate to the active field's editor, then recompute dynamics
    if (!canEdit) return (current, null);
    final (gi, fi) = (current.groupIndex, current.fieldIndex);
    final (edited, cmd) = editField(active, msg, current._activeWidth(values));
    final next =
        current._replace(gi, fi, edited)._recompute()._normalizeFocus();
    final (checked, checkCmd) =
        _sameValue(next.groups[gi].fields[fi].value, active.value)
            ? (next, null)
            : next._clearRuleErrors()._scheduleCheck(gi, fi);
    // The choice can have hidden the field and moved the focus already.
    if (!isChoice || (next.groupIndex, next.fieldIndex) != (gi, fi)) {
      return (checked, batch([cmd, checkCmd]));
    }
    final (gone, goCmd) = checked._advance();
    return (gone, batch([cmd, checkCmd, goCmd]));
  }

  /// A multi-select makes a new list each time.
  static bool _sameValue(Object? a, Object? b) => a is List && b is List
      ? a.length == b.length && a.indexed.every((e) => e.$2 == b[e.$1])
      : a == b;

  // ── View ──────────────────────────────────────────────────────────────────

  /// The column of each field of [row], or null to draw them below each other.
  List<({int start, int size})>? _columns(Group g, List<int> row) {
    final room = _width - _columnGap * (row.length - 1);
    if (row.length < 2 || room ~/ row.length < math.max(1, g.minColumnWidth)) {
      return null;
    }
    return splitCells(_width, [for (final _ in row) const LayoutSize.fill()],
        gap: _columnGap);
  }

  /// The width the active field is drawn in, or 0 when it is not known.
  int _activeWidth(FormValues values) {
    final g = groups[groupIndex];
    for (final row in g._shownRows((f) => !f.isHidden(values))) {
      final at = row.indexOf(fieldIndex);
      if (at >= 0) return _columns(g, row)?[at].size ?? _width;
    }
    return _width;
  }

  /// Draws the fields of [g], and says where the active one is.
  (List<String>, FieldDrawing?, {int top, int left}) _drawFields(
      Group g, bool isActiveGroup, FormValues values) {
    final lines = <String>[];
    FieldDrawing? active;
    var (top, left) = (0, 0);
    FieldDrawing draw(int i, int width, int start) {
      final field = g.fields[i];
      final isActive = isActiveGroup && i == fieldIndex;
      final drawing = drawField(field, isActive, styles, values,
          width: width, checking: _checkOf(field)?.isPending ?? false);
      if (isActive) {
        active = drawing;
        (top, left) = (lines.length, start);
      }
      return drawing;
    }

    for (final row in g._shownRows((f) => !f.isHidden(values))) {
      final columns = _columns(g, row);
      if (columns == null) {
        for (final i in row) {
          lines.addAll(draw(i, _width, 0).lines);
        }
        continue;
      }
      final cells = [
        for (final (n, i) in row.indexed)
          draw(i, columns[n].size, columns[n].start).lines,
      ];
      lines.addAll(CellLayout.row(gap: _columnGap, [
        for (final cell in cells) CellLayout((_, __) => cell.join('\n')),
      ])
          .render(_width, cells.map((c) => c.length).reduce(math.max))
          .split('\n'));
    }
    return (lines, active, top: top, left: left);
  }

  /// The help line: as many of the [parts] as fit, and at least the first.
  String _help(List<String> parts) {
    var count = parts.length;
    while (count > 1 &&
        _width > 0 &&
        getWidth(parts.take(count).join(' · ')) > _width) {
      count--;
    }
    return _cut(styles.help.render(parts.take(count).join(' · ')));
  }

  String _cut(String text) => _width > 0
      ? [for (final line in text.split('\n')) truncate(line, _width)].join('\n')
      : text;

  @override
  View view() {
    final v = _rawValues;
    final visible = _visibleGroups(v);
    final currentGroupIsVisible = visible.contains(groupIndex);
    final displayGroupIndex = currentGroupIsVisible
        ? groupIndex
        : visible.isEmpty
            ? groupIndex
            : visible.first;
    final g = groups[displayGroupIndex];
    var header = <String>[];
    if (visible.length > 1) {
      final pos = visible.indexOf(displayGroupIndex) + 1;
      header = _cut(styles.pageIndicator
              .render('${g.title ?? 'Step'}  $pos/${visible.length}'))
          .split('\n');
    } else if (visible.isNotEmpty && g.title != null) {
      header = _cut(styles.activeTitle.render(g.title!)).split('\n');
    }
    final (lines, active, :top, :left) = visible.contains(displayGroupIndex)
        ? _drawFields(g, displayGroupIndex == groupIndex, v)
        : (const <String>[], null, top: 0, left: 0);
    final help = _isWaiting
        ? ['checking…', 'esc cancel']
        : [
            'tab next',
            'shift+tab back',
            (active == null
                    ? EnterKey.submit
                    : enterKeyOf(groups[groupIndex].fields[fieldIndex]))
                .help,
            'esc cancel',
            if (active?.keyHint case final hint?) hint,
          ];
    var footer = _help(help).split('\n');

    var body = lines;
    var offset = 0;
    if (_height > 0 && header.length + lines.length + footer.length > _height) {
      // Give up the help and then the page title before the active field.
      final needed = lines.isEmpty
          ? 0
          : math.max(1, math.min(active?.lines.length ?? 0, 5));
      int room() => _height - header.length - footer.length;
      final hasHelp = room() >= needed;
      if (!hasHelp) footer = const [];
      if (room() < needed) header = const [];
      final rows = math.max(1, room());
      offset = _scrollOffset(lines.length, rows, top, active);
      final end = math.min(lines.length, offset + rows);
      body = lines.sublist(offset, end);
      if (hasHelp) {
        final more = '${offset > 0 ? '↑' : ''}${end < lines.length ? '↓' : ''}';
        if (more.isNotEmpty) {
          final withMore = _help(['$more more', ...help]).split('\n');
          if (withMore.length <= footer.length) footer = withMore;
        }
      }
      // Say what is wrong, even when the end of a long field is not visible.
      if (active?.errorRow case final row? when top + row >= end) {
        final error = active!.lines[row];
        if (hasHelp) {
          footer = [error];
        } else if (body.length > 1) {
          final isLast = top + active.focusRow == end - 1;
          body[isLast ? 0 : body.length - 1] = error;
        }
      }
    }

    final result = newView([...header, ...body, ...footer].join('\n'));
    if (active?.cursor case final cursor?) {
      result.cursor = Cursor(
        x: left + cursor.x,
        y: header.length + top + cursor.y - offset,
        shape: cursor.shape,
      );
    }
    return result;
  }

  /// The first of [total] lines to show in [rows] rows, so that the active
  /// field at [top] is visible with something above it.
  static int _scrollOffset(int total, int rows, int top, FieldDrawing? active) {
    if (active == null || total <= rows) return 0;
    final bottom = top + active.lines.length;
    final focus = top + active.focusRow;
    var offset = math.max(top - rows ~/ 3, bottom - rows);
    if (offset > top) offset = top; // The field is taller than the rows.
    if (focus >= offset + rows) offset = focus - rows + 1;
    return offset.clamp(0, total - rows);
  }
}

/// Wraps a [Form] so `run()` quits on submit or cancel without the `Form`
/// itself issuing a quit, which keeps it safely embeddable in a larger model.
final class _FormRunner extends Model {
  _FormRunner(this.form);
  final Form form;

  @override
  Cmd? init() => form.init();

  @override
  (Model, Cmd?) update(Msg msg) {
    final (m, cmd) = form.update(msg);
    final next = m as Form;
    if (next.submitted || next.cancelled) {
      return (_FormRunner(next), () => QuitMsg());
    }
    return (_FormRunner(next), cmd);
  }

  @override
  View view() => form.view();
}
