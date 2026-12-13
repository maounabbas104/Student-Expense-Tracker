import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart' show kIsWeb, debugPrint;
import 'local.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'common.dart';

const colors = [Color(0xFF137A4B), Colors.orange, Colors.blue, Colors.purple, Colors.red, Colors.amber, Colors.teal, Colors.pink, Colors.indigo, Colors.brown];

Future<void> editExpense(BuildContext context, [Exp? old]) async {
  final amount = TextEditingController(text: old?.amount.toString());
  final name = TextEditingController(text: old?.name);
  final custom = TextEditingController(text: '${old?.days ?? 10}');
  final limit = TextEditingController(text: old?.limit?.toString());
  var cat = old?.cat ?? categories.first;
  var type = old?.type ?? 'Daily';
  var date = old?.date ?? DateTime.now();
  var saved = false;
  await showDialog(
      context: context,
      builder: (x) => StatefulBuilder(
          builder: (x, set) => AlertDialog(
                title: Text(old == null ? 'Add expense' : 'Edit expense'),
                content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: name, decoration: const InputDecoration(labelText: 'Expense name')),
                  TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Amount (Rs.)')),
                  DropdownButtonFormField<String>(initialValue: cat, decoration: const InputDecoration(labelText: 'Category'), items: [for (final c in categories) DropdownMenuItem(value: c, child: Text(c))], onChanged: (v) => cat = v!),
                  DropdownButtonFormField<String>(initialValue: type, decoration: const InputDecoration(labelText: 'This money is for'), items: [for (final t in ['Daily', 'Weekly', 'Monthly', 'Custom']) DropdownMenuItem(value: t, child: Text(t))], onChanged: (v) => set(() => type = v!)),
                  if (type == 'Custom') TextField(controller: custom, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Number of days')),
                  TextField(controller: limit, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Daily limit (empty = automatic)')),
                  TextButton.icon(
                      icon: const Icon(Icons.calendar_today),
                      label: Text('Starts ${day(date)}'),
                      onPressed: () async {
                        final d = await showDatePicker(context: x, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime.now());
                        if (d != null) set(() => date = d);
                      }),
                ])),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(x), child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () {
                        final a = double.tryParse(amount.text);
                        final days = type == 'Daily' ? 1 : type == 'Weekly' ? 7 : type == 'Monthly' ? DateTime(date.year, date.month + 1, 0).day : int.tryParse(custom.text);
                        if (name.text.trim().isEmpty || a == null || !a.isFinite || a <= 0 || days == null || days < 1) {
                          return say(context, 'Enter a name, an amount above 0 and at least 1 day');
                        }
                        final own = double.tryParse(limit.text);
                        if (limit.text.trim().isNotEmpty && (own == null || !own.isFinite || own <= 0)) return say(context, 'Daily limit must be above 0');
                        final col = userDoc().collection('expenses');
                        (old == null ? col.doc() : col.doc(old.id)).set({'name': name.text.trim(), 'amount': a, 'cat': cat, 'type': type, 'days': days, 'limit': own, 'date': Timestamp.fromDate(date)}, SetOptions(merge: true));
                        saved = true;
                        Navigator.pop(x);
                      },
                      child: const Text('Save expense')),
                ],
              )));
  if (saved && context.mounted) await budgetAlarm(context);
}

/// Sounds the alarm if the daily, weekly or monthly budget is now exceeded.
Future<void> budgetAlarm(BuildContext context) async {
  final user = (await userDoc().snapshots().first).data() ?? {};
  final list = (await userDoc().collection('expenses').snapshots().first).docs.map(Exp.from).toList();
  final d = Data(user, list);
  if (d.budget <= 0 || d.left >= 0 || !context.mounted) return;
  playAlarm();
  await showDialog<void>(
      context: context,
      builder: (x) => AlertDialog(
            icon: const Icon(Icons.warning, color: Colors.red, size: 40),
            title: const Text('Alert! You have spent more than your budget.'),
            content: Text('Over by ${rs(-d.left)}'),
            actions: [TextButton(onPressed: () => Navigator.pop(x), child: const Text('OK'))],
          ));
  await alarmPlayer.stop();
}

