import 'package:flutter_test/flutter_test.dart';
import 'package:wasel_mobile/utils/customer_catalog_filter.dart';

void main() {
  group('Customer catalog filtering', () {
    test('filters restaurants by actual category relation, not restaurant text', () {
      final restaurants = [
        {'id': 'r1', 'name_ar': 'مطعم البيتزا', 'city_name': 'دمشق'},
        {'id': 'r2', 'name_ar': 'مطعم البرغر', 'description_ar': 'بيتزا رائعة', 'city_name': 'دمشق'},
      ];
      final categories = [
        {'restaurant_id': 'r1', 'name_ar': 'بيتزا'},
        {'restaurant_id': 'r2', 'name_ar': 'برغر'},
      ];

      final result = CustomerCatalogFilter.visibleRestaurants(
        restaurants: restaurants,
        categories: categories,
        selectedCity: 'دمشق',
        selectedCategoryName: 'بيتزا',
        openOnly: false,
        query: '',
        sortMode: 'recommended',
      );

      expect(result.map((row) => row['id']).toList(), ['r1']);
    });

    test('combines category, city and open filters', () {
      final restaurants = [
        {'id': 'r1', 'city_name': 'دمشق', 'is_open_now': true},
        {'id': 'r2', 'city_name': 'حمص', 'is_open_now': true},
        {'id': 'r3', 'city_name': 'دمشق', 'is_open_now': false},
      ];
      final categories = [
        {'restaurant_id': 'r1', 'name_ar': 'مشاوي'},
        {'restaurant_id': 'r2', 'name_ar': 'مشاوي'},
        {'restaurant_id': 'r3', 'name_ar': 'مشاوي'},
      ];
      final result = CustomerCatalogFilter.visibleRestaurants(
        restaurants: restaurants,
        categories: categories,
        selectedCity: 'دمشق',
        selectedCategoryName: 'مشاوي',
        openOnly: true,
        query: '',
        sortMode: 'recommended',
      );
      expect(result.map((row) => row['id']).toList(), ['r1']);
    });

    test('shows only approved promotions inside their validity window', () {
      final now = DateTime.utc(2027, 1, 1, 12);
      final promotions = [
        {'id': 'active', 'status': 'APPROVED', 'starts_at': '2027-01-01T10:00:00Z', 'ends_at': '2027-01-01T13:00:00Z'},
        {'id': 'pending', 'status': 'PENDING_APPROVAL', 'starts_at': '2027-01-01T10:00:00Z', 'ends_at': '2027-01-01T13:00:00Z'},
        {'id': 'future', 'status': 'APPROVED', 'starts_at': '2027-01-01T13:00:00Z', 'ends_at': '2027-01-01T15:00:00Z'},
        {'id': 'expired', 'status': 'APPROVED', 'starts_at': '2027-01-01T08:00:00Z', 'ends_at': '2027-01-01T11:00:00Z'},
      ];
      final result = CustomerCatalogFilter.activePromotions(promotions, now: now);
      expect(result.map((row) => row['id']).toList(), ['active']);
    });
  });
}
