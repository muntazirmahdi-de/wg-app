import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'db.dart';
import 'main.dart';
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
      backgroundColor: Colors.primaries[name.hashCode % Colors.primaries.length].shade700,
      foregroundColor: Colors.white,
      child: Text(name.isEmpty ? '?' : name[0].toUpperCase()),
    );

Widget status(bool ok, String yes, String no) => Chip(
    label: Text(ok ? yes : no), backgroundColor: (ok ? Colors.green : Colors.amber).withValues(alpha: 0.3));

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
  const Dashboard(this.members, this.total, this.tasks, {super.key});

  @override
  Widget build(BuildContext context) {
    final week = weekNumber();
    final ids = members.keys.toList()..sort();
    return live(db.collection('done').where('week', isEqualTo: week), (done) {
      return live(db.collection('expenses').where('month', isEqualTo: monthKey()), (docs) {
        final list = [for (final d in docs) d.data()];
        final rent = splitRent(total, ids);
        final due = settle(rent, list)[me] ?? 0;
        final ticked = done.map((d) => d.data()['task']).toSet();
        final recent = [...docs]..sort((a, b) =>
            ((b['at'] as Timestamp?) ?? Timestamp.now()).compareTo((a['at'] as Timestamp?) ?? Timestamp.now()));
        return ListView(padding: const EdgeInsets.all(12), children: [
          Text('Hi ${nameOf(members, me)}', style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          InkWell(onTap: () => breakdown(context, rent[me] ?? 0, list), child: hero(context, 'You owe this month (tap for details)', euro(due))),
          for (var t = 0; t < tasks.length; t++)
            if (ids.isNotEmpty && ids[(t + week) % ids.length] == me)
              Glass(child: ListTile(leading: const Icon(Icons.cleaning_services), title: Text(tasks[t]), trailing: status(ticked.contains(t), 'Done', 'Open'))),
          Text('Latest slips', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (recent.isEmpty) empty('No slips yet. Add one on the Money tab.'),
          for (final d in recent.take(3))
            Glass(child: ListTile(leading: avatar(nameOf(members, d['by'])), title: Text(d['note']), trailing: Text(euro(d['cents'])), onTap: () => showSlip(context, d.id))),
        ]);
      });
    });
  }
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
  Widget build(BuildContext context) => Backdrop(child: live(db.collection('members'), (docs) {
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
        final pages = [Dashboard(members, total, tasks), Chores(members, tasks), Money(members, total), if (admin) Admin(members, total, tasks)];
        final i = tab < pages.length ? tab : 0;
        return Scaffold(
          appBar: AppBar(title: Text(['Home', 'Chores', 'Money', 'Admin'][i]), actions: [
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
      }));
}

class Chores extends StatelessWidget {
  final Map<String, Map<String, dynamic>> members;
  final List<String> tasks;
  const Chores(this.members, this.tasks, {super.key});
  @override
  Widget build(BuildContext context) {
    final ids = members.keys.toList()..sort();
    final week = weekNumber();
    return live(db.collection('done').where('week', isEqualTo: week), (docs) {
      final done = docs.map((d) => d.data()['task']).toSet();
      final mine = [
        for (var t = 0; t < tasks.length; t++)
          if (ids.isNotEmpty && ids[(t + week) % ids.length] == me) tasks[t]
      ];
      return ListView(padding: const EdgeInsets.all(12), children: [
        hero(context, 'Your task this week', mine.isEmpty ? 'Nothing' : mine.join(', ')),
        if (ids.isNotEmpty)
          shareButton('Share this week', () => shareText([
                'Chores this week:',
                for (var t = 0; t < tasks.length; t++)
                  '${tasks[t]}: ${members[ids[(t + week) % ids.length]]!['name']}${done.contains(t) ? ' (done)' : ''}',
              ].join('\n'))),
        for (var t = 0; t < tasks.length; t++)
          if (ids.isNotEmpty)
            Glass(
              child: CheckboxListTile(
                secondary: avatar(members[ids[(t + week) % ids.length]]!['name']),
                title: Text(tasks[t]),
                subtitle: Text('${members[ids[(t + week) % ids.length]]!['name']} · ${done.contains(t) ? 'Done' : 'Open'}'),
                value: done.contains(t),
                onChanged: ids[(t + week) % ids.length] != me
                    ? null
                    : (v) {
                        final ref = db.doc('done/${week}_$t');
                        v! ? ref.set({'week': week, 'task': t, 'by': me}) : ref.delete();
                      },
              ),
            ),
      ]);
    });
  }
}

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
    final admin = members[me]?['admin'] == true;
    return StreamBuilder(
      stream: db.doc('months/$month').snapshots(),
      builder: (context, m) => live(db.collection('paid').where('month', isEqualTo: month), (paidDocs) {
        return live(db.collection('expenses').where('month', isEqualTo: month), (docs) {
          final closed = m.data?.data();
          final rent = closed?['rent'] != null
              ? Map<String, int>.from(closed!['rent'])
              : splitRent(widget.total, members.keys.toList());
          final list = [for (final d in docs) d.data()];
          final due = settle(rent, list);
          final paidIds = paidDocs.map((d) => d['who']).toSet();
          return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              IconButton(tooltip: 'Previous month', onPressed: () => setState(() => back++), icon: const Icon(Icons.chevron_left)),
              Text(closed == null ? month : '$month (closed)'),
              IconButton(tooltip: 'Next month', onPressed: back == 0 ? null : () => setState(() => back--), icon: const Icon(Icons.chevron_right)),
            ]),
            InkWell(onTap: () => breakdown(context, rent[me] ?? 0, list), child: hero(context, 'You pay (tap for details)', euro(due[me] ?? 0))),
            for (final e in due.entries)
              Glass(
                child: ListTile(
                  leading: avatar(nameOf(members, e.key)),
                  title: Text(nameOf(members, e.key)),
                  subtitle: Text(euro(e.value)),
                  trailing: status(paidIds.contains(e.key), 'Paid', 'Unpaid'),
                  onTap: !admin
                      ? null
                      : () {
                          final ref = db.doc('paid/${month}_${e.key}');
                          paidIds.contains(e.key) ? ref.delete() : ref.set({'month': month, 'who': e.key});
                        },
                ),
              ),
            shareButton('Share summary', () => shareText([
                  'To pay for $month:',
                  for (final e in due.entries) '${nameOf(members, e.key)}: ${euro(e.value)}${paidIds.contains(e.key) ? ' (paid)' : ''}',
                ].join('\n'))),
        shareButton('Export spreadsheet (CSV)', () {
          String cell(Object? v) => '"${'$v'.replaceAll('"', '""')}"';
          final rows = [
            ['Type', 'Name', 'Note', 'EUR'],
            for (final e in due.entries) ['To pay', members[e.key]?['name'] ?? 'Former member', month, (e.value / 100).toStringAsFixed(2)],
            for (final d in docs) ['Slip', members[d['by']]?['name'] ?? 'Former member', d['note'], (d['cents'] / 100).toStringAsFixed(2)],
          ];
          final csv = rows.map((r) => r.map(cell).join(',')).join('\r\n');
          SharePlus.instance.share(ShareParams(
            files: [XFile.fromData(utf8.encode('\uFEFF$csv'), mimeType: 'text/csv')],
            fileNameOverrides: ['wg-$month.csv'],
          ));
        }),
        for (final e in due.entries)
          Glass(child: ListTile(title: Text(members[e.key]?['name'] ?? e.key), trailing: Text(euro(e.value)))),
            const SizedBox(height: 16),
            if (docs.isEmpty) empty('No slips for this month.'),
            for (final d in docs)
              Glass(
                child: ListTile(
                  leading: avatar(nameOf(members, d['by'])),
                  title: Text(d['note']),
                  subtitle: Text('${nameOf(members, d['by'])} · ${euro(d['cents'])}'),
                  onTap: () => showSlip(context, d.id),
                  trailing: closed != null || (d['by'] != me && !admin)
                      ? null
                      : IconButton(
                          tooltip: 'Delete slip',
                          icon: const Icon(Icons.delete),
                          onPressed: () async {
                            if (!await confirm(context, 'Delete this slip?')) return;
                            await (db.batch()..delete(d.reference)..delete(db.doc('slips/${d.id}'))).commit();
                          },
                        ),
                ),
              ),
          ]);
        });
      }),
    );
  }
}

