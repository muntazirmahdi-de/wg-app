import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'db.dart';
import 'main.dart';
import 'slip.dart';

typedef Docs = List<QueryDocumentSnapshot<Map<String, dynamic>>>;

Widget live(Query<Map<String, dynamic>> q, Widget Function(Docs) build) => StreamBuilder(
      stream: q.snapshots(),
      builder: (_, s) {
        if (s.hasError) {
          return Scaffold(
            body: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('No access or no connection.\n${s.error}'),
                TextButton(onPressed: FirebaseAuth.instance.signOut, child: const Text('Sign out')),
              ]),
            ),
          );
        }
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
  Widget build(BuildContext context) => live(db.collection('members'), (docs) {
        final members = {for (final d in docs) d.id: d.data()};
        final admin = members[me]?['admin'] == true;
        final pages = [Chores(members), Money(members), if (admin) Admin(members)];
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
}

class Chores extends StatelessWidget {
  final Map<String, Map<String, dynamic>> members;
  const Chores(this.members, {super.key});
  @override
  Widget build(BuildContext context) {
    final ids = members.keys.toList()..sort();
    final week = weekNumber();
    return live(db.collection('done').where('week', isEqualTo: week), (docs) {
      final done = docs.map((d) => d.data()['task']).toSet();
      return ListView(padding: const EdgeInsets.all(12), children: [
        for (var t = 0; t < tasks.length; t++)
          if (ids.isNotEmpty)
            Card(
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
  const Money(this.members, {super.key});
  @override
  Widget build(BuildContext context) {
    final month = monthKey();
    return live(db.collection('expenses').where('month', isEqualTo: month), (docs) {
      final due = settle(
        {for (final m in members.entries) m.key: m.value['rent'] as int},
        [for (final d in docs) d.data()],
      );
      return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
        Text('To pay for $month', style: Theme.of(context).textTheme.titleMedium),
        for (final e in due.entries)
          Card(child: ListTile(title: Text(members[e.key]?['name'] ?? e.key), trailing: Text(euro(e.value)))),
        const SizedBox(height: 16),
        Text('Slips', style: Theme.of(context).textTheme.titleMedium),
        for (final d in docs)
          Card(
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
  const Admin(this.members, {super.key});

  Future<void> edit(BuildContext context, [String? id]) async {
    final email = TextEditingController(text: id);
    final name = TextEditingController(text: members[id]?['name']);
    final rent = TextEditingController(text: id == null ? '' : (members[id]!['rent'] / 100).toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(id == null ? 'Add member' : 'Edit member'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: email, enabled: id == null, decoration: const InputDecoration(labelText: 'Google email')),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name')),
          TextField(controller: rent, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Rent in €')),
        ]),
        actions: [FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Save'))],
      ),
    );
    final value = double.tryParse(rent.text.replaceAll(',', '.'));
    if (ok != true || value == null || email.text.trim().isEmpty) return;
    await db.doc('members/${email.text.trim().toLowerCase()}').set(
        {'name': name.text.trim(), 'rent': (value * 100).round()}, SetOptions(merge: true));
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(12), children: [
        for (final m in members.entries)
          Card(
            child: ListTile(
              title: Text(m.value['name']),
              subtitle: Text('${m.key}\nRent ${euro(m.value['rent'])}'),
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
