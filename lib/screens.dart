import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'db.dart';
import 'extras.dart';
import 'main.dart';
import 'report.dart';
import 'slip.dart';

Widget errorView(String error) => Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text('No access or no connection.\n$error'),
          TextButton(onPressed: FirebaseAuth.instance.signOut, child: const Text('Sign out')),
        ]),
      ),
    );

Widget hero(BuildContext context, String label, String value) => Glass(
      child: ListTile(
        contentPadding: const EdgeInsets.all(20),
        title: Text(label),
        subtitle: Text(value, style: Theme.of(context).textTheme.headlineLarge),
      ),
    );

Future<void> shareText(String text) => SharePlus.instance.share(ShareParams(text: text));

Widget shareButton(String label, VoidCallback onPressed) =>
    OutlinedButton.icon(onPressed: onPressed, icon: const Icon(Icons.share), label: Text(label));

String nameOf(Map<String, Map<String, dynamic>> m, String id) => m[id]?['name'] ?? 'Former member';

Widget avatar(String name) => CircleAvatar(
      backgroundColor: const [
        Color(0xFF4B2A99), Color(0xFF00695C), Color(0xFFAD1457), Color(0xFF1565C0), Color(0xFF8D4A00), Color(0xFF2E6B2F)
      ][name.hashCode % 6],
      foregroundColor: Colors.white,
      child: Text(name.isEmpty ? '?' : name[0].toUpperCase()),
    );

Widget status(bool ok, String yes, String no) => Builder(builder: (context) {
      final dark = Theme.of(context).brightness == Brightness.dark;
      final back = ok ? (dark ? 0xFF0F5C43 : 0xFFC8F2E0) : (dark ? 0xFF6B4A00 : 0xFFFFE7B0);
      final text = dark ? 0xFFFFFFFF : (ok ? 0xFF0B4A34 : 0xFF5A3B00);
      return Chip(
        label: Text(ok ? yes : no, style: TextStyle(color: Color(text))),
        backgroundColor: Color(back),
        side: BorderSide.none,
      );
    });

Widget empty(String text) => Glass(child: ListTile(leading: const Icon(Icons.inbox_outlined), title: Text(text)));

void saved(BuildContext context) =>
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved')));

Future<bool> confirm(BuildContext context, String title) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(title: Text(title), actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Yes')),
      ]),
    ) ??
    false;

void breakdown(BuildContext context, int rent, List<Map<String, dynamic>> expenses) {
  final share = settle({}, [for (final e in expenses) {...e, 'by': ''}])[me] ?? 0;
  final paid = expenses.where((e) => e['by'] == me).fold<int>(0, (a, e) => a + (e['cents'] as int));
  showModalBottomSheet(
    context: context,
    builder: (_) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final r in {'Rent': rent, 'Your share of shopping': share, 'You already paid': -paid, 'Total': rent + share - paid}.entries)
          ListTile(title: Text(r.key), trailing: Text(euro(r.value))),
      ]),
    ),
  );
}

class Dashboard extends StatelessWidget {
  final Map<String, Map<String, dynamic>> members;
  final int total;
  final List<String> tasks;
  final List<int> every;
  const Dashboard(this.members, this.total, this.tasks, this.every, {super.key});

