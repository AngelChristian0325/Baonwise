import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ─────────────────────────────────────────────────────────────
//  THEME / CONSTANTS
// ─────────────────────────────────────────────────────────────
const kGreen = Color(0xFF1B5E20);
const kGreenLight = Color(0xFF2E7D32);
const kBg = Color(0xFFF4F6F5);
const kRed = Color(0xFFD32F2F);
const kText = Color(0xFF1A2420);
const kMuted = Color(0xFF6B7772);

// ─────────────────────────────────────────────────────────────
//  MODELS
// ─────────────────────────────────────────────────────────────
enum Cat { food, transpo, school, bills, allowance }

extension CatX on Cat {
  String get label => const {
        Cat.food: 'Food',
        Cat.transpo: 'Transpo',
        Cat.school: 'School Supplies',
        Cat.bills: 'Bills',
        Cat.allowance: 'Allowance',
      }[this]!;

  IconData get icon => const {
        Cat.food: Icons.restaurant,
        Cat.transpo: Icons.directions_bus_rounded,
        Cat.school: Icons.menu_book_rounded,
        Cat.bills: Icons.receipt_long_rounded,
        Cat.allowance: Icons.payments_rounded,
      }[this]!;

  Color get color => const {
        Cat.food: Color(0xFFEF6C00),
        Cat.transpo: Color(0xFF00897B),
        Cat.school: Color(0xFF3F51B5),
        Cat.bills: Color(0xFFF9A825),
        Cat.allowance: Color(0xFF2E7D32),
      }[this]!;

  Color get tint => color.withAlpha(30);
}

class Txn {
  final String id;
  final String note;
  final double amount; // always positive
  final Cat cat;
  final DateTime date; // date only

  Txn({
    required this.id,
    required this.note,
    required this.amount,
    required this.cat,
    required this.date,
  });

  bool get isIncome => cat == Cat.allowance;

  Map<String, dynamic> toJson() => {
        'id': id,
        'note': note,
        'amount': amount,
        'cat': cat.name,
        'date': date.toIso8601String(),
      };

  factory Txn.fromJson(Map<String, dynamic> j) => Txn(
        id: j['id'] as String,
        note: j['note'] as String,
        amount: (j['amount'] as num).toDouble(),
        cat: Cat.values.firstWhere((c) => c.name == j['cat']),
        date: DateTime.parse(j['date'] as String),
      );
}

// ─────────────────────────────────────────────────────────────
//  FORMAT HELPERS
// ─────────────────────────────────────────────────────────────
const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
];

String money(double v, {bool sign = false}) {
  final s = v.abs().toStringAsFixed(2);
  final dot = s.indexOf('.');
  final whole = s
      .substring(0, dot)
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
  final prefix = v < 0 ? '-' : (sign ? '+' : '');
  return '$prefix₱$whole${s.substring(dot)}';
}

String shortDate(DateTime d) => '${_months[d.month - 1]} ${d.day}';
String longDate(DateTime d) => '${shortDate(d)}, ${d.year}';

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

// ─────────────────────────────────────────────────────────────
//  STORE (state + persistence)
// ─────────────────────────────────────────────────────────────
final store = Store();

class Store extends ChangeNotifier {
  // Week 1 of the term starts on this Monday.
  static final DateTime termStart = DateTime.utc(2026, 8, 17);

  List<Txn> txns = [];
  double cap = 1500;
  late DateTime weekStart = mondayOf(DateTime.now());
  SharedPreferences? _prefs;

