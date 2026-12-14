import 'dart:js_interop';
import 'package:web/web.dart' as web;

String? readDraft(String key) => web.window.localStorage.getItem(key);
void writeDraft(String key, String value) =>
    web.window.localStorage.setItem(key, value);
void removeDraft(String key) => web.window.localStorage.removeItem(key);
void Function() watchExit(void Function() flush) {
  final listener = ((web.Event event) => flush()).toJS;
  web.window.addEventListener('pagehide', listener);
  return () => web.window.removeEventListener('pagehide', listener);
}
