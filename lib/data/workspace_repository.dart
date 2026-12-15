import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/workspace.dart';

/// Reads and writes the whole book to the device's own storage.
///
/// One JSON document under one key. There is no server and no sync: nothing in
/// this class opens a socket, and the app as a whole makes no network calls -
/// a test enforces that.
class WorkspaceRepository {
  WorkspaceRepository(SharedPreferences prefs) : _prefs = prefs;

  /// For a device that would not hand over its storage at all. The app still
  /// runs and still adds up; it just cannot keep anything, and says so.
  WorkspaceRepository.unavailable() : _prefs = null;

  /// Versioned so a future format change can migrate instead of guessing.
  static const String storageKey = 'vatimesheet.workspace.v1';

  final SharedPreferences? _prefs;

  bool get isPersistent => _prefs != null;

  /// Opens the stored book. A missing, empty or damaged document comes back as
  /// an empty book rather than an error.
  ///
  /// Catches everything, not just [FormatException]: this runs while the app
  /// is starting, and a document written by a newer version - or truncated by
  /// a device that filled up - must not stop the app from opening, because
  /// there is nothing the person could do about it if it did.
  Workspace load() {
    final raw = _prefs?.getString(storageKey);
    if (raw == null || raw.isEmpty) return Workspace.empty;
    try {
      return Workspace.fromJson(jsonDecode(raw) as Object?);
    } on Object {
      return Workspace.empty;
    }
  }

  /// Writes the book. Returns false when the platform refused to store it, so
  /// the UI can say the last change is not safe instead of pretending it is.
  Future<bool> save(Workspace workspace) async {
    final prefs = _prefs;
    if (prefs == null) return false;
    return prefs.setString(storageKey, jsonEncode(workspace.toJson()));
  }

  Future<bool> clear() async => await _prefs?.remove(storageKey) ?? true;
}