  @override
  Widget build(BuildContext context) {
    final ids = members.keys.toList()..sort();
    final keys = [for (var t = 0; t < tasks.length; t++) doneKey(t, every[t])];
    return live(db.collection('done').where('week', whereIn: keys), (done) {
      return live(db.collection('expenses').where('month', isEqualTo: monthKey()), (docs) {
        return live(db.collection('notices').orderBy('at', descending: true).limit(20), (notes) {
        return monthRent(monthKey(), total, ids, (_, __, rent) {
        final list = [for (final d in docs) d.data()];
        final due = settle(rent, list)[me] ?? 0;
        final ticked = done.map((d) => d.data()['week']).toSet();
        final recent = [...docs]..sort((a, b) =>
            ((b['at'] as Timestamp?) ?? Timestamp.now()).compareTo((a['at'] as Timestamp?) ?? Timestamp.now()));
        return ListView(padding: const EdgeInsets.all(12), children: [
          Text('Hi ${nameOf(members, me)}', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          NoticeList(notes),
          InkWell(onTap: () => breakdown(context, rent[me] ?? 0, list), child: hero(context, 'You owe this month (tap for details)', euro(due))),
          for (var t = 0; t < tasks.length; t++)
            if (ids.contains(me))
              if (assignee(ids, t, every[t]) == me)
                Glass(child: ListTile(leading: const Icon(Icons.cleaning_services), title: Text(tasks[t]), subtitle: Text('${daysLeft(every[t])} days left'), trailing: status(ticked.contains(keys[t]), 'Done', 'Open')))
              else
                Glass(child: ListTile(leading: const Icon(Icons.schedule), title: Text(tasks[t]), subtitle: Text('Your next turn ${inDays(daysLeft(every[t]) + every[t] * ([for (var k = 1; k <= ids.length; k++) k].firstWhere((k) => assignee(ids, t, every[t], k) == me) - 1))}'))),
          Text('Latest slips', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (recent.isEmpty) empty('No slips yet. Add one on the Money tab.'),
          for (final d in recent.take(3))
            Glass(child: ListTile(leading: avatar(nameOf(members, d['by'])), title: Text(d['note']), trailing: Text(euro(d['cents'])), onTap: () => showSlip(context, d.id))),
        ]);
        });
        });
      });
    });
  }
}

/// Rent for one month: a closed month keeps its snapshot, otherwise the items the admin entered.
Widget monthRent(String month, int fallback, List<String> ids,
        Widget Function(bool closed, Map<String, int> items, Map<String, int> rent) build) =>
    StreamBuilder(
      stream: db.doc('months/$month').snapshots(),
      builder: (_, m) => StreamBuilder(
        stream: db.doc('rents/$month').snapshots(),
        builder: (_, r) => StreamBuilder(
          stream: db.doc('rents/default').snapshots(),
          builder: (_, d) {
          final c = m.data?.data();
          final items = Map<String, int>.from(c?['items'] ?? r.data?.data()?['items'] ?? d.data?.data()?['items'] ?? {'Rent': fallback});
          final rent = c?['rent'] != null
              ? Map<String, int>.from(c!['rent'])
              : splitRent(items.values.fold(0, (a, b) => a + b), ids);
          return build(c != null, items, rent);
        }),
      ),
    );

Future<void> notify(String text) => db.collection('notices').add({'text': text, 'at': FieldValue.serverTimestamp()});

Future<String?> ask(BuildContext context, String title, String initial) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: TextField(controller: c, minLines: 3, maxLines: 8),
      actions: [FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Text('Save'))],
    ),
  );
}

typedef Docs = List<QueryDocumentSnapshot<Map<String, dynamic>>>;

