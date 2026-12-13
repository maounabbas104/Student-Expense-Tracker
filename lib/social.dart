import 'local.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'common.dart';
import 'money.dart';

typedef Snap = Stream<QuerySnapshot<Map<String, dynamic>>>;

Map<String, double> balances(List<QueryDocumentSnapshot<Map<String, dynamic>>> bills) {
  final m = <String, double>{};
  for (final b in bills) {
    final payer = b['payer'] as String;
    final paid = b['paid'] as Map? ?? {};
    (b['shares'] as Map).forEach((k, v) {
      if (k == payer || paid[k] == true) return;
      m[k] = (m[k] ?? 0) - (v as num);
      m[payer] = (m[payer] ?? 0) + v;
    });
  }
  return m;
}

/// A tidy message about one bill, ready to paste into WhatsApp.
String billMessage(String group, QueryDocumentSnapshot<Map<String, dynamic>> b) {
  final payer = b['payer'] as String;
  final paid = b['paid'] as Map? ?? {};
  final shares = (b['shares'] as Map).entries.where((e) => e.value > 0).toList();
  var pending = 0.0;
  final lines = <String>[];
  for (var i = 0; i < shares.length; i++) {
    final name = shares[i].key, amount = shares[i].value as num;
    final done = name == payer || paid[name] == true;
    if (!done) pending += amount;
    lines.add('${i + 1}. $name: ${rs(amount)} - ${done ? 'Paid \u2705' : 'Pending \u23F3'}');
  }
  return [
    '*${b['title']}* ($group)',
    'Date: ${day((b['date'] as Timestamp).toDate())}',
    'Total bill: ${rs(b['total'])}',
    'Total members: ${shares.length}',
    'Paid by: $payer',
    '',
    ...lines,
    '',
    pending > 0 ? 'Still pending: ${rs(pending)}. Please send your share to $payer.' : 'Everyone has paid. Thank you!',
  ].join('\n');
}

class Groups extends StatelessWidget {
  final Snap stream;
  final String name;
  const Groups(this.stream, this.name, {super.key});

  Future<void> create(BuildContext context) async {
    final r = await ask(context, 'New hostel group', ['Group name']);
    if (r == null || r[0].isEmpty) return;
    FirebaseFirestore.instance.collection('groups').add({'name': r[0], 'uids': [uid()], 'members': [name], 'ids': {uid(): name}});
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
      stream: stream,
      builder: (c, s) => page([
            banner(Icons.groups, 'Hostel groups', 'Split bills and see who has paid'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              FilledButton(onPressed: () => create(context), child: const Text('Create group')),
            ]),
            for (final g in s.data?.docs ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              Card(child: ListTile(leading: avatar(g['name']), trailing: const Icon(Icons.chevron_right), title: Text(g['name']), subtitle: Text((g['members'] as List).join(', ')), onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => GroupPage(g.id))))),
          ]));
}

class GroupPage extends StatelessWidget {
  final String id;
  const GroupPage(this.id, {super.key});

  Future<void> rename(BuildContext context, DocumentSnapshot<Map<String, dynamic>> g, List<QueryDocumentSnapshot<Map<String, dynamic>>> bills, String old) async {
    final r = await ask(context, 'Rename roommate', ['Name'], [old]);
    if (r == null || r[0].isEmpty || r[0] == old) return;
    final members = List<String>.from(g['members']);
    if (members.contains(r[0])) {
      if (context.mounted) say(context, 'That name is already in the group');
      return;
    }
    String f(String n) => n == old ? r[0] : n;
    g.reference.update({'members': [for (final m in members) f(m)], 'ids': {for (final e in (g['ids'] as Map).entries) e.key: f(e.value)}});
    for (final b in bills) {
      b.reference.update({
        'payer': f(b['payer']),
        'shares': {for (final e in (b['shares'] as Map).entries) f(e.key): e.value},
        'paid': {for (final e in (b['paid'] as Map? ?? {}).entries) f(e.key): e.value},
      });
    }
  }

