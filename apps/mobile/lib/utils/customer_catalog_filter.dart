class CustomerCatalogFilter {
  static List<Map<String, dynamic>> activePromotions(
    List<Map<String, dynamic>> promotions, {
    DateTime? now,
  }) {
    final instant = (now ?? DateTime.now()).toUtc();
    return promotions.where((row) {
      if (row['status'] != 'APPROVED') return false;
      final start = DateTime.tryParse(row['starts_at']?.toString() ?? '');
      final end = DateTime.tryParse(row['ends_at']?.toString() ?? '');
      if (start == null || end == null) return false;
      if (start.toUtc().isAfter(instant) || end.toUtc().isBefore(instant)) {
        return false;
      }
      if (row['restaurant_status'] != null &&
          row['restaurant_status'] != 'ACTIVE') return false;
      if (row['restaurant_deleted_at'] != null) return false;
      return true;
    }).toList(growable: false);
  }

  static List<Map<String, dynamic>> visibleRestaurants({
    required List<Map<String, dynamic>> restaurants,
    required List<Map<String, dynamic>> categories,
    required String selectedCity,
    required String? selectedCategoryName,
    required bool openOnly,
    required String query,
    required String sortMode,
  }) {
    final normalizedQuery = query.trim().toLowerCase();
    final rows = restaurants.where((restaurant) {
      final city = restaurant['city_name']?.toString().trim();
      if ((city == null || city.isEmpty ? 'دمشق' : city) != selectedCity) {
        return false;
      }
      if (openOnly && restaurant['is_open_now'] != true) return false;
      if (selectedCategoryName != null) {
        final restaurantId = restaurant['id']?.toString();
        final matches = categories.any((category) =>
            category['restaurant_id']?.toString() == restaurantId &&
            category['name_ar']?.toString() == selectedCategoryName);
        if (!matches) return false;
      }
      if (normalizedQuery.isEmpty) return true;
      final fields = [
        restaurant['name_ar'],
        restaurant['description_ar'],
        restaurant['address_text'],
      ];
      return fields.any(
        (value) => (value?.toString().toLowerCase() ?? '').contains(normalizedQuery),
      );
    }).toList();
    rows.sort((a, b) {
      switch (sortMode) {
        case 'delivery_fee':
          final aFee = a['delivery_fee_paid_by'] == 'RESTAURANT'
              ? 0.0
              : double.tryParse(a['delivery_fee']?.toString() ?? '') ?? 0;
          final bFee = b['delivery_fee_paid_by'] == 'RESTAURANT'
              ? 0.0
              : double.tryParse(b['delivery_fee']?.toString() ?? '') ?? 0;
          return aFee.compareTo(bFee);
        case 'minimum_order':
          final aMinimum = double.tryParse(a['min_order_amount']?.toString() ?? '') ?? 0;
          final bMinimum = double.tryParse(b['min_order_amount']?.toString() ?? '') ?? 0;
          return aMinimum.compareTo(bMinimum);
        default:
          return 0;
      }
    });
    return rows;
  }
}