Widget live(Query<Map<String, dynamic>> q, Widget Function(Docs) build) => StreamBuilder(
      stream: q.snapshots(),
      builder: (_, s) {
        if (s.hasError) return errorView('${s.error}');
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        return build(s.data!.docs);
      },
    );

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  @override
  void initState() {
    super.initState();
    FirebaseMessaging.instance.requestPermission();
    FirebaseMessaging.instance.subscribeToTopic('all');
  }

  @override
  Widget build(BuildContext context) => Backdrop(child: live(db.collection('swaps').where('ok', isEqualTo: true), (swaps) {
        overrides.clear();
        for (final s in swaps) {
          overrides[s['a']] = s['to'];
          overrides[s['b']] = s['from'];
        }
        return live(db.collection('away'), (gone) {
        away
          ..clear()
          ..addAll([for (final g in gone) if ((g['until'] as int) >= dayNumber()) g.id]);
        return live(db.collection('members'), (docs) {
        weights
          ..clear()
          ..addAll({for (final d in docs) d.id: (d.data()['share'] ?? 100) as int});
        final members = {for (final d in docs) d.id: d.data()};
        final admin = members[me]?['admin'] == true;
        return StreamBuilder(
          stream: db.doc('settings/house').snapshots(),
          builder: (context, h) {
        if (h.hasError) return errorView('${h.error}');
        if (!h.hasData) return const Center(child: CircularProgressIndicator());
        final data = h.data!.data() ?? {};
        final total = (data['totalRent'] ?? 0) as int;
        final tasks = List<String>.from(data['tasks'] ?? defaultTasks);
        final saved = List<int>.from(data['every'] ?? const []);
        final every = [for (var t = 0; t < tasks.length; t++) t < saved.length ? saved[t] : 7];
        final pages = [Dashboard(members, total, tasks, every), Chores(members, tasks, every), Money(members, total), if (admin) Admin(members, total, tasks, every)];
        final i = tab < pages.length ? tab : 0;
        return Scaffold(
          appBar: AppBar(title: Text(['Home', 'Chores', 'Money', 'Admin'][i]), actions: [
            IconButton(tooltip: 'Our flat', icon: const Icon(Icons.home_work), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => FlatPage(members, tasks, every)))),
            IconButton(
              tooltip: 'Light or dark',
              icon: const Icon(Icons.brightness_6),
              onPressed: () => themeMode.value = Theme.of(context).brightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark,
            ),
            if (!FirebaseAuth.instance.currentUser!.isAnonymous) IconButton(tooltip: 'Sign out', icon: const Icon(Icons.logout), onPressed: FirebaseAuth.instance.signOut),
          ]),
          body: pages[i],
          floatingActionButton: i == 2
              ? FloatingActionButton.extended(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AddSlip(members))),
                  icon: const Icon(Icons.document_scanner),
                  label: const Text('Add slip'))
              : null,
          bottomNavigationBar: NavigationBar(
            selectedIndex: i,
            onDestinationSelected: (v) => setState(() => tab = v),
            destinations: [
              const NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
              const NavigationDestination(icon: Icon(Icons.cleaning_services), label: 'Chores'),
              const NavigationDestination(icon: Icon(Icons.euro), label: 'Money'),
              if (admin) const NavigationDestination(icon: Icon(Icons.admin_panel_settings), label: 'Admin'),
            ],
          ),
        );
      });
        });
        });
      }));
}

class Chores extends StatelessWidget {
  final Map<String, Map<String, dynamic>> members;
  final List<String> tasks;
  final List<int> every;
  const Chores(this.members, this.tasks, this.every, {super.key});

  @override
  Widget build(BuildContext context) {
    final ids = members.keys.toList()..sort();
    if (ids.isEmpty) return empty('No members yet.');
    final keys = [for (var t = 0; t < tasks.length; t++) doneKey(t, every[t])];
    return live(db.collection('done').where('week', whereIn: keys), (docs) {
      final done = docs.map((d) => d.data()['week']).toSet();
      String now(int t) => nameOf(members, assignee(ids, t, every[t]));
      String next(int t) => 'Next: ${nameOf(members, assignee(ids, t, every[t], 1))} ${inDays(daysLeft(every[t]))}';
      return ListView(padding: const EdgeInsets.all(12), children: [
        shareButton('Share chores', () => shareText([
              for (var t = 0; t < tasks.length; t++)
                '${tasks[t]}: ${now(t)}${done.contains(keys[t]) ? ' (done)' : ''}. ${next(t)}',
            ].join('\n'))),
        const SizedBox(height: 8),
        for (var t = 0; t < tasks.length; t++)
          Glass(
            child: CheckboxListTile(
              secondary: avatar(now(t)),
              title: Text(tasks[t]),
              subtitle: Text('${now(t)} · ${done.contains(keys[t]) ? 'Done' : 'Open'} · every ${every[t]} days\n${next(t)}'),
              isThreeLine: true,
              value: done.contains(keys[t]),
              onChanged: assignee(ids, t, every[t]) != me
                  ? null
                  : (v) {
                      final ref = db.doc('done/${keys[t]}');
                      v! ? ref.set({'week': keys[t], 'by': me, 'for': rota(ids, t, every[t])}) : ref.delete();
                    },
            ),
          ),
      ]);
    });
  }
}

