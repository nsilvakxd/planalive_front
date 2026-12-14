import 'dart:async';
import 'dart:convert';
import 'draft_storage.dart';

class EditorBackup {
  EditorBackup(int userId, String email, Object? planId)
    : key =
          'planalive.draft.v1.$userId.${email.toLowerCase()}.${planId ?? "new"}';
  final String key;
  Timer? _timer;
  void Function()? _unwatch;
  String? _last;
  bool failed = false;

  Map<String, dynamic>? read() {
    try {
      final raw = readDraft(key);
      if (raw == null) return null;
      final entry = jsonDecode(raw) as Map;
      if (DateTime.now().millisecondsSinceEpoch >= entry['expires']) {
        clear();
        return null;
      }
      return entry['data'] as Map<String, dynamic>;
    } catch (_) {
      failed = true;
      return null;
    }
  }

  void start(String? Function() snapshot, void Function() warn) {
    void flush() {
      try {
        final data = snapshot();
        if (data == _last) return;
        if (data == null) {
          removeDraft(key);
        } else {
          final expiry =
              DateTime.now()
                  .add(const Duration(hours: 24))
                  .millisecondsSinceEpoch;
          writeDraft(key, '{"expires":$expiry,"data":$data}');
        }
        _last = data;
      } catch (_) {
        if (!failed) warn();
        failed = true;
      }
    }

    _timer = Timer.periodic(const Duration(seconds: 2), (_) => flush());
    _unwatch = watchExit(flush);
  }

  void stop() {
    _timer?.cancel();
    _unwatch?.call();
  }

  void clear() {
    try {
      removeDraft(key);
      _last = null;
    } catch (_) {
      failed = true;
    }
  }
}
