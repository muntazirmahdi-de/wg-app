import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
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
        final pages = [Chores(members, tasks), Money(members, total), if (admin) Admin(members, total, tasks)];
        final i = tab < pages.length ? tab : 0;
        return Scaffold(
          appBar: AppBar(title: Text(['Chores', 'Money', 'Admin'][i]), actions: [
            IconButton(
              tooltip: 'Light or dark',
              icon: const Icon(Icons.brightness_6),
              onPressed: () => themeMode.value = Theme.of(context).brightness == Brightness.dark ? ThemeMode.light : ThemeMode.dark,
            ),
            IconButton(tooltip: 'Sign out', icon: const Icon(Icons.logout), onPressed: FirebaseAuth.instance.signOut),
          ]),
          body: pages[i],
          floatingActionButton: i == 1
              ? FloatingActionButton.extended(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => AddSlip(members))),
                  icon: const Icon(Icons.document_scanner),
                  label: const Text('Add slip'))
              : null,
          bottomNavigationBar: NavigationBar(
            selectedIndex: i,
            onDestinationSelected: (v) => setState(() => tab = v),
            destinations: [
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
        for (var t = 0; t < tasks.length; t++)
          if (ids.isNotEmpty)
            Glass(
              child: CheckboxListTile(
                title: Text(tasks[t]),
                subtitle: Text(members[ids[(t + week) % ids.length]]!['name']),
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

class Money extends StatelessWidget {
  final Map<String, Map<String, dynamic>> members;
  final int total;
  const Money(this.members, this.total, {super.key});
  @override
  Widget build(BuildContext context) {
    final month = monthKey();
    return live(db.collection('expenses').where('month', isEqualTo: month), (docs) {
      final due = settle(
        splitRent(total, members.keys.toList()),
        [for (final d in docs) d.data()],
      );
      return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
        hero(context, 'You pay for $month', euro(due[me] ?? 0)),
        for (final e in due.entries)
          Glass(child: ListTile(title: Text(members[e.key]?['name'] ?? e.key), trailing: Text(euro(e.value)))),
        const SizedBox(height: 16),
        Text('Slips', style: Theme.of(context).textTheme.titleMedium),
        for (final d in docs)
          Glass(
            child: ListTile(
              title: Text(d['note']),
              subtitle: Text(members[d['by']]?['name'] ?? d['by']),
              trailing: Text(euro(d['cents'])),
              onTap: () => showSlip(context, d.id),
            ),
          ),
      ]);
    });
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
    if (data != null) await db.doc('settings/house').set(data, SetOptions(merge: true));
  }

  Future<void> edit(BuildContext context, [String? id]) async {
    final email = TextEditingController(text: id);
    final name = TextEditingController(text: members[id]?['name']);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(id == null ? 'Add member' : 'Edit member'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: email, enabled: id == null, decoration: const InputDecoration(labelText: 'Google email')),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))],
      ),
    );
    if (ok != true || email.text.trim().isEmpty) return;
    await db.doc('members/${email.text.trim().toLowerCase()}').set(
        {'name': name.text.trim()}, SetOptions(merge: true));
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
              subtitle: Text('${m.key}\nRent ${euro(splitRent(total, members.keys.toList())[m.key]!)}'),
              isThreeLine: true,
              onTap: () => edit(context, m.key),
              trailing: m.key == me
                  ? null
                  : IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete), onPressed: () => db.doc('members/${m.key}').delete()),
            ),
          ),
        OutlinedButton(onPressed: () => edit(context), child: const Text('Add member')),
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
            if (yes == true) await db.doc('months/$month').set({'closedAt': FieldValue.serverTimestamp()});
          },
          child: const Text('Close this month'),
        ),
      ]);
}