/// Records where some money from an expense went.
Future<void> addItem(BuildContext context, Exp e) async {
  final r = await ask(context, '${e.name}: where did the money go?', ['Amount (Rs.)', 'Spent on']);
  if (r == null) return;
  final a = double.tryParse(r[0]);
  if (a == null || !a.isFinite || a <= 0 || r[1].isEmpty) {
    if (context.mounted) say(context, 'Enter an amount above 0 and what it was spent on');
    return;
  }
  final ref = userDoc().collection('expenses').doc(e.id);
  final current = (await ref.snapshots().first).data()?['items'] as List? ?? [];
  ref.set({'items': [...current, {'amt': a, 'note': r[1], 'date': Timestamp.now()}]}, SetOptions(merge: true));
  final updated = Exp.fromMap(e.id, (await ref.snapshots().first).data()!);
  if (context.mounted) await feedback(context, updated.notedToday, updated.perDay);
}

final alarmPlayer = AudioPlayer();

/// A two-second beeping tone built in code, so no sound file is needed.
Uint8List alarmWav() {
  const rate = 8000, n = rate * 2;
  final b = ByteData(44 + n);
  void text(int at, String t) {
    for (var i = 0; i < t.length; i++) {
      b.setUint8(at + i, t.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  b.setUint32(4, 36 + n, Endian.little);
  text(8, 'WAVEfmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, rate, Endian.little);
  b.setUint32(28, rate, Endian.little);
  b.setUint16(32, 1, Endian.little);
  b.setUint16(34, 8, Endian.little);
  text(36, 'data');
  b.setUint32(40, n, Endian.little);
  for (var i = 0; i < n; i++) {
    final on = (i ~/ 2000).isEven;
    b.setUint8(44 + i, on ? (i % 8 < 4 ? 220 : 36) : 128);
  }
  return b.buffer.asUint8List();
}

Future<void> playAlarm() async {
  await alarmPlayer.stop();
  try {
    await alarmPlayer.play(AssetSource('alarm.mp3')); // your own sound
    return;
  } catch (e) {
    debugPrint('No custom sound, using the beep: $e');
  }
  try {
    final bytes = alarmWav();
    await alarmPlayer.play(kIsWeb ? UrlSource('data:audio/wav;base64,${base64Encode(bytes)}') : BytesSource(bytes, mimeType: 'audio/wav'));
  } catch (e) {
    debugPrint('Alarm sound failed: $e');
  }
}

/// Tells the person whether today's spending is within the limit.
Future<void> feedback(BuildContext context, double spent, double limit) {
  final good = spent <= limit;
  if (!good) playAlarm();
  return showDialog<void>(
      context: context,
      builder: (x) => AlertDialog(
            icon: Icon(good ? Icons.thumb_up : Icons.warning, color: good ? Colors.green : Colors.red, size: 40),
            title: Text(good ? 'Great, dear! Saving money is a good habit.' : 'Alert! You have spent more than your budget.'),
            content: Text('Daily limit: ${rs(limit)}\nSpent today: ${rs(spent)}\n${good ? 'Left' : 'Over by'}: ${rs((limit - spent).abs())}'),
            actions: [TextButton(onPressed: () => Navigator.pop(x), child: const Text('OK'))],
          )).then((_) async {
    if (!good) await alarmPlayer.stop();
  });
}

double dayLimit(List<Exp> l) => l.fold(0.0, (a, e) => a + e.perDay);
double daySpent(List<Exp> l) => l.fold(0.0, (a, e) => a + e.notedToday);

/// Asks what was spent so far today. [ring] plays the alarm for a reminder.
Future<void> checkIn(BuildContext context, List<Exp> list, {bool ring = false}) async {
  if (ring) playAlarm();
  final picked = await showDialog<Object>(
      context: context,
      builder: (x) => AlertDialog(
            icon: const Icon(Icons.alarm, size: 40),
            title: Text(list.isEmpty ? "Fill in today's spending." : "Fill in today's spending out of your daily limit of ${rs(dayLimit(list))}."),
            content: SizedBox(width: 360, child: ListView(shrinkWrap: true, children: [
              Text(list.isEmpty ? 'No expense covers today. Add one to set a daily limit.' : 'Spent till now: ${rs(daySpent(list))}. Choose an expense:'),
              for (final e in list) ListTile(leading: const Icon(Icons.add), title: Text(e.name), subtitle: Text('Limit ${rs(e.perDay)}, spent ${rs(e.notedToday)}'), onTap: () => Navigator.pop(x, e))
            ])),
            actions: [
              TextButton(onPressed: () => Navigator.pop(x), child: const Text('Later')),
              if (list.isEmpty) FilledButton(onPressed: () => Navigator.pop(x, 'add'), child: const Text('Add expense'))
              else TextButton(onPressed: () => Navigator.pop(x, true), child: const Text('Nothing more to add')),
            ],
          ));
  if (ring) await alarmPlayer.stop();
  if (!context.mounted) return;
  if (picked is Exp) await addItem(context, picked);
  if (picked == 'add') await editExpense(context);
  if (picked == true) await feedback(context, daySpent(list), dayLimit(list));
}

/// Bars showing which spending names take the most and least money.
List<Widget> spendChart(Iterable<Item> items) {
  final totals = <String, double>{};
  for (final i in items) {
    final key = i.note.trim().toLowerCase();
    totals[key] = (totals[key] ?? 0) + i.amount;
  }
  final list = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  if (list.isEmpty) return [const Text('Add where you spend money to see this chart.')];
  final all = list.fold(0.0, (a, e) => a + e.value);
  return [
    Text('Most: ${list.first.key} (${rs(list.first.value)})'),
    Text('Least: ${list.last.key} (${rs(list.last.value)})'),
    for (var i = 0; i < list.length; i++)
      Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${list[i].key}: ${rs(list[i].value)} (${(list[i].value / all * 100).toStringAsFixed(1)}%)'),
            const SizedBox(height: 4),
            LinearProgressIndicator(value: list[i].value / list.first.value, minHeight: 16, color: colors[i % colors.length]),
          ])),
  ];
}

class ExpensePage extends StatelessWidget {
  final String id;
  const ExpensePage(this.id, {super.key});

  @override
  Widget build(BuildContext context) {
    final ref = userDoc().collection('expenses').doc(id);
    return StreamBuilder(
        stream: ref.snapshots(),
        builder: (c, s) {
          final m = s.data?.data();
          if (m == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));
          final e = Exp.fromMap(id, m);
          return Scaffold(
            appBar: AppBar(title: Text(e.name), actions: [IconButton(tooltip: 'Edit expense', icon: const Icon(Icons.edit), onPressed: () => editExpense(c, e))]),
            floatingActionButton: FloatingActionButton.extended(onPressed: () => addItem(c, e), icon: const Icon(Icons.add), label: const Text('Where money went')),
            body: page([
              heading('${rs(e.amount)} for ${e.days} day(s)'),
              Text('Daily limit: ${rs(e.perDay)}'),
              Text('Noted today: ${rs(e.notedToday)}'),
              Text('Not yet noted: ${rs(e.amount - e.noted)}'),
              Text(e.notedToday > e.perDay ? 'Status: Bad, over the limit' : 'Status: Good. Left today: ${rs(e.perDay - e.notedToday)}'),
              heading('Where your money goes'),
              ...spendChart(e.items),
              heading('All entries'),
              if (e.items.isEmpty) const Text('Nothing noted yet.'),
              for (var i = e.items.length - 1; i >= 0; i--)
                Card(
                    child: ListTile(
                        title: Text('${e.items[i].note}  ${rs(e.items[i].amount)}'),
                        subtitle: Text(day(e.items[i].date)),
                        trailing: IconButton(
                            tooltip: 'Delete entry',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => ref.set({'items': [...(m['items'] as List)]..removeAt(i)}, SetOptions(merge: true))))),
            ]),
          );
        });
  }
}

