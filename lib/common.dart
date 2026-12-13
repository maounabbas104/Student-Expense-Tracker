import 'local.dart';
import 'package:flutter/material.dart';

const categories = ['Food', 'Transport', 'Shopping', 'Education', 'Hostel Rent', 'Electricity', 'Internet', 'Mobile Packages', 'Entertainment', 'Other Expenses'];

/// The logged-in profile. Null shows the login screen.
final session = ValueNotifier<String?>(null);
String uid() => session.value ?? 'me';

Future<bool> sure(BuildContext context, String question) async =>
    await showDialog<bool>(
        context: context,
        builder: (x) => AlertDialog(title: Text(question), actions: [
              TextButton(onPressed: () => Navigator.pop(x), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(x, true), child: const Text('Yes')),
            ])) ==
    true;
DocumentReference<Map<String, dynamic>> userDoc() => FirebaseFirestore.instance.doc('users/${uid()}');
String rs(num v) => 'Rs. ${v.toStringAsFixed(v == v.roundToDouble() ? 0 : 2)}';
String day(DateTime d) => '${d.day}/${d.month}/${d.year}';
void say(BuildContext c, String m) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

/// Start of the Daily, Weekly or Monthly period, [back] periods ago (-1 = next).
DateTime start(String p, [int back = 0]) {
  final n = DateTime.now();
  if (p == 'Daily') return DateTime(n.year, n.month, n.day - back);
  if (p == 'Weekly') return DateTime(n.year, n.month, n.day - (n.weekday - 1) - 7 * back);
  return DateTime(n.year, n.month - back, 1);
}

/// One note of where money from an expense went.
class Item {
  final double amount;
  final String note;
  final DateTime date;
  Item(this.amount, this.note, this.date);
}

class Exp {
  final String id, cat, name, type;
  final double amount;
  final DateTime date;
  final int days;
  final List<Item> items;
  final double? limit;
  Exp(this.id, this.amount, this.cat, this.name, this.date, this.type, this.days, this.items, this.limit);

  static Exp from(QueryDocumentSnapshot<Map<String, dynamic>> d) => fromMap(d.id, d.data()!);

  static Exp fromMap(String id, Map<String, dynamic> m) => Exp(
      id,
      (m['amount'] as num).toDouble(),
      m['cat'],
      m['name'] ?? ((m['note'] ?? '') == '' ? m['cat'] : m['note']),
      (m['date'] as Timestamp).toDate(),
      m['type'] ?? 'Daily',
      m['days'] ?? 1,
      [for (final i in (m['items'] as List? ?? [])) Item((i['amt'] as num).toDouble(), i['note'], (i['date'] as Timestamp).toDate())],
      (m['limit'] as num?)?.toDouble());

  double get perDay => limit ?? amount / days;
  double get noted => items.fold(0.0, (a, i) => a + i.amount);
  double get notedToday => items.where((i) => !i.date.isBefore(start('Daily'))).fold(0.0, (a, i) => a + i.amount);
  bool get activeToday {
    final first = DateTime(date.year, date.month, date.day);
    final end = DateTime(date.year, date.month, date.day + days);
    return !start('Daily').isBefore(first) && start('Daily').isBefore(end);
  }
}

/// Reminder times as minutes after midnight.
List<int> reminderTimes(Map<String, dynamic> user) => [for (final t in (user['times'] as List? ?? [540, 840, 1260])) (t as num).toInt()];

double total(Iterable<Exp> l) => l.fold(0.0, (a, e) => a + e.amount);

Map<String, double> byCategory(Iterable<Exp> l) {
  final m = <String, double>{};
  for (final e in l) {
    m[e.cat] = (m[e.cat] ?? 0) + e.amount;
  }
  return m;
}

class Data {
  final Map<String, dynamic> user;
  final List<Exp> all;
  Data(this.user, this.all);
  String get name => user['name'] ?? 'Student';
  String get period => user['period'] ?? 'Monthly';
  double get budget => (user['budget'] as num? ?? 0).toDouble();
  List<Exp> between(DateTime a, DateTime b) => all.where((e) => !e.date.isBefore(a) && e.date.isBefore(b)).toList();
  List<Exp> get current => between(start(period), start(period, -1));
  double get spent => total(current);
  double get left => budget - spent;
  double get used => budget > 0 ? spent / budget : 0;
  int get daysLeft => (start(period, -1).difference(start('Daily')).inHours / 24).round();
}

Widget page(List<Widget> children) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1000), child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 90), children: children)));

Widget heading(String t) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
    child: Row(children: [
      Container(width: 5, height: 22, decoration: BoxDecoration(color: const Color(0xFFC79A35), borderRadius: BorderRadius.circular(3))),
      const SizedBox(width: 10),
      Expanded(child: Text(t, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
    ]));

const categoryIcons = [Icons.restaurant, Icons.directions_bus, Icons.shopping_bag, Icons.school, Icons.home, Icons.bolt, Icons.wifi, Icons.smartphone, Icons.movie, Icons.category];

BoxDecoration gradient([Color a = const Color(0xFF06241B), Color b = const Color(0xFF17765A)]) => BoxDecoration(
    gradient: LinearGradient(colors: [a, b], begin: Alignment.topLeft, end: Alignment.bottomRight),
    borderRadius: BorderRadius.circular(24),
    border: Border.all(color: const Color(0x99D9B45B), width: 1.2),
    boxShadow: [BoxShadow(color: a.withValues(alpha: .3), blurRadius: 14, offset: const Offset(0, 6))]);

Widget banner(IconData icon, String title, String subtitle) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(22),
    decoration: gradient(),
    child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
        const SizedBox(height: 4),
        Text(subtitle, style: const TextStyle(color: Colors.white70)),
      ])),
      Icon(icon, size: 64, color: const Color(0xFFD9B45B)),
    ]));

Widget avatar(String name) => CircleAvatar(
    backgroundColor: Colors.primaries[name.hashCode.abs() % Colors.primaries.length].shade700,
    foregroundColor: Colors.white,
    child: Text(name.isEmpty ? '?' : name[0].toUpperCase()));

/// Simple text-field dialog. Returns null if cancelled.
Future<List<String>?> ask(BuildContext context, String title, List<String> labels, [List<String>? initial]) {
  final c = [for (var i = 0; i < labels.length; i++) TextEditingController(text: initial?[i])];
  return showDialog<List<String>>(
      context: context,
      builder: (x) => AlertDialog(
            title: Text(title),
            content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (var i = 0; i < labels.length; i++) TextField(controller: c[i], decoration: InputDecoration(labelText: labels[i]))
            ])),
            actions: [
              TextButton(onPressed: () => Navigator.pop(x), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(x, [for (final t in c) t.text.trim()]), child: const Text('Save')),
            ],
          ));
}