class Admin extends StatelessWidget {
  final Map<String, Map<String, dynamic>> members;
  final int total;
  final List<String> tasks;
  const Admin(this.members, this.total, this.tasks, {super.key});

  Future<void> form(BuildContext context, String title, List<String> labels, List<String> values,
      Map<String, dynamic>? Function(List<String>) toData) async {
    final c = [for (final v in values) TextEditingController(text: v)];
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < c.length; i++)
              TextField(controller: c[i], decoration: InputDecoration(labelText: labels[i])),
          ]),
        ),
        actions: [FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save'))],
      ),
    );
    final data = ok == true ? toData([for (final x in c) x.text.trim()]) : null;
    if (data == null) return;
    await db.doc('settings/house').set(data, SetOptions(merge: true));
    if (context.mounted) saved(context);
  }

  Future<void> rename(BuildContext context, String id) async {
    final name = TextEditingController(text: members[id]?['name']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Edit name'),
        content: TextField(controller: name),
        actions: [FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) await db.doc('members/$id').update({'name': name.text.trim()});
  }

  Future<void> invite(BuildContext context) async {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    final code = List.generate(8, (_) => chars[r.nextInt(chars.length)]).join();
    await db.doc('invites/$code').set({'at': FieldValue.serverTimestamp()});
    if (!context.mounted) return;
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Invite code'),
        content: SelectableText(code, style: Theme.of(context).textTheme.headlineMedium),
        actions: [shareButton('Share', () => shareText('Join our flat in the WG app. Your one-time code: $code'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        hero(context, 'Total rent per month', euro(total)),
        FilledButton(
          onPressed: () => form(context, 'Total rent', ['Total in €'], [(total / 100).toStringAsFixed(2)], (v) {
            final n = double.tryParse(v[0].replaceAll(',', '.'));
            return n == null || n < 0 ? null : {'totalRent': (n * 100).round()};
          }),
          child: const Text('Edit total rent'),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => form(context, 'Chore names', [for (var i = 0; i < tasks.length; i++) 'Chore ${i + 1}'], tasks,
              (v) => v.any((x) => x.isEmpty) ? null : {'tasks': v}),
          child: const Text('Edit chore names'),
        ),
        const SizedBox(height: 12),
        for (final m in members.entries)
          Glass(
            child: ListTile(
              title: Text(m.value['name']),
              subtitle: Text('${m.key.contains('@') ? m.key : 'Joined with code'}\nRent ${euro(splitRent(total, members.keys.toList())[m.key]!)}'),
              isThreeLine: true,
              onTap: () => rename(context, m.key),
              trailing: m.key == me
                  ? null
                  : IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete), onPressed: () async {
                      if (await confirm(context, 'Remove ${m.value['name']}?')) await db.doc('members/${m.key}').delete();
                    }),
            ),
          ),
        OutlinedButton(onPressed: () => invite(context), child: const Text('Invite member')),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            final month = monthKey();
            final yes = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: Text('Close $month?'),
                content: const Text('No more slips can be added for this month.'),
                actions: [FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Close month'))],
              ),
            );
            if (yes == true) await db.doc('months/$month').set({'closedAt': FieldValue.serverTimestamp(), 'rent': splitRent(total, members.keys.toList())});
          },
          child: const Text('Close this month'),
        ),
      ]);
}