  static DateTime mondayOf(DateTime d) {
    final day = dateOnly(d);
    return day.subtract(Duration(days: day.weekday - 1));
  }

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final raw = _prefs!.getString('txns');
    cap = _prefs!.getDouble('cap') ?? 1500;
    if (raw == null) {
      txns = _seed();
      await _save();
    } else {
      txns = (jsonDecode(raw) as List)
          .map((e) => Txn.fromJson(e as Map<String, dynamic>))
          .toList();
    }
    _sort();
  }

  Future<void> _save() async {
    await _prefs?.setString(
        'txns', jsonEncode(txns.map((t) => t.toJson()).toList()));
    await _prefs?.setDouble('cap', cap);
  }

  void _sort() {
    txns.sort((a, b) {
      final c = b.date.compareTo(a.date);
      return c != 0 ? c : b.id.compareTo(a.id);
    });
  }

  // Sample data (same as the design), placed inside the current week.
  List<Txn> _seed() {
    final ws = mondayOf(DateTime.now());
    Txn t(int n, String note, double amt, Cat c, int off) => Txn(
          id: 'seed$n',
          note: note,
          amount: amt,
          cat: c,
          date: ws.add(Duration(days: off)),
        );
    return [
      t(1, 'Weekly Baon Allowance', 2500, Cat.allowance, 0),
      t(2, 'Merienda & Groceries', 250, Cat.food, 1),
      t(3, 'Dinner & Iced Tea with Friends', 150, Cat.food, 2),
      t(4, 'Dorm Wi-Fi & Electricity', 250, Cat.bills, 3),
      t(5, 'Weekend Bus Ride Home', 180, Cat.transpo, 3),
      t(6, 'PC16 Lab Manual Printing', 45, Cat.school, 4),
      t(7, 'Notebook & Pens', 100, Cat.school, 4),
      t(8, 'Canteen Lunch (Adobo Rice)', 85, Cat.food, 5),
      t(9, 'Jeepney Fare to Campus', 15, Cat.transpo, 5),
    ];
  }

  // ── week helpers
  int get weekNumber =>
      (DateTime.utc(weekStart.year, weekStart.month, weekStart.day)
                  .difference(termStart)
                  .inDays ~/
              7) +
          1;

  DateTime get weekEnd => weekStart.add(const Duration(days: 6));

  String get weekRange {
    final e = weekEnd;
    final end = e.month == weekStart.month
        ? '${e.day}'
        : '${_months[e.month - 1]} ${e.day}';
    return '${shortDate(weekStart)}–$end, ${e.year}';
  }

  void shiftWeek(int n) {
    weekStart = weekStart.add(Duration(days: 7 * n));
    notifyListeners();
  }

  void goToCurrentWeek() {
    weekStart = mondayOf(DateTime.now());
    notifyListeners();
  }

  // ── queries
  List<Txn> get recent => txns;

  List<Txn> get weekTxns => txns
      .where((t) =>
          !t.date.isBefore(weekStart) &&
          t.date.isBefore(weekStart.add(const Duration(days: 7))))
      .toList();

  double get totalAllowance =>
      weekTxns.where((t) => t.isIncome).fold(0.0, (s, t) => s + t.amount);

  double get totalSpent =>
      weekTxns.where((t) => !t.isIncome).fold(0.0, (s, t) => s + t.amount);

  double get remaining => totalAllowance - totalSpent;

  double get budgetUsed => cap <= 0 ? 0 : totalSpent / cap;

  Map<Cat, double> get byCategory {
    final m = <Cat, double>{
      Cat.food: 0,
      Cat.transpo: 0,
      Cat.school: 0,
      Cat.bills: 0,
    };
    for (final t in weekTxns.where((t) => !t.isIncome)) {
      m[t.cat] = (m[t.cat] ?? 0) + t.amount;
    }
    return m;
  }

  // ── mutations
  Future<void> add(Txn t) async {
    txns.add(t);
    _sort();
    notifyListeners();
    await _save();
  }

  Future<void> update(Txn t) async {
    final i = txns.indexWhere((x) => x.id == t.id);
    if (i >= 0) txns[i] = t;
    _sort();
    notifyListeners();
    await _save();
  }

  Future<void> remove(String id) async {
    txns.removeWhere((t) => t.id == id);
    notifyListeners();
    await _save();
  }

  Future<void> setCap(double v) async {
    cap = v;
    notifyListeners();
    await _save();
  }

  Future<void> resetSample() async {
    txns = _seed();
    cap = 1500;
    weekStart = mondayOf(DateTime.now());
    _sort();
    notifyListeners();
    await _save();
  }
}

