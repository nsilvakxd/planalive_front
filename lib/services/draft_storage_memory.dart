final _store = <String, String>{};
String? readDraft(String key) => _store[key];
void writeDraft(String key, String value) {
  _store[key] = value;
}

void removeDraft(String key) {
  _store.remove(key);
}

void Function() watchExit(void Function() flush) => () {};