  Future<void> remove(BuildContext context, DocumentSnapshot<Map<String, dynamic>> g, List<QueryDocumentSnapshot<Map<String, dynamic>>> bills, String name) async {
    if (name == (g['ids'] as Map)[uid()]) return say(context, 'You cannot remove yourself');
    if (bills.any((b) => b['payer'] == name || ((b['shares'] as Map)[name] ?? 0) > 0)) return say(context, 'Edit or delete their bills first');
    if (await sure(context, 'Remove $name?')) {
      g.reference.update({'members': List<String>.from(g['members'])..remove(name)});
    }
  }

  Widget billCard(BuildContext context, String group, QueryDocumentSnapshot<Map<String, dynamic>> b, List<String> members) {
    final payer = b['payer'] as String;
    final paid = b['paid'] as Map? ?? {};
    final shares = (b['shares'] as Map).entries.where((e) => e.value > 0).toList();
    final waiting = shares.where((e) => e.key != payer && paid[e.key] != true).length;
    final message = billMessage(group, b);
    Future<void> copy() async {
      await Clipboard.setData(ClipboardData(text: message));
      if (context.mounted) say(context, 'Message copied. Paste it in your group chat.');
    }

    return Card(
        child: ExpansionTile(
            leading: CircleAvatar(backgroundColor: waiting == 0 ? Colors.green : Colors.orange, foregroundColor: Colors.white, child: Icon(waiting == 0 ? Icons.check : Icons.receipt_long)),
            title: Text('${b['title']}  ${rs(b['total'])}', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(waiting == 0 ? 'All paid' : '$waiting pending'),
            childrenPadding: const EdgeInsets.all(12),
            children: [
          Row(children: [
            Expanded(child: LinearProgressIndicator(value: shares.isEmpty ? 1 : (shares.length - waiting) / shares.length, minHeight: 10, borderRadius: BorderRadius.circular(5))),
            const SizedBox(width: 12),
            Text('${shares.length - waiting} of ${shares.length} paid'),
          ]),
          for (final e in shares)
            SwitchListTile(
                secondary: avatar('${e.key}'),
                title: Text('${e.key}: ${rs(e.value)}'),
                subtitle: Text(e.key == payer ? 'Paid the bill' : paid[e.key] == true ? 'Paid' : 'Pending',
                    style: TextStyle(color: e.key == payer || paid[e.key] == true ? Colors.green.shade800 : Colors.orange.shade900)),
                value: e.key == payer || paid[e.key] == true,
                onChanged: e.key == payer ? null : (v) => b.reference.update({'paid': {...paid, e.key: v}})),
          Container(
              width: double.infinity,
              margin: const EdgeInsets.symmetric(vertical: 10),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: const Color(0xFFDCF8C6), borderRadius: BorderRadius.circular(18)),
              child: Text(message)),
          FilledButton.icon(onPressed: copy, icon: const Icon(Icons.copy), label: const Text('Copy message')),
          Wrap(spacing: 8, children: [
            TextButton.icon(onPressed: () => addBill(context, members, b), icon: const Icon(Icons.edit), label: const Text('Edit bill or money')),
            TextButton.icon(
                onPressed: () async {
                  if (await sure(context, 'Delete this bill?')) b.reference.delete();
                },
                icon: const Icon(Icons.delete),
                label: const Text('Delete bill')),
          ]),
        ]));
  }

