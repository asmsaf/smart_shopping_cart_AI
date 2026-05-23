// categories_plu_cache.dart
class CategoriesCache {
  static final CategoriesCache _instance = CategoriesCache._internal();
  factory CategoriesCache() => _instance;
  CategoriesCache._internal();

  List<Map<String, dynamic>>? cachedCategories;

  void invalidate() {
    cachedCategories = null;
  }
}