/// 简单的内存 LRU 缓存，带 TTL。
class LruCache<K, V> {
  final int capacity;
  final Duration ttl;
  final _store = <K, _Entry<V>>{};

  LruCache({required this.capacity, required this.ttl});

  V? get(K key) {
    final e = _store.remove(key);
    if (e == null) return null;
    if (DateTime.now().difference(e.time) > ttl) {
      return null; // 过期
    }
    _store[key] = e; // 移动到末尾（最近使用）
    return e.value;
  }

  void set(K key, V value) {
    if (_store.containsKey(key)) {
      _store.remove(key);
    }
    _store[key] = _Entry(value, DateTime.now());
    while (_store.length > capacity) {
      _store.remove(_store.keys.first); // 淘汰最久未使用
    }
  }

  void remove(K key) => _store.remove(key);

  void clear() => _store.clear();

  bool containsKey(K key) => _store.containsKey(key);
}

class _Entry<V> {
  final V value;
  final DateTime time;
  _Entry(this.value, this.time);
}