Widget categoryAvatar(String cat) {
  final i = max(0, categories.indexOf(cat));
  return CircleAvatar(backgroundColor: colors[i], foregroundColor: Colors.white, child: Icon(categoryIcons[i]));
}

Widget expenseTile(BuildContext c, Exp e) => Card(
    child: ListTile(
        onTap: () => Navigator.push(c, MaterialPageRoute(builder: (_) => ExpensePage(e.id))),
        leading: categoryAvatar(e.cat),
        title: Text('${e.name}  ${rs(e.amount)}', style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text('${e.cat}, from ${day(e.date)}\n${rs(e.perDay)} per day for ${e.days} day(s)'),
        trailing: IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                  context: c,
                  builder: (x) => AlertDialog(title: const Text('Delete this expense?'), actions: [
                        TextButton(onPressed: () => Navigator.pop(x), child: const Text('Keep')),
                        TextButton(onPressed: () => Navigator.pop(x, true), child: const Text('Delete')),
                      ]));
              if (ok == true) userDoc().collection('expenses').doc(e.id).delete();
            })));

List<Widget> breakdown(List<Exp> l) {
  final t = total(l);
  return [
    if (l.isEmpty) const Text('No expenses in this period yet.'),
    for (final m in byCategory(l).entries)
      Card(
          child: ListTile(
              leading: categoryAvatar(m.key),
              title: Text(m.key),
              subtitle: LinearProgressIndicator(value: m.value / t, minHeight: 8, borderRadius: BorderRadius.circular(4), color: colors[max(0, categories.indexOf(m.key))]),
              trailing: Text('${rs(m.value)} (${(m.value / t * 100).toStringAsFixed(1)}%)')))
  ];
}