// ─────────────────────────────────────────────────────────────
//  APP
// ─────────────────────────────────────────────────────────────
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await store.load();
  runApp(const BaonWiseApp());
}

class BaonWiseApp extends StatelessWidget {
  const BaonWiseApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'BaonWise',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: kGreen),
        scaffoldBackgroundColor: kBg,
        fontFamily: 'Roboto',
      ),
      home: const Shell(),
    );
  }
}

void openEditor(BuildContext context, [Txn? t]) {
  Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => AddEditScreen(existing: t)),
  );
}

Future<void> confirmDelete(BuildContext context, Txn t) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Delete transaction?'),
      content: Text('"${t.note}" (${money(t.amount)}) will be removed.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: kRed))),
      ],
    ),
  );
  if (ok == true) {
    await store.remove(t.id);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: const Text('Transaction deleted'),
          action: SnackBarAction(label: 'Undo', onPressed: () => store.add(t)),
        ));
    }
  }
}

// ─────────────────────────────────────────────────────────────
//  SHELL (bottom navigation + FAB)
// ─────────────────────────────────────────────────────────────
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Scaffold(
        body: IndexedStack(
          index: tab,
          children: [
            DashboardScreen(onSeeAll: () => setState(() => tab = 1)),
            const TransactionsScreen(),
            const BudgetScreen(),
          ],
        ),
        floatingActionButton: tab == 2
            ? null
            : FloatingActionButton(
                onPressed: () => openEditor(context),
                backgroundColor: kGreen,
                foregroundColor: Colors.white,
                elevation: 4,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18)),
                child: const Icon(Icons.add, size: 30),
              ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: tab,
          onDestinationSelected: (i) => setState(() => tab = i),
          backgroundColor: Colors.white,
          indicatorColor: kGreen.withAlpha(30),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.dashboard_outlined),
              selectedIcon: Icon(Icons.dashboard_rounded, color: kGreen),
              label: 'Dashboard',
            ),
            NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined),
              selectedIcon: Icon(Icons.receipt_long_rounded, color: kGreen),
              label: 'Transactions',
            ),
            NavigationDestination(
              icon: Icon(Icons.pie_chart_outline_rounded),
              selectedIcon: Icon(Icons.pie_chart_rounded, color: kGreen),
              label: 'Budget',
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  SHARED WIDGETS
// ─────────────────────────────────────────────────────────────
class CardBox extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final Color color;
  const CardBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.color = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 3))
        ],
      ),
      child: child,
    );
  }
}

class CatIcon extends StatelessWidget {
  final Cat cat;
  final double size;
  const CatIcon(this.cat, {super.key, this.size = 48});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: cat.tint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Icon(cat.icon, color: cat.color, size: size * 0.48),
    );
  }
}

class TxnTile extends StatelessWidget {
  final Txn t;
  final bool full;
  const TxnTile({super.key, required this.t, this.full = false});

  @override
  Widget build(BuildContext context) {
    final amountText = money(t.isIncome ? t.amount : -t.amount, sign: true);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => openEditor(context, t),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                CatIcon(t.cat),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(t.note,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                              color: kText)),
                      const SizedBox(height: 5),
                      full
                          ? Row(children: [
                              Text(shortDate(t.date),
                                  style: const TextStyle(
                                      color: kMuted, fontSize: 12)),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                    color: kBg,
                                    borderRadius: BorderRadius.circular(6)),
                                child: Text(t.cat.label,
                                    style: const TextStyle(
                                        color: kMuted, fontSize: 11)),
                              ),
                            ])
                          : Text('${t.cat.label} • ${shortDate(t.date)}',
                              style: const TextStyle(
                                  color: kMuted, fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(amountText,
                        style: TextStyle(
                            color: t.isIncome ? kGreenLight : kRed,
                            fontWeight: FontWeight.w800,
                            fontSize: 15)),
                    if (full) ...[
                      const SizedBox(height: 6),
                      Row(children: [
                        InkResponse(
                          onTap: () => openEditor(context, t),
                          child: const Icon(Icons.edit_outlined,
                              size: 18, color: kMuted),
                        ),
                        const SizedBox(width: 16),
                        InkResponse(
                          onTap: () => confirmDelete(context, t),
                          child: const Icon(Icons.delete_outline,
                              size: 18, color: kMuted),
                        ),
                      ]),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  4.1 DASHBOARD
// ─────────────────────────────────────────────────────────────
class DashboardScreen extends StatelessWidget {
  final VoidCallback onSeeAll;
  const DashboardScreen({super.key, required this.onSeeAll});

  void _weekSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text('Week ${store.weekNumber}',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(store.weekRange),
              ),
              ListTile(
                leading: const Icon(Icons.chevron_left),
                title: const Text('Previous week'),
                onTap: () {
                  store.shiftWeek(-1);
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(Icons.chevron_right),
                title: const Text('Next week'),
                onTap: () {
                  store.shiftWeek(1);
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(Icons.today_rounded),
                title: const Text('Jump to current week'),
                onTap: () {
                  store.goToCurrentWeek();
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(Icons.restore_rounded, color: kRed),
                title: const Text('Reset to sample data',
                    style: TextStyle(color: kRed)),
                onTap: () async {
                  Navigator.pop(ctx);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (d) => AlertDialog(
                      title: const Text('Reset all data?'),
                      content: const Text(
                          'This replaces every transaction with the sample data.'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(d, false),
                            child: const Text('Cancel')),
                        TextButton(
                            onPressed: () => Navigator.pop(d, true),
                            child: const Text('Reset',
                                style: TextStyle(color: kRed))),
                      ],
                    ),
                  );
                  if (ok == true) store.resetSample();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(IconData icon, String label, String value) {
    return Expanded(
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
                color: Colors.white.withAlpha(30), shape: BoxShape.circle),
            child: Icon(icon, color: Colors.white, size: 18),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: const TextStyle(color: Colors.white70, fontSize: 11)),
                Text(value,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final used = store.budgetUsed;
    final over = used > 1;
    final recent = store.recent.take(4).toList();

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
        children: [
          // header
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                            color: kGreen,
                            borderRadius: BorderRadius.circular(8)),
                        child: const Icon(Icons.account_balance_wallet_rounded,
                            color: Colors.white, size: 18),
                      ),
                      const SizedBox(width: 10),
                      const Text('BaonWise',
                          style: TextStyle(
                              color: kGreen,
                              fontWeight: FontWeight.w800,
                              fontSize: 26)),
                    ]),
                    const SizedBox(height: 4),
                    Text('Week ${store.weekNumber} • ${store.weekRange}',
                        style: const TextStyle(color: kMuted, fontSize: 13)),
                  ],
                ),
              ),
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _weekSheet(context),
                  child: const Padding(
                    padding: EdgeInsets.all(12),
                    child: Icon(Icons.tune_rounded, color: kText),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),

          // remaining allowance card
          Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
                color: kGreen, borderRadius: BorderRadius.circular(22)),
            child: Stack(
              children: [
                Positioned(
                  right: -40,
                  top: -50,
                  child: Container(
                    width: 170,
                    height: 170,
                    decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withAlpha(14)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('REMAINING ALLOWANCE',
                              style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                  letterSpacing: 0.8)),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                                color: Colors.white.withAlpha(40),
                                borderRadius: BorderRadius.circular(10)),
                            child: const Text('Offline Ready',
                                style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(money(store.remaining),
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 34,
                              fontWeight: FontWeight.w800)),
                      const SizedBox(height: 14),
                      Divider(color: Colors.white.withAlpha(50), height: 1),
                      const SizedBox(height: 14),
                      Row(children: [
                        _stat(Icons.arrow_downward_rounded, 'Total Allowance',
                            money(store.totalAllowance, sign: true)),
                        _stat(Icons.arrow_upward_rounded, 'Total Spent',
                            money(-store.totalSpent)),
                      ]),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // weekly budget limit
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Weekly Budget Limit',
                        style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                            color: kText)),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                          color: (over ? kRed : kGreen).withAlpha(25),
                          borderRadius: BorderRadius.circular(10)),
                      child: Text('${(used * 100).round()}% Used',
                          style: TextStyle(
                              color: over ? kRed : kGreen,
                              fontSize: 12,
                              fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Spent: ${money(store.totalSpent)}',
                        style: const TextStyle(fontSize: 13, color: kText)),
                    Text('Target: ${money(store.cap)}',
                        style: const TextStyle(fontSize: 13, color: kText)),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: math.min(used, 1).toDouble(),
                    minHeight: 8,
                    backgroundColor: kBg,
                    color: over ? kRed : kGreen,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),

          // recent transactions
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Recent Transactions',
                  style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                      color: kText)),
              GestureDetector(
                onTap: onSeeAll,
                child: const Text('See All',
                    style: TextStyle(
                        color: kGreenLight, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                  child: Text('No transactions yet. Tap + to add one.',
                      style: TextStyle(color: kMuted))),
            )
          else
            ...recent.map((t) => TxnTile(t: t)),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  4.2 TRANSACTIONS HISTORY & FILTER
// ─────────────────────────────────────────────────────────────
class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  String query = '';
  Cat? filter;

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF00796B) : Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
                color: selected ? const Color(0xFF00796B) : Colors.black12),
          ),
          child: Text(label,
              style: TextStyle(
                  color: selected ? Colors.white : kMuted,
                  fontWeight: FontWeight.w600,
                  fontSize: 13)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final list = store.recent.where((t) {
      if (filter != null && t.cat != filter) return false;
      if (q.isEmpty) return true;
      return t.note.toLowerCase().contains(q) ||
          t.cat.label.toLowerCase().contains(q);
    }).toList();

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Transactions',
                    style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 28,
                        color: kText)),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                      color: Colors.black.withAlpha(12),
                      borderRadius: BorderRadius.circular(14)),
                  child: Text('${list.length} records',
                      style: const TextStyle(color: kMuted, fontSize: 12)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(
              onChanged: (v) => setState(() => query = v),
              decoration: InputDecoration(
                hintText: 'Search notes or category...',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: Colors.black12)),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: Colors.black12)),
              ),
            ),
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Row(
              children: [
                _chip('All', filter == null, () => setState(() => filter = null)),
                for (final c in Cat.values)
                  _chip(c.label, filter == c, () => setState(() => filter = c)),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: list.isEmpty
                ? const Center(
                    child: Text('No transactions found',
                        style: TextStyle(color: kMuted)))
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 100),
                    itemCount: list.length,
                    itemBuilder: (_, i) => TxnTile(t: list[i], full: true),
                  ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  4.3 ADD / EDIT TRANSACTION
// ─────────────────────────────────────────────────────────────
class AddEditScreen extends StatefulWidget {
  final Txn? existing;
  const AddEditScreen({super.key, this.existing});

  @override
  State<AddEditScreen> createState() => _AddEditScreenState();
}

class _AddEditScreenState extends State<AddEditScreen> {
  late Cat cat;
  late DateTime date;
  final amountC = TextEditingController();
  final noteC = TextEditingController();

  bool get isExpense => cat != Cat.allowance;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    cat = e?.cat ?? Cat.food;
    date = e?.date ?? dateOnly(DateTime.now());
    if (e != null) {
      amountC.text = e.amount.toStringAsFixed(2);
      noteC.text = e.note;
    }
  }

  @override
  void dispose() {
    amountC.dispose();
    noteC.dispose();
    super.dispose();
  }

  void _step(double d) {
    final v = double.tryParse(amountC.text) ?? 0;
    setState(() => amountC.text = math.max(0, v + d).toStringAsFixed(2));
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (d != null) setState(() => date = dateOnly(d));
  }

  Future<void> _save() async {
    final amt = double.tryParse(amountC.text.replaceAll(',', ''));
    if (amt == null || amt <= 0) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
            const SnackBar(content: Text('Enter an amount greater than 0')));
      return;
    }
    final note = noteC.text.trim().isEmpty ? cat.label : noteC.text.trim();
    final t = Txn(
      id: widget.existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      note: note,
      amount: amt,
      cat: cat,
      date: date,
    );
    if (widget.existing == null) {
      await store.add(t);
    } else {
      await store.update(t);
    }
    if (mounted) Navigator.pop(context);
  }

  Widget _typeButton(String label, IconData icon, bool selected, Color color,
      VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
              color: selected ? color : Colors.transparent,
              borderRadius: BorderRadius.circular(12)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: selected ? Colors.white : kMuted),
              const SizedBox(width: 8),
              Text(label,
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : kMuted)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(String s) => Padding(
        padding: const EdgeInsets.only(bottom: 8, top: 4),
        child: Text(s, style: const TextStyle(color: kMuted, fontSize: 13)),
      );

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kBg,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(editing ? 'Edit Transaction' : 'Add Transaction',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 22)),
      ),
      body: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // type toggle
                  CardBox(
                    padding: const EdgeInsets.all(6),
                    child: Row(children: [
                      _typeButton('Expense', Icons.remove_circle, isExpense,
                          kRed, () {
                        if (!isExpense) setState(() => cat = Cat.food);
                      }),
                      _typeButton('Allowance', Icons.add_circle, !isExpense,
                          kGreenLight, () => setState(() => cat = Cat.allowance)),
                    ]),
                  ),
                  const SizedBox(height: 14),

                  // amount
                  CardBox(
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Amount (PHP)',
                                  style: TextStyle(color: kMuted, fontSize: 13)),
                              TextField(
                                controller: amountC,
                                keyboardType: const TextInputType.numberWithOptions(
                                    decimal: true),
                                style: const TextStyle(
                                    fontSize: 30, fontWeight: FontWeight.w800),
                                decoration: InputDecoration(
                                  hintText: '0.00',
                                  prefixText: '₱ ',
                                  prefixStyle: TextStyle(
                                      color: isExpense ? kRed : kGreenLight,
                                      fontSize: 30,
                                      fontWeight: FontWeight.w800),
                                  border: InputBorder.none,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          children: [
                            InkResponse(
                                onTap: () => _step(5),
                                child: const Icon(Icons.arrow_drop_up,
                                    size: 32, color: kMuted)),
                            InkResponse(
                                onTap: () => _step(-5),
                                child: const Icon(Icons.arrow_drop_down,
                                    size: 32, color: kMuted)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // category
                  const Text('SELECT CATEGORY',
                      style: TextStyle(
                          color: kMuted,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                          letterSpacing: 0.8)),
                  const SizedBox(height: 10),
                  LayoutBuilder(builder: (context, c) {
                    final w = (c.maxWidth - 20) / 3;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: Cat.values.map((k) {
                        final sel = cat == k;
                        return GestureDetector(
                          onTap: () => setState(() => cat = k),
                          child: Container(
                            width: w,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            decoration: BoxDecoration(
                              color: sel ? kGreen.withAlpha(15) : Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                  color: sel ? const Color(0xFF00796B) : Colors.black12,
                                  width: sel ? 2 : 1),
                            ),
                            child: Column(
                              children: [
                                Icon(k.icon, color: k.color),
                                const SizedBox(height: 6),
                                Text(k.label,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                        fontSize: 11, color: kText)),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    );
                  }),
                  const SizedBox(height: 18),

                  // date
                  _label('Transaction Date'),
                  GestureDetector(
                    onTap: _pickDate,
                    child: CardBox(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 16),
                      child: Row(children: [
                        const Icon(Icons.calendar_today_outlined,
                            color: Color(0xFF00796B), size: 20),
                        const SizedBox(width: 12),
                        Text(longDate(date),
                            style: const TextStyle(fontSize: 15)),
                      ]),
                    ),
                  ),
                  const SizedBox(height: 14),

                  // note
                  _label('Note / Description'),
                  CardBox(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: TextField(
                      controller: noteC,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        icon: Icon(Icons.notes_rounded, color: kMuted),
                        hintText: 'e.g. Afternoon snack & iced coffee',
                        border: InputBorder.none,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  onPressed: _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: kGreen,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                  icon: const Icon(Icons.save_rounded),
                  label: const Text('Save Transaction',
                      style:
                          TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────
//  4.4 BUDGET & CATEGORY SUMMARY
// ─────────────────────────────────────────────────────────────
class BudgetScreen extends StatelessWidget {
  const BudgetScreen({super.key});

  Future<void> _editCap(BuildContext context) async {
    final c = TextEditingController(text: store.cap.toStringAsFixed(2));
    final v = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Weekly Budget Target'),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(prefixText: '₱ '),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              final n = double.tryParse(c.text.replaceAll(',', ''));
              if (n != null && n > 0) Navigator.pop(ctx, n);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (v != null) store.setCap(v);
  }

  @override
  Widget build(BuildContext context) {
    final left = store.cap - store.totalSpent;
    final cats = store.byCategory.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = store.totalSpent;
    final top = cats.isNotEmpty && cats.first.value > 0 ? cats.first : null;

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 30),
        children: [
          const Text('Budget & Summary',
              style: TextStyle(
                  fontWeight: FontWeight.w800, fontSize: 28, color: kText)),
          const SizedBox(height: 4),
          Text('Weekly spending cap & category shares',
              style: const TextStyle(color: kMuted, fontSize: 13)),
          const SizedBox(height: 16),

          // target card
          CardBox(
            child: Column(
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                          color: kGreen.withAlpha(25),
                          borderRadius: BorderRadius.circular(12)),
                      child: const Icon(Icons.savings_rounded, color: kGreen),
                    ),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Weekly Budget Target',
                              style: TextStyle(
                                  fontWeight: FontWeight.w800, fontSize: 16)),
                          Text('Tap edit to adjust limit',
                              style: TextStyle(color: kMuted, fontSize: 12)),
                        ],
                      ),
                    ),
                    Material(
                      color: kGreen.withAlpha(20),
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => _editCap(context),
                        child: const Padding(
                          padding: EdgeInsets.all(10),
                          child: Icon(Icons.edit, color: kGreenLight, size: 20),
                        ),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 28),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Current Weekly Cap',
                            style: TextStyle(color: kMuted, fontSize: 12)),
                        Text(money(store.cap),
                            style: const TextStyle(
                                fontSize: 26, fontWeight: FontWeight.w800)),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text('Remaining Limit',
                            style: TextStyle(color: kMuted, fontSize: 12)),
                        Text(
                          left >= 0
                              ? '${money(left)} left'
                              : '${money(-left)} over',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: left >= 0 ? kGreenLight : kRed),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // breakdown
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Category Breakdown',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 17)),
                    Text('Total: ${money(total)}',
                        style: const TextStyle(color: kMuted, fontSize: 12)),
                  ],
                ),
                const SizedBox(height: 14),
                for (final e in cats) ...[
                  Row(
                    children: [
                      CatIcon(e.key, size: 38),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Text(e.key.label,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 15))),
                      Text(money(e.value),
                          style: const TextStyle(
                              fontWeight: FontWeight.w800, fontSize: 15)),
                      const SizedBox(width: 6),
                      Text(
                          '(${total == 0 ? 0 : (e.value / total * 100).round()}%)',
                          style: const TextStyle(color: kMuted, fontSize: 12)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: total == 0 ? 0 : e.value / total,
                      minHeight: 6,
                      backgroundColor: kBg,
                      color: e.key.color,
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // smart tip
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFE0F2F1),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFB2DFDB)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.lightbulb_rounded,
                    color: Color(0xFF00897B), size: 20),
                const SizedBox(width: 12),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      style: const TextStyle(
                          color: Color(0xFF37474F), fontSize: 13, height: 1.4),
                      children: [
                        const TextSpan(
                            text: 'Smart Tip: ',
                            style: TextStyle(fontWeight: FontWeight.w800)),
                        TextSpan(
                          text: top == null
                              ? 'No expenses logged this week yet. Add your spending to see where your baon goes!'
                              : '${top.key.label} accounts for ${(top.value / total * 100).round()}% (${money(top.value)}) of your weekly spending. Keep daily micro-expenses logged to stay within your target!',
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
