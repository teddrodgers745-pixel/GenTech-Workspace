enum Plan { monthly, yearly }

typedef Entitlement = ({Plan plan, DateTime until});

abstract interface class Billing {
  Future<Map<Plan, String>> prices();
  Future<Entitlement?> current();
  Future<void> checkout(Plan plan);
}