class Home extends StatelessWidget {
  final Data d;
  const Home(this.d, {super.key});

  Future<void> setBudget(BuildContext context) async {
    var period = d.period;
    final amount = TextEditingController(text: d.budget > 0 ? d.budget.toString() : '');
    await showDialog(
        context: context,
        builder: (x) => StatefulBuilder(
            builder: (x, set) => AlertDialog(
                  title: const Text('Choose your budget'),
                  content: Column(mainAxisSize: MainAxisSize.min, children: [
                    SegmentedButton<String>(
                        showSelectedIcon: false,
                        segments: [for (final p in ['Daily', 'Weekly', 'Monthly']) ButtonSegment(value: p, label: Text(p))],
                        selected: {period},
                        onSelectionChanged: (s) => set(() => period = s.first)),
                    TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Budget (Rs.)')),
                  ]),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(x), child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () {
                          final a = double.tryParse(amount.text);
                          if (a == null || !a.isFinite || a <= 0) return say(context, 'Enter a budget above 0');
                          userDoc().set({'budget': a, 'period': period}, SetOptions(merge: true));
                          Navigator.pop(x);
                        },
                        child: const Text('Save budget')),
                  ],
                )));
  }

  @override
  Widget build(BuildContext context) {
    final colorsNow = d.used > 1
        ? [const Color(0xFFB3261E), const Color(0xFFE5695F)]
        : d.used >= .8
            ? [const Color(0xFFB85C00), const Color(0xFFF29F3D)]
            : [const Color(0xFF06241B), const Color(0xFF17765A)];
    const white = TextStyle(color: Colors.white, fontSize: 15);
    return page([
      heading('Welcome, ${d.name}'),
      Container(
          padding: const EdgeInsets.all(22),
          decoration: gradient(colorsNow[0], colorsNow[1]),
          child: Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, runSpacing: 16, children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${d.period} budget: ${rs(d.budget)}', style: white),
              Text(d.left < 0 ? 'Over by ${rs(-d.left)}' : '${rs(d.left)} left', style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.bold)),
              Text('Spent ${rs(d.spent)}', style: white),
              Text('${d.daysLeft} day(s) left, about ${rs(max(0, d.left) / d.daysLeft)} per day', style: white),
              const SizedBox(height: 10),
              FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: colorsNow[0]),
                  onPressed: () => setBudget(context),
                  icon: const Icon(Icons.tune),
                  label: const Text('Change budget')),
            ]),
            SizedBox(
                width: 130,
                height: 130,
                child: Stack(fit: StackFit.expand, children: [
                  CircularProgressIndicator(value: d.used.clamp(0, 1).toDouble(), strokeWidth: 14, color: Colors.white, backgroundColor: Colors.white24),
                  Center(child: Text('${(d.used * 100).toStringAsFixed(0)}%\nused', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold))),
                ])),
          ])),
      if (d.all.any((e) => e.activeToday)) todayCard(context, d.all.where((e) => e.activeToday).toList()),
      heading('Category summary'),
      ...breakdown(d.current),
      heading('Recent transactions'),
      for (final e in d.all.take(5)) expenseTile(context, e),
    ]);
  }
}

Widget todayCard(BuildContext context, List<Exp> list) {
  final limit = dayLimit(list), spent = daySpent(list);
  final good = spent <= limit;
  return Card(
      color: good ? Colors.green.shade50 : Colors.red.shade50,
      child: ListTile(
          title: Text('Today: ${good ? 'Good' : 'Bad, over the limit'}'),
          subtitle: Text('Daily limit ${rs(limit)}\nSpent ${rs(spent)}\n${good ? 'Left' : 'Over by'} ${rs((limit - spent).abs())}'),
          trailing: FilledButton(onPressed: () => checkIn(context, list), child: const Text('Add spending'))));
}

class History extends StatelessWidget {
  final Data d;
  const History(this.d, {super.key});
  @override
  Widget build(BuildContext context) => page([if (d.all.isEmpty) const Text('No expenses yet. Tap Add expense to record one.'), for (final e in d.all) expenseTile(context, e)]);
}