/// Everyone sees only their own total here. Admin actions live in the Admin tab.
class Money extends StatefulWidget {
  final Map<String, Map<String, dynamic>> members;
  final int total;
  const Money(this.members, this.total, {super.key});
  @override
  State<Money> createState() => _MoneyState();
}

class _MoneyState extends State<Money> {
  int back = 0;

  @override
  Widget build(BuildContext context) {
    final members = widget.members;
    final now = DateTime.now();
    final month = monthKey(DateTime(now.year, now.month - back));
    final mine = db.collection('paid').where('month', isEqualTo: month).where('who', isEqualTo: me);
    return monthRent(month, widget.total, members.keys.toList(), (closed, items, rent) => live(mine, (paid) {
          return live(db.collection('expenses').where('month', isEqualTo: month), (docs) {
            final list = [for (final d in docs) d.data()];
            final names = {for (final k in members.keys) k: nameOf(members, k)};
            return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                IconButton(tooltip: 'Previous month', onPressed: () => setState(() => back++), icon: const Icon(Icons.chevron_left)),
                Text(closed ? '$month (closed)' : month),
                IconButton(tooltip: 'Next month', onPressed: back == 0 ? null : () => setState(() => back--), icon: const Icon(Icons.chevron_right)),
              ]),
              InkWell(onTap: () => breakdown(context, rent[me] ?? 0, list), child: hero(context, 'You pay (tap for details)', euro(settle(rent, list)[me] ?? 0))),
              Align(alignment: Alignment.centerLeft, child: status(paid.isNotEmpty, 'Paid', 'Unpaid')),
              const SizedBox(height: 8),
              Glass(child: Column(children: [for (final i in items.entries) ListTile(dense: true, title: Text(i.key), trailing: Text(euro(i.value)))])),
              if (paid.isEmpty) claimButton(month),
              shareButton('My PDF report', () => shareReport(month, names, items, rent, list, {if (paid.isNotEmpty) me}, only: me)),
              const SizedBox(height: 12),
              if (docs.isEmpty) empty('No slips for this month.'),
              for (final d in docs) slipTile(context, members, d, !closed && d['by'] == me),
            ]);
          });
        }));
  }
}

Widget slipTile(BuildContext context, Map<String, Map<String, dynamic>> members,
        QueryDocumentSnapshot<Map<String, dynamic>> d, bool canDelete) =>
    Glass(
      child: ListTile(
        leading: avatar(nameOf(members, d['by'])),
        title: Text(d['note']),
        subtitle: Text('${nameOf(members, d['by'])} · ${euro(d['cents'])}'),
        onTap: () => showSlip(context, d.id),
        onLongPress: canDelete ? () => editSlip(context, d) : null,
        trailing: !canDelete
            ? null
            : IconButton(
                tooltip: 'Delete slip',
                icon: const Icon(Icons.delete),
                onPressed: () async {
                  if (!await confirm(context, 'Delete this slip?')) return;
                  await (db.batch()..delete(d.reference)..delete(db.doc('slips/${d.id}'))).commit();
                  await logChange('Deleted slip ${d['note']} ${euro(d['cents'])}');
                }),
      ),
    );

Future<List<String>?> fields(BuildContext context, String title, Map<String, String> values) async {
  final c = [for (final v in values.values) TextEditingController(text: v)];
  final labels = values.keys.toList();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < c.length; i++) TextField(controller: c[i], decoration: InputDecoration(labelText: labels[i])),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
      ],
    ),
  );
  return ok == true ? [for (final x in c) x.text.trim()] : null;
}

class Admin extends StatefulWidget {
  final Map<String, Map<String, dynamic>> members;
  final int total;
  final List<String> tasks;
  final List<int> every;
  const Admin(this.members, this.total, this.tasks, this.every, {super.key});
  @override
  State<Admin> createState() => _AdminState();
}

class _AdminState extends State<Admin> {
  int ahead = 0;
  bool onlyThisMonth = false;

  Widget section(IconData icon, String title, List<Widget> children, {bool open = false}) => Glass(
        child: ExpansionTile(
          leading: Icon(icon),
          title: Text(title),
          initiallyExpanded: open,
          shape: const Border(),
          childrenPadding: const EdgeInsets.all(8),
          children: children,
        ),
      );

