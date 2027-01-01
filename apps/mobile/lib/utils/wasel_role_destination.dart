enum WaselRoleDestination { customer, restaurant, driver, admin }

WaselRoleDestination resolveWaselRoleDestination(List<String> roles) {
  if (roles.contains('ADMIN') || roles.contains('SUPER_ADMIN')) {
    return WaselRoleDestination.admin;
  }
  if (roles.contains('DRIVER')) return WaselRoleDestination.driver;
  if (roles.contains('RESTAURANT_OWNER') ||
      roles.contains('RESTAURANT_STAFF')) {
    return WaselRoleDestination.restaurant;
  }
  return WaselRoleDestination.customer;
}
