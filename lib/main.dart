import 'dart:async';
import 'local.dart';
import 'package:flutter/material.dart';
import 'common.dart';
import 'accounts.dart';
import 'money.dart';
import 'social.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await FirebaseFirestore.instance.load();
  runApp(MaterialApp(
    title: 'Student Expense Tracker',
    debugShowCheckedModeBanner: false,
    theme: appTheme(),
    home: ValueListenableBuilder<String?>(
      valueListenable: session,
      builder: (c, id, _) => id == null ? const Login() : Shell(key: ValueKey(id)),
    ),
  ));
}

const emerald = Color(0xFF06241B), gold = Color(0xFFD9B45B);

ThemeData appTheme() => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF12654B), primary: const Color(0xFF0F5C43)),
      scaffoldBackgroundColor: const Color(0xFFF8F5EC),
      appBarTheme: const AppBarThemeData(backgroundColor: emerald, foregroundColor: gold, titleTextStyle: TextStyle(color: gold, fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: 1)),
      cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 5,
          shadowColor: const Color(0x33000000),
          margin: const EdgeInsets.symmetric(vertical: 7),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: Color(0x55D9B45B)))),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(backgroundColor: gold, foregroundColor: emerald),
      navigationRailTheme: const NavigationRailThemeData(
          backgroundColor: emerald,
          indicatorColor: gold,
          selectedIconTheme: IconThemeData(color: emerald),
          unselectedIconTheme: IconThemeData(color: Colors.white70),
          selectedLabelTextStyle: TextStyle(color: gold, fontWeight: FontWeight.bold),
          unselectedLabelTextStyle: TextStyle(color: Colors.white70)),
    );

class Login extends StatefulWidget {
  const Login({super.key});
  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final name = TextEditingController(), pass = TextEditingController();
  bool hidden = true, creating = false;

  Future<void> submit() async {
    final shown = name.text.trim(), typed = shown.toLowerCase();
    if (typed.isEmpty || typed.contains('/') || typed == 'me') return say(context, 'Enter a valid name');
    final names = accounts.keys.toList();
    final i = names.indexWhere((n) => n.toLowerCase() == typed);
    final saved = FirebaseFirestore.instance.doc('accounts/$typed');
    final own = (await saved.snapshots().first).data();
    if (!mounted) return;
    if (creating) {
      if (i >= 0 || own != null) return say(context, 'That profile already exists. Log in instead.');
      if (pass.text.length < 4) return say(context, 'Use a password of at least 4 characters');
      await saved.set({'password': pass.text});
    } else {
      final expected = i >= 0 ? accounts[names[i]] : own?['password'];
      if (expected == null || expected != pass.text) return say(context, 'Wrong name or password');
    }
    final id = i == 0 ? 'me' : typed;
    final ref = FirebaseFirestore.instance.doc('users/$id');
    if ((await ref.snapshots().first).data()?['name'] == null) await ref.set({'name': i >= 0 ? names[i] : shown}, SetOptions(merge: true));
    session.value = id;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      body: Container(
          decoration: const BoxDecoration(gradient: LinearGradient(colors: [emerald, Color(0xFF17765A)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
          child: Center(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: Card(
                          child: Padding(
                              padding: const EdgeInsets.all(28),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                Center(child: Image.asset('assets/logo.png', width: 96, height: 96)),
                                const SizedBox(height: 14),
                                const Text('Student Expense Tracker', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                                const Text('Track Your Money, Control Your Spending.', textAlign: TextAlign.center),
                                const SizedBox(height: 18),
                                TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', prefixIcon: Icon(Icons.person))),
                                TextField(
                                    controller: pass,
                                    obscureText: hidden,
                                    onSubmitted: (_) => submit(),
                                    decoration: InputDecoration(labelText: 'Password', prefixIcon: const Icon(Icons.lock), suffixIcon: IconButton(icon: Icon(hidden ? Icons.visibility : Icons.visibility_off), onPressed: () => setState(() => hidden = !hidden)))),
                                const SizedBox(height: 22),
                                FilledButton(onPressed: submit, child: Text(creating ? 'Create profile and open' : 'Log in')),
                                TextButton(onPressed: () => setState(() => creating = !creating), child: Text(creating ? 'I already have a profile' : 'Create new profile')),
                              ]))))))));
}

