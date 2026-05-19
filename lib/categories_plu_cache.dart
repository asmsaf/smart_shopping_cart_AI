// categories_plu_cache.dart
class CategoriesPLUCache {
  static final CategoriesPLUCache _instance = CategoriesPLUCache._internal();
  factory CategoriesPLUCache() => _instance;
  CategoriesPLUCache._internal();

  List<Map<String, dynamic>>? cachedCategories;

  void invalidate() {
    cachedCategories = null;
  }
}