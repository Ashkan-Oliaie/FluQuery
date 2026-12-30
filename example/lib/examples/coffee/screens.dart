import 'package:fluquery/fluquery.dart';
import 'package:fluquery_example/sdk_material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

import 'menu.dart';
import 'services.dart';

const ink = Color(0xff153f36);
const paper = Color(0xfffffaf0);
const _rust = Color(0xffb5421d);
const _body = TextStyle(color: Color(0xff56645e), height: 1.4, fontSize: 14);
const _heading = TextStyle(
    fontFamily: 'serif',
    fontSize: 36,
    fontWeight: FontWeight.w700,
    color: ink,
    letterSpacing: -1.2);

class MenuScreen extends HookWidget {
  const MenuScreen({super.key, this.onExit});
  final VoidCallback? onExit;

  @override
  Widget build(BuildContext context) {
    final menu = ServiceScope.of(context).read<Menu>();
    final drinks = useQuery<List<Drink>, Object>(
      queryKey: const ['menu'],
      queryFn: (_) => menu.load(),
      staleTime: const StaleTime(Duration(minutes: 5)),
      retry: 0,
    );
    final receipt = useState<String?>(null);
    return _Page(children: [
      if (onExit != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onExit,
            icon: const Icon(Icons.arrow_back),
            label: const Text('All examples'),
          ),
        ),
      const Row(children: [
        Icon(Icons.wb_twilight_rounded, color: _rust, size: 46),
        SizedBox(width: 12),
        Flexible(child: Text('Daybreak', style: _heading)),
      ]),
      const SizedBox(height: 6),
      const Text('Coffee bar   /   Pickup & delivery', style: _body),
      const SizedBox(height: 28),
      if (receipt.value != null)
        Container(
          color: const Color(0xffdceadb),
          padding: const EdgeInsets.all(14),
          child: Text('Order ${receipt.value} accepted',
              style: const TextStyle(color: ink, fontWeight: FontWeight.bold)),
        ),
      if (drinks.data != null) ...[
        for (final drink in drinks.data!) ...[
          const Divider(height: 1),
          _DrinkRow(drink),
        ],
        const Divider(height: 1),
        const SizedBox(height: 26),
        ServiceSelector<Cart, int>(
          select: (cart) => subtotal(cart.state),
          builder: (context, cents, _) => FilledButton(
            onPressed: cents == 0
                ? null
                : () async {
                    receipt.value = null;
                    final result = await Navigator.of(context).push<String>(
                      MaterialPageRoute(
                          builder: (_) => const ServiceScope(
                                configure: registerCheckout,
                                child: _CheckoutScreen(),
                              )),
                    );
                    if (context.mounted) receipt.value = result;
                  },
            child: Text(cents == 0
                ? 'Add a drink to start'
                : 'Review order   ·   ${price(cents)}'),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
            'Demo café. The first order fails so you can try again. No payment is taken.',
            style: _body),
      ] else if (drinks.isError)
        FilledButton(
            onPressed: () => drinks.refetch().ignore(),
            child: const Text('Retry menu'))
      else
        const Center(child: CircularProgressIndicator()),
    ]);
  }
}

class _DrinkRow extends HookWidget {
  const _DrinkRow(this.drink);
  final Drink drink;

  @override
  Widget build(BuildContext context) {
    final cart = useService<Cart>();
    final quantity = cart.useSelect((items) => items[drink] ?? 0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: LayoutBuilder(builder: (_, constraints) {
        final wide = constraints.maxWidth >= 420;
        return Row(children: [
          if (wide) ...[
            _Cup(drink),
            const SizedBox(width: 16),
          ],
          Expanded(
              child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(drink.name,
                  style: const TextStyle(
                      color: ink, fontWeight: FontWeight.w700, fontSize: 18)),
              const SizedBox(height: 3),
              Text(drink.note, style: _body),
              const SizedBox(height: 6),
              Text(price(drink.cents),
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, color: _rust)),
            ],
          )),
          if (quantity > 0) ...[
            IconButton(
              tooltip: 'Remove ${drink.name}',
              color: ink,
              onPressed: () => cart.remove(drink),
              icon: const Icon(Icons.remove),
            ),
            Text('$quantity',
                style: const TextStyle(
                    color: ink, fontWeight: FontWeight.w700, fontSize: 16)),
          ],
          IconButton.filled(
            tooltip: 'Add ${drink.name}',
            style: IconButton.styleFrom(
                backgroundColor: ink, foregroundColor: paper),
            onPressed: () => cart.add(drink),
            icon: const Icon(Icons.add),
          ),
        ]);
      }),
    );
  }
}

class _CheckoutScreen extends HookWidget {
  const _CheckoutScreen();

  @override
  Widget build(BuildContext context) {
    final checkout = useService<Checkout>();
    final draft = checkout.useWatch();
    final busy = draft.status == Submission.sending;
    final failed = draft.status == Submission.failed;
    final total = useValueListenable(checkout.total);
    final cart = useService<Cart>();
    final items = cart.useWatch();

    checkout.useListener((_, next) {
      cart.clear();
      Navigator.of(context).pop(next.receipt);
    },
        when: (previous, current) =>
            previous.status != current.status &&
            current.status == Submission.accepted);

    return PopScope(
      canPop: !busy,
      child: _Page(children: [
        Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : () => Navigator.of(context).pop(),
              icon: const Icon(Icons.arrow_back),
              label: const Text('Menu'),
            )),
        const Text('Your order', style: _heading),
        const SizedBox(height: 24),
        for (final item in items.entries)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${item.value} × ${item.key.name}'),
            trailing: Text(price(item.value * item.key.cents)),
          ),
        const Divider(),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Delivery'),
          subtitle: const Text('Add \$3.00 or pick up for free'),
          value: draft.delivery,
          onChanged: busy ? null : checkout.setDelivery,
        ),
        const SizedBox(height: 18),
        if (failed)
          const Padding(
            padding: EdgeInsets.only(bottom: 16),
            child: Text('The café is offline. Your order is still here.',
                style: TextStyle(color: _rust)),
          ),
        FilledButton(
          onPressed: busy || items.isEmpty ? null : checkout.send,
          child: Text(busy
              ? 'Sending…'
              : '${failed ? "Retry" : "Send order"}   ·   ${price(total)}'),
        ),
      ]),
    );
  }
}

class _Page extends StatelessWidget {
  const _Page({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Scaffold(
          body: SafeArea(
        child: Center(
            child: SingleChildScrollView(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 570),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children),
            ),
          ),
        )),
      ));
}

// Top-down coffee cups give each menu row its own visual cue.
class _Cup extends StatelessWidget {
  const _Cup(this.drink);
  final Drink drink;

  @override
  Widget build(BuildContext context) {
    final iced = drink.name == 'Cold brew';
    return SizedBox(
        width: 68,
        height: 64,
        child: Stack(alignment: Alignment.centerLeft, children: [
          if (!iced)
            const Positioned(
                right: 0,
                child: Icon(Icons.circle_outlined,
                    size: 24, color: Color(0xffcec4ac))),
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: iced
                  ? const Color(0xff522718)
                  : drink.name == 'Flat white'
                      ? const Color(0xffae6435)
                      : const Color(0xff819650),
              border: Border.all(width: 5, color: Colors.white),
              boxShadow: const [
                BoxShadow(
                    color: Color(0x400f241c),
                    offset: Offset(1, 3),
                    blurRadius: 6)
              ],
            ),
            child: Icon(iced ? Icons.ac_unit : Icons.favorite_rounded,
                size: 24, color: const Color(0xfff7e3c5)),
          ),
        ]));
  }
}