class Splash extends StatelessWidget {
  const Splash({super.key});
  @override
  Widget build(BuildContext context) => const Scaffold(
      body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.account_balance_wallet, size: 72, color: Color(0xFF137A4B)),
        Text('Student Expense Tracker', style: TextStyle(fontSize: 24)),
        Text('Track Your Money, Control Your Spending.'),
        SizedBox(height: 24),
        CircularProgressIndicator(),
      ])));
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int tab = 0;
  final userStream = userDoc().snapshots();
  final expStream = userDoc().collection('expenses').orderBy('date', descending: true).snapshots();
  final groupStream = FirebaseFirestore.instance.collection('groups').where('uids', arrayContains: uid()).snapshots();

  Timer? timer;
  bool asking = false;

  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(seconds: 15), (_) => remind());
    Future.delayed(const Duration(seconds: 2), remind);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  /// Asks at the three chosen times, once each, while the app is open.
  Future<void> remind() async {
    if (!mounted || asking || ModalRoute.of(context)?.isCurrent != true) return;
    asking = true;
    try {
      final user = (await userStream.first).data() ?? {};
      final list = (await expStream.first).docs.map(Exp.from).where((e) => e.activeToday).toList();
      final now = DateTime.now();
      final passed = reminderTimes(user).where((t) => t <= now.hour * 60 + now.minute).toList()..sort();
      if (mounted && passed.isNotEmpty) {
        final key = '${now.year}-${now.month}-${now.day}-${passed.last}';
        if (user['asked'] != key) {
          userDoc().set({'asked': key}, SetOptions(merge: true));
          await checkIn(context, list, ring: true);
        }
      }
    } finally {
      asking = false;
    }
  }

  static const titles = ['Home', 'History', 'Charts', 'Groups', 'Reports', 'Savings goals', 'Alerts', 'Profile'];
  static const icons = [Icons.home, Icons.receipt_long, Icons.pie_chart, Icons.group, Icons.summarize, Icons.savings, Icons.notifications, Icons.person];

  @override
  Widget build(BuildContext context) => StreamBuilder(
      stream: userStream,
      builder: (c, u) => StreamBuilder(
          stream: expStream,
          builder: (c, e) {
            if (!u.hasData || !e.hasData) return const Splash();
            final data = Data(u.data!.data() ?? {}, e.data!.docs.map(Exp.from).toList());
            final pages = [
              Home(data), History(data), Charts(data), Groups(groupStream, data.name),
              Reports(data), const Goals(), Alerts(data, groupStream), Profile(data),
            ];
            final wide = MediaQuery.sizeOf(context).width >= 800;
            return Scaffold(
              appBar: AppBar(title: Text(titles[tab]), actions: [
                TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: gold),
                    onPressed: () => session.value = null,
                    icon: const Icon(Icons.switch_account),
                    label: const Text('Switch profile')),
              ]),
              body: Row(children: [
                if (wide)
                  SingleChildScrollView(child: SizedBox(height: MediaQuery.sizeOf(context).height > 690 ? MediaQuery.sizeOf(context).height - 60 : 630, child: NavigationRail(
                    extended: true,
                    selectedIndex: tab,
                    onDestinationSelected: (i) => setState(() => tab = i),
                    destinations: [for (var i = 0; i < 8; i++) NavigationRailDestination(icon: Icon(icons[i]), label: Text(titles[i]))],
                  ))),
                Expanded(child: pages[tab]),
              ]),
              floatingActionButton: tab < 2
                  ? FloatingActionButton.extended(onPressed: () => editExpense(context), icon: const Icon(Icons.add), label: const Text('Add expense'))
                  : null,
              bottomNavigationBar: wide
                  ? null
                  : NavigationBar(
                      selectedIndex: tab < 4 ? tab : 4,
                      onDestinationSelected: (i) async {
                        if (i < 4) return setState(() => tab = i);
                        final picked = await showModalBottomSheet<int>(
                            context: context,
                            builder: (c) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  for (var j = 4; j < 8; j++) ListTile(leading: Icon(icons[j]), title: Text(titles[j]), onTap: () => Navigator.pop(c, j))
                                ])));
                        if (picked != null && mounted) setState(() => tab = picked);
                      },
                      destinations: [
                        for (var i = 0; i < 4; i++) NavigationDestination(icon: Icon(icons[i]), label: titles[i]),
                        const NavigationDestination(icon: Icon(Icons.more_horiz), label: 'More'),
                      ],
                    ),
            );
          }));
}