  Future<void> addBill(BuildContext context, List<String> members, [QueryDocumentSnapshot<Map<String, dynamic>>? old]) async {
    final before = old?['shares'] as Map? ?? {};
    final title = TextEditingController(text: old?['title']), amount = TextEditingController(text: old == null ? '' : '${old['total']}');
    final custom = {for (final m in members) m: TextEditingController(text: '${before[m] ?? 0}')};
    String payer = old != null && members.contains(old['payer']) ? old['payer'] : members.first;
    var equal = before.values.every((v) => (v - before.values.first).abs() < .01);
    await showDialog(
        context: context,
        builder: (x) => StatefulBuilder(
            builder: (x, set) => AlertDialog(
                  title: Text(old == null ? 'Shared expense' : 'Edit bill'),
                  content: SizedBox(width: 360, child: SingleChildScrollView(child: Column(children: [
                    TextField(controller: title, decoration: const InputDecoration(labelText: 'What was it for? (e.g. Lunch)')),
                    TextField(controller: amount, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Total (Rs.)')),
                    DropdownButtonFormField<String>(initialValue: payer, decoration: const InputDecoration(labelText: 'Paid by'), items: [for (final m in members) DropdownMenuItem(value: m, child: Text(m))], onChanged: (v) => payer = v!),
                    SwitchListTile(title: const Text('Split equally'), value: equal, onChanged: (v) => set(() => equal = v)),
                    if (!equal) for (final m in members) TextField(controller: custom[m], keyboardType: TextInputType.number, decoration: InputDecoration(labelText: "$m's share")),
                  ]))),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(x), child: const Text('Cancel')),
                    FilledButton(
                        onPressed: () {
                          final t = double.tryParse(amount.text);
                          if (t == null || !t.isFinite || t <= 0) return say(context, 'Enter a total above 0');
                          final shares = {for (final m in members) m: equal ? t / members.length : double.tryParse(custom[m]!.text) ?? 0.0};
                          final sum = shares.values.fold(0.0, (a, b) => a + b);
                          if (shares.values.any((v) => v < 0) || (sum - t).abs() > .01) return say(context, 'Shares must add up to ${rs(t)}');
                          final paid = old?['paid'] as Map? ?? {};
                          FirebaseFirestore.instance.collection('groups/$id/bills').doc(old?.id).set({
                            'paid': {for (final m in members) if (paid[m] == true && before[m] == shares[m]) m: true},'title': title.text.trim().isEmpty ? 'Shared expense' : title.text.trim(), 'total': t, 'payer': payer, 'shares': shares, 'date': old?['date'] ?? Timestamp.now()});
                          Navigator.pop(x);
                        },
                        child: const Text('Save bill')),
                  ],
                )));
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
      stream: FirebaseFirestore.instance.doc('groups/$id').snapshots(),
      builder: (c, g) => StreamBuilder(
          stream: FirebaseFirestore.instance.collection('groups/$id/bills').orderBy('date', descending: true).snapshots(),
          builder: (c, b) {
            if (!g.hasData || !b.hasData) return const Scaffold(body: Center(child: CircularProgressIndicator()));
            final members = List<String>.from(g.data!['members']);
            final bal = balances(b.data!.docs);
            return Scaffold(
              appBar: AppBar(title: Text(g.data!['name'])),
              floatingActionButton: FloatingActionButton.extended(onPressed: () => addBill(context, members), label: const Text('Add shared expense')),
              body: page([
                banner(Icons.restaurant, g.data!['name'], '${members.length} members'),
                TextButton(
                    onPressed: () async {
                      final r = await ask(context, 'Add roommate', ['Name']);
                      if (r != null && r[0].isNotEmpty) g.data!.reference.update({'members': FieldValue.arrayUnion([r[0]])});
                    },
                    child: const Text('Add roommate')),
                heading('Roommates'),
                for (final m in members)
                  ListTile(
                      leading: avatar(m),
                      title: Text(m),
                      subtitle: Text('Contributed ${rs(b.data!.docs.where((x) => x['payer'] == m).fold(0.0, (a, x) => a + (x['total'] as num)))}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text((bal[m] ?? 0).abs() < .01 ? 'Settled' : bal[m]! > 0 ? 'Gets ${rs(bal[m]!)}' : 'Owes ${rs(-bal[m]!)}'),
                        IconButton(tooltip: 'Rename', icon: const Icon(Icons.edit), onPressed: () => rename(context, g.data!, b.data!.docs, m)),
                        IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: () => remove(context, g.data!, b.data!.docs, m)),
                      ])),
                heading('Shared history'),
                for (final x in b.data!.docs) billCard(context, g.data!['name'], x, members),
              ]),
            );
          }));
}