class Charts extends StatelessWidget {
  final Data d;
  const Charts(this.d, {super.key});
  @override
  Widget build(BuildContext context) {
    if (d.all.isEmpty) return page([const Text('Add an expense to see your charts.')]);
    final today = start('Daily');
    final daily = [for (var i = 29; i >= 0; i--) total(d.between(start('Daily', i), start('Daily', i - 1)))];
    final cats = byCategory(d.current);
    Widget box(Widget w) => Card(child: Padding(padding: const EdgeInsets.all(16), child: SizedBox(height: 240, child: w)));
    return page([
      banner(Icons.insights, 'Your money story', 'See where you spend the most and least'),
      heading('Where your money goes (all noted spending)'),
      ...spendChart(d.all.expand((e) => e.items)),
      heading('Spending by category (this period)'),
      if (cats.isNotEmpty)
        box(PieChart(PieChartData(sections: [
          for (final m in cats.entries)
            PieChartSectionData(value: m.value, color: colors[max(0, categories.indexOf(m.key))], radius: 70, title: '${(m.value / d.spent * 100).round()}%', titleStyle: const TextStyle(color: Colors.white))
        ]))),
      ...breakdown(d.current),
      heading('Last 7 days, oldest to today (${day(today)})'),
      box(BarChart(BarChartData(barGroups: [for (var i = 0; i < 7; i++) BarChartGroupData(x: i + 1, barRods: [BarChartRodData(toY: daily[23 + i], width: 18, color: colors[0])])]))),
      heading('30-day spending trend'),
      box(LineChart(LineChartData(minY: 0, lineBarsData: [LineChartBarData(color: colors[0], barWidth: 3, spots: [for (var i = 0; i < 30; i++) FlSpot(i + 1.0, daily[i])])]))),
    ]);
  }
}

class Reports extends StatelessWidget {
  final Data d;
  const Reports(this.d, {super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
      length: 3,
      child: Column(children: [
        const TabBar(tabs: [Tab(text: 'Daily'), Tab(text: 'Weekly'), Tab(text: 'Monthly')]),
        Expanded(child: TabBarView(children: [
          for (final p in ['Daily', 'Weekly', 'Monthly'])
            page([
              heading('Current: ${rs(total(d.between(start(p), start(p, -1))))}'),
              Text('Previous: ${rs(total(d.between(start(p, 1), start(p))))}'),
              ...breakdown(d.between(start(p), start(p, -1))),
              heading('Last 6 periods'),
              for (var i = 0; i < 6; i++) ListTile(title: Text('From ${day(start(p, i))}'), trailing: Text(rs(total(d.between(start(p, i), start(p, i - 1)))))),
            ])
        ])),
      ]));
}

class Profile extends StatelessWidget {
  final Data d;
  const Profile(this.d, {super.key});
  @override
  Widget build(BuildContext context) => page([
        banner(Icons.account_circle, d.name, 'Track your money, control your spending'),
        const SizedBox(height: 12),
        OutlinedButton(
            onPressed: () async {
              final r = await ask(context, 'Edit name', ['Name'], [d.name]);
              if (r != null && r[0].isNotEmpty) userDoc().set({'name': r[0]}, SetOptions(merge: true));
            },
            child: const Text('Edit name')),
        const SizedBox(height: 8),
        FilledButton.icon(onPressed: () => session.value = null, icon: const Icon(Icons.logout), label: const Text('Log out')),
      ]);
}

/// Add, change or remove any number of reminder times.
List<Widget> reminderSettings(BuildContext context, Data d) {
  final times = reminderTimes(d.user)..sort();
  TimeOfDay at(int t) => TimeOfDay(hour: t ~/ 60, minute: t % 60);
  Future<void> pick([int? i]) async {
    final t = await showTimePicker(context: context, initialTime: i == null ? TimeOfDay.now() : at(times[i]));
    if (t == null) return;
    final next = [...times];
    if (i != null) next.removeAt(i);
    final value = t.hour * 60 + t.minute;
    if (!next.contains(value)) next.add(value);
    userDoc().set({'times': next..sort()}, SetOptions(merge: true));
  }

  return [
    heading('Reminder times'),
    if (times.isEmpty) const Text('No reminders set.'),
    for (var i = 0; i < times.length; i++)
      ListTile(
          leading: const Icon(Icons.alarm),
          title: Text(at(times[i]).format(context)),
          onTap: () => pick(i),
          trailing: IconButton(
              tooltip: 'Remove reminder',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => userDoc().set({'times': [...times]..removeAt(i)}, SetOptions(merge: true)))),
    Wrap(spacing: 8, children: [
      FilledButton(onPressed: () => pick(), child: const Text('Add reminder')),
      OutlinedButton(onPressed: playAlarm, child: const Text('Test alarm sound')),
    ]),
    heading('Messages'),
  ];
}