  Future<void> saveBills(String month, Map<String, int> items) async {
    final batch = db.batch();
    if (onlyThisMonth) {
      batch.set(db.doc('rents/$month'), {'items': items});
    } else {
      batch.set(db.doc('rents/default'), {'items': items});
      batch.delete(db.doc('rents/$month'));
    }
    await batch.commit();
    await logChange('Bills for $month: ${items.entries.map((e) => '${e.key} ${euro(e.value)}').join(', ')}');
    if (mounted) saved(context);
  }

  Future<void> editBill(String month, Map<String, int> items, [String? old]) async {
    final v = await fields(context, old == null ? 'Add bill' : 'Edit bill',
        {'Name': old ?? '', 'Amount per month in €': old == null ? '' : (items[old]! / 100).toStringAsFixed(2)});
    if (v == null) return;
    final amount = double.tryParse(v[1].replaceAll(',', '.'));
    if (v[0].isEmpty || amount == null || amount < 0 || (v[0] != old && items.containsKey(v[0]))) {
      if (mounted) await confirm(context, 'Not saved. Use a new name and a valid amount.');
      return;
    }
    await saveBills(month, {...items}..remove(old)..[v[0]] = (amount * 100).round());
  }

  Future<void> editMember(String id) async {
    final m = widget.members[id]!;
    final v = await fields(context, 'Edit member', {'Name': m['name'], 'Email for notices': m['email'] ?? (id.contains('@') ? id : ''), 'Rent share (100 = normal)': '${m['share'] ?? 100}'});
    if (v != null && v[0].isNotEmpty) {
      final share = int.tryParse(v[2]);
      if (share == null || share < 0) return;
      await db.doc('members/$id').update({'name': v[0], 'email': v[1], 'share': share});
      await logChange('Member ${v[0]}: rent share $share');
    }
  }