class Goals extends StatefulWidget {
  const Goals({super.key});
  @override
  State<Goals> createState() => _GoalsState();
}

class _GoalsState extends State<Goals> {
  final col = userDoc().collection('goals');
  late final stream = col.snapshots();

  Future<void> edit([QueryDocumentSnapshot<Map<String, dynamic>>? g]) async {
    final r = await ask(context, 'Savings goal', ['Goal', 'Target (Rs.)', 'Saved so far (Rs.)'], g == null ? null : [g['name'], '${g['target']}', '${g['saved']}']);
    if (r == null) return;
    final t = double.tryParse(r[1]), s = double.tryParse(r[2]);
    if (r[0].isEmpty || t == null || s == null || t <= 0 || s < 0) {
      if (mounted) say(context, 'Enter a name, a target above 0 and savings of 0 or more');
      return;
    }
    (g == null ? col.doc() : col.doc(g.id)).set({'name': r[0], 'target': t, 'saved': s});
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
      stream: stream,
      builder: (c, s) => page([
            banner(Icons.savings, 'Savings goals', 'Small savings add up'),
            const SizedBox(height: 8),
            FilledButton.icon(onPressed: () => edit(), icon: const Icon(Icons.add), label: const Text('Add goal')),
            for (final g in s.data?.docs ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              Card(
                  child: ListTile(
                      onTap: () => edit(g),
                      leading: const CircleAvatar(backgroundColor: Colors.amber, foregroundColor: Colors.white, child: Icon(Icons.flag)),
                      title: Text(g['name']),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${rs(g['saved'])} of ${rs(g['target'])}'),
                        LinearProgressIndicator(value: (g['saved'] / g['target']).clamp(0, 1).toDouble(), minHeight: 10),
                      ]),
                      trailing: IconButton(tooltip: 'Delete goal', icon: const Icon(Icons.delete_outline), onPressed: () => col.doc(g.id).delete()))),
          ]));
}

class Alerts extends StatelessWidget {
  final Data d;
  final Snap groups;
  const Alerts(this.d, this.groups, {super.key});

  Widget note(String t) => Card(child: ListTile(leading: const CircleAvatar(backgroundColor: Colors.orange, foregroundColor: Colors.white, child: Icon(Icons.notifications_active)), title: Text(t)));

  @override
  Widget build(BuildContext context) => StreamBuilder(
      stream: groups,
      builder: (c, s) => page([
            banner(Icons.alarm, 'Alerts', 'Reminders and budget warnings'),
            ...reminderSettings(context, d),
            if (d.budget <= 0) note('Set a budget on the Home screen to get alerts.'),
            if (d.used > 1) note('You have exceeded your budget by ${rs(-d.left)}.')
            else if (d.used >= .95) note('Your budget is almost finished.')
            else if (d.used >= .8) note('80% of your budget has been spent.'),
            if (start(d.period) == start('Daily')) note('A new ${d.period.toLowerCase()} budget period began today.'),
            for (final g in s.data?.docs ?? <QueryDocumentSnapshot<Map<String, dynamic>>>[])
              StreamBuilder(
                  stream: g.reference.collection('bills').snapshots(),
                  builder: (c, b) {
                    final me = (g['ids'] as Map)[uid()];
                    final v = b.hasData ? balances(b.data!.docs)[me] ?? 0 : 0;
                    return v < -.01 ? note('Pending in ${g['name']}: you owe ${rs(-v)}.') : const SizedBox();
                  }),
          ]));
}
