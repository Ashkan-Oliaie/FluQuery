// Plain Dart contracts. This file has no Flutter or FluQuery imports.
typedef Drink = ({String name, String note, int cents});
typedef Items = Map<Drink, int>;

abstract interface class Menu {
  Future<List<Drink>> load();
}

abstract interface class Orders {
  Future<String> send(Items items, {required bool delivery});
}

class DemoCafe implements Menu, Orders {
  bool _offline = true;

  @override
  Future<List<Drink>> load() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return const [
      (name: 'Flat white', note: 'Double espresso, steamed milk', cents: 450),
      (name: 'Cold brew', note: 'Slow steep, served over ice', cents: 400),
      (name: 'Matcha latte', note: 'Stone-ground matcha, oat milk', cents: 550),
    ];
  }

  @override
  Future<String> send(Items items, {required bool delivery}) async {
    await Future<void>.delayed(const Duration(milliseconds: 650));
    if (_offline) {
      _offline = false;
      throw const CafeOffline();
    }
    return 'B12';
  }
}

class CafeOffline implements Exception {
  const CafeOffline();
}

int subtotal(Items items) =>
    items.entries.fold(0, (sum, entry) => sum + entry.key.cents * entry.value);

String price(int cents) => '\$${(cents / 100).toStringAsFixed(2)}';
