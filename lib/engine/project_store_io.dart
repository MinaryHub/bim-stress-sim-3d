import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// Persistent local project workspace & auto-save store (Desktop & Android).
class ProjectWorkspaceStore {
  static const MethodChannel _channel = MethodChannel(
    'com.bimstress.bim_stress_sim/updater',
  );

  static Future<Directory> _dataDirectory() async {
    if (Platform.isAndroid) {
      try {
        final nativeDir = await _channel.invokeMethod<String>('getAppDataDir');
        if (nativeDir != null && nativeDir.isNotEmpty) {
          final dir = Directory(nativeDir);
          if (!await dir.exists()) await dir.create(recursive: true);
          return dir;
        }
      } catch (_) {
        // Fallback below
      }
    }
    final home =
        Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
    final base = (home != null && home.isNotEmpty)
        ? '$home${Platform.pathSeparator}.bim_stress_sim'
        : '${Directory.systemTemp.path}${Platform.pathSeparator}bim_stress_sim_data';
    final dir = Directory(base);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  static Future<bool> saveWorkspace(Map<String, dynamic> payload) async {
    try {
      final dir = await _dataDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}workspace_v4.json');
      await file.writeAsString(jsonEncode(payload));
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, dynamic>?> loadWorkspace() async {
    try {
      final dir = await _dataDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}workspace_v4.json');
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return null;
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}

/// Generic bounded Undo / Redo state history stack for structural models.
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
    if (_undo.length > maxDepth) {
      _undo.removeAt(0);
    }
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
