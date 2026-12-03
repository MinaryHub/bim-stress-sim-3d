/// Web fallback stub for ProjectWorkspaceStore & UndoRedoStack.
class ProjectWorkspaceStore {
  static Map<String, dynamic>? _memoryCache;

  static Future<bool> saveWorkspace(Map<String, dynamic> payload) async {
    _memoryCache = Map<String, dynamic>.from(payload);
    return true;
  }

  static Future<Map<String, dynamic>?> loadWorkspace() async => _memoryCache;
}

class UndoRedoStack<T> {
  final int maxDepth;
  final List<T> _undo = [];
  final List<T> _redo = [];

  UndoRedoStack({this.maxDepth = 40});

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int get undoCount => _undo.length;
  int get redoCount => _redo.length;

  void record(T previousState) {
    _undo.add(previousState);
    if (_undo.length > maxDepth) _undo.removeAt(0);
    _redo.clear();
  }

  T? undo(T currentState) {
    if (_undo.isEmpty) return null;
    _redo.add(currentState);
    return _undo.removeLast();
  }

  T? redo(T currentState) {
    if (_redo.isEmpty) return null;
    _undo.add(currentState);
    return _redo.removeLast();
  }

  void clear() {
    _undo.clear();
    _redo.clear();
  }
}