  Future<void> invite() async {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    final code = List.generate(8, (_) => chars[r.nextInt(chars.length)]).join();
    await db.doc('invites/$code').set({'at': FieldValue.serverTimestamp()});
    if (!mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Invite code'),
        content: SelectableText(code, style: Theme.of(context).textTheme.headlineMedium),
        actions: [shareButton('Share', () => shareText('Join our flat in the WG app. Your one-time code: $code'))],
      ),
    );
  }

  Future<void> chores(String title, List<String> values, Map<String, dynamic>? Function(List<String>) toData) async {
    final v = await fields(context, title, {for (var i = 0; i < values.length; i++) '${i + 1}. ${widget.tasks[i]}': values[i]});
    final data = v == null ? null : toData(v);
    if (data != null) await db.doc('settings/house').set(data, SetOptions(merge: true));
  }

  @override
  Widget build(BuildContext context) {
    final members = widget.members;
    final now = DateTime.now();
    final month = monthKey(DateTime(now.year, now.month + ahead));
    final names = {for (final k in members.keys) k: nameOf(members, k)};
    return monthRent(month, widget.total, members.keys.toList(), (closed, items, rent) => live(db.collection('paid').where('month', isEqualTo: month), (paidDocs) {
          return live(db.collection('expenses').where('month', isEqualTo: month), (docs) {
            final list = [for (final d in docs) d.data()];
            final due = settle(rent, list);
            final paid = paidDocs.map((d) => d['who']).toSet();
            return ListView(padding: const EdgeInsets.all(12), children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                IconButton(tooltip: 'Previous month', onPressed: () => setState(() => ahead--), icon: const Icon(Icons.chevron_left)),
                Text(closed ? '$month (closed)' : month),
                IconButton(tooltip: 'Next month', onPressed: ahead >= 1 ? null : () => setState(() => ahead++), icon: const Icon(Icons.chevron_right)),
              ]),
              section(Icons.receipt_long, 'Rent and bills', [
                if (!closed)
                  SwitchListTile(title: const Text('Change only this month'), value: onlyThisMonth, onChanged: (v) => setState(() => onlyThisMonth = v)),
                for (final i in items.entries)
                  ListTile(
                    title: Text(i.key),
                    subtitle: Text(euro(i.value)),
                    onTap: closed ? null : () => editBill(month, items, i.key),
                    trailing: closed
                        ? null
                        : IconButton(tooltip: 'Delete bill', icon: const Icon(Icons.delete), onPressed: () async {
                            if (await confirm(context, 'Delete ${i.key}?')) await saveBills(month, {...items}..remove(i.key));
                          }),
                  ),
                ListTile(title: const Text('Total'), trailing: Text(euro(items.values.fold(0, (a, b) => a + b)))),
                if (!closed) OutlinedButton(onPressed: () => editBill(month, items), child: const Text('Add bill')),
              ], open: true),
              section(Icons.payments, 'Payments', [
                for (final e in due.entries)
                  SwitchListTile(
                    title: Text(nameOf(members, e.key)),
                    subtitle: Text('${euro(e.value)} · ${paid.contains(e.key) ? 'Paid' : 'Unpaid'}'),
                    value: paid.contains(e.key),
                    onChanged: (v) {
                      final ref = db.doc('paid/${month}_${e.key}');
                      v ? ref.set({'month': month, 'who': e.key}) : ref.delete();
                      logChange('${nameOf(members, e.key)} marked ${v ? 'paid' : 'unpaid'} for $month');
                    },
                  ),
                shareButton('Remind to pay', () => notify('Reminder: please check the app and pay for $month.')),
                shareButton('Full PDF report', () => shareReport(month, names, items, rent, list, paid)),
                FilledButton(
                  onPressed: () async {
                    if (!await confirm(context, closed ? 'Reopen $month?' : 'Close $month?')) return;
                    final ref = db.doc('months/$month');
                    await logChange('${closed ? 'Reopened' : 'Closed'} $month');
                    if (closed) {
                      await ref.delete();
                    } else {
                      await ref.set({'closedAt': FieldValue.serverTimestamp(), 'rent': rent, 'items': items});
                      await notify('$month is closed. Open the app to see your amount.');
                    }
                  },
                  child: Text(closed ? 'Reopen month' : 'Close month'),
                ),
              ]),
              section(Icons.shopping_bag, 'All slips', [
                if (docs.isEmpty) const Text('No slips for this month.'),
                for (final d in docs) slipTile(context, members, d, !closed),
              ]),
              section(Icons.cleaning_services, 'Chores', [
                OutlinedButton(
                  onPressed: () => chores('Chore names', widget.tasks, (v) => v.any((x) => x.isEmpty) ? null : {'tasks': v}),
                  child: const Text('Edit names'),
                ),
                OutlinedButton(
                  onPressed: () => chores('Repeat every how many days?', [for (final n in widget.every) '$n'], (v) {
                    final n = [for (final x in v) int.tryParse(x) ?? 0];
                    return n.any((x) => x < 1 || x > 365) ? null : {'every': n};
                  }),
                  child: const Text('Edit frequency'),
                ),
              ]),
              section(Icons.group, 'Members', [
                for (final m in members.entries)
                  ListTile(
                    title: Text(m.value['name']),
                    subtitle: Text(m.value['email'] ?? (m.key.contains('@') ? m.key : 'Joined with code')),
                    onTap: () => editMember(m.key),
                    trailing: m.key == me
                        ? null
                        : IconButton(tooltip: 'Remove', icon: const Icon(Icons.person_remove), onPressed: () async {
                            if (await confirm(context, 'Remove ${m.value['name']}?')) await db.doc('members/${m.key}').delete();
                          }),
                  ),
                OutlinedButton(onPressed: invite, child: const Text('Invite member')),
              ]),
              section(Icons.savings, 'Confirmations, deposits, house info', [adminExtras(context, members)]),
              section(Icons.campaign, 'Messages', [
                FilledButton(
                  onPressed: () async {
                    final text = await ask(context, 'Message to everyone', '');
                    if (text != null && text.isNotEmpty) await notify(text);
                  },
                  child: const Text('Send a notice'),
                ),
              ]),
            ]);
          });
        }));
  }
}
