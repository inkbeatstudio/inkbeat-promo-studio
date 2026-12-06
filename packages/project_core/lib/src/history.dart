class History<T> {
  History(T initial, {this.limit = 200}) : _current = initial;

  final int limit;
  final List<T> _undo = <T>[];
  final List<T> _redo = <T>[];
  T _current;
  String? _group;

  T get current => _current;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int get undoDepth => _undo.length;

  void push(T next, {String? group}) {
    if (identical(next, _current)) return;
    if (group != null && group == _group && _undo.isNotEmpty) {
      _current = next;
      _redo.clear();
      return;
    }
    _undo.add(_current);
    if (_undo.length > limit) _undo.removeAt(0);
    _redo.clear();
    _current = next;
    _group = group;
  }

  void endGroup() => _group = null;

  void replaceCurrent(T value) => _current = value;

  T? undo() {
    if (_undo.isEmpty) return null;
    _redo.add(_current);
    _current = _undo.removeLast();
    _group = null;
    return _current;
  }

  T? redo() {
    if (_redo.isEmpty) return null;
    _undo.add(_current);
    _current = _redo.removeLast();
    _group = null;
    return _current;
  }

  void reset(T value) {
    _undo.clear();
    _redo.clear();
    _current = value;
    _group = null;
  }
}
