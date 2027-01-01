import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'db.dart';
import 'main.dart';
import 'screens.dart';

Widget head(String t) => Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 8), child: Text(t, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)));

/// Shopping list, chore swaps, house info and your own deposit.
class FlatPage extends StatelessWidget {
  final Map<String, Map<String, dynamic>> members;
  final List<String> tasks;
  final List<int> every;
  const FlatPage(this.members, this.tasks, this.every, {super.key});

  Future<void> askSwap(BuildContext context) async {
    final ids = members.keys.toList()..sort();
    final mine = [for (var t = 0; t < tasks.length; t++) if (assignee(ids, t, every[t]) == me) t];
    if (mine.isEmpty) {
      await confirm(context, 'You have no chore to swap right now.');
      return;
    }
    final a = mine.first;
    final b = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(title: Text('Swap ${tasks[a]} for'), children: [
        for (var t = 0; t < tasks.length; t++)
          if (assignee(ids, t, every[t]) != me)
            SimpleDialogOption(onPressed: () => Navigator.pop(c, t), child: Text('${tasks[t]} (${nameOf(members, assignee(ids, t, every[t]))})')),
      ]),
    );
    if (b == null) return;
    final keyA = doneKey(a, every[a]), keyB = doneKey(b, every[b]);
    if (overrides.containsKey(keyA) || overrides.containsKey(keyB)) {
      if (context.mounted) await confirm(context, 'One of these chores is already swapped.');
      return;
    }
    await db.collection('swaps').add({'from': me, 'to': assignee(ids, b, every[b]), 'a': keyA, 'b': keyB, 'text': '${tasks[a]} for ${tasks[b]}', 'ok': false});
  }

  Future<void> repay(BuildContext context, String who) async {
    final ids = members.keys.toList()..sort();
    for (var t = 0; t < tasks.length; t++) {
      if (assignee(ids, t, every[t]) != who) continue;
      final key = doneKey(t, every[t]);
      if (await confirm(context, 'Ask to take ${tasks[t]} from ${nameOf(members, who)}?')) {
        await db.collection('swaps').add({'from': me, 'to': who, 'a': key, 'b': key, 'text': 'Repay a turn: ${tasks[t]}', 'ok': false});
      }
      return;
    }
    await confirm(context, '${nameOf(members, who)} has no chore right now.');
  }

  @override
  Widget build(BuildContext context) {
    final current = [for (var t = 0; t < tasks.length; t++) doneKey(t, every[t])];
    return Backdrop(
      child: Scaffold(
        appBar: AppBar(title: const Text('Our flat')),
        body: ListView(padding: const EdgeInsets.all(12), children: [
          head('Chore swaps'),
          live(db.collection('swaps'), (docs) => Column(children: [
                for (final d in docs)
                  if (current.contains(d['a']) && (d['from'] == me || d['to'] == me))
                    Glass(
                      child: ListTile(
                        title: Text(d['text']),
                        subtitle: Text('${nameOf(members, d['from'])} asks ${nameOf(members, d['to'])} · ${d['ok'] ? 'Accepted' : 'Waiting'}'),
                        trailing: d['ok']
                            ? null
                            : Row(mainAxisSize: MainAxisSize.min, children: [
                                if (d['to'] == me) IconButton(tooltip: 'Accept', icon: const Icon(Icons.check), onPressed: () => d.reference.update({'ok': true})),
                                IconButton(tooltip: 'Cancel', icon: const Icon(Icons.close), onPressed: () => d.reference.delete()),
                              ]),
                      ),
                    ),
              ], )),
          OutlinedButton(onPressed: () => askSwap(context), child: const Text('Ask for a swap')),
          head('Away'),
          StreamBuilder(
            stream: db.doc('away/$me').snapshots(),
            builder: (_, s) {
              final until = (s.data?.data()?['until'] ?? 0) as int;
              final gone = until >= dayNumber();
              return Glass(
                child: ListTile(
                  title: Text(gone ? 'You are away for ${until - dayNumber() + 1} more days' : 'You are here'),
                  trailing: TextButton(
                    onPressed: () async {
                      if (gone) {
                        await s.data!.reference.delete();
                        return;
                      }
                      final v = await fields(context, 'Away for how many days?', {'Days': '7'});
                      final n = v == null ? null : int.tryParse(v[0]);
                      if (n != null && n > 0 && n <= 90) await db.doc('away/$me').set({'until': dayNumber() + n - 1});
                    },
                    child: Text(gone ? "I'm back" : "I'm away"),
                  ),
                ),
              );
            },
          ),
          head('Chore turns owed'),
          live(db.collection('done'), (docs) {
            final score = {for (final k in members.keys) k: 0};
            for (final d in docs) {
              final by = d['by'], other = d.data()['for'];
              if (other == null || other == by || !score.containsKey(by) || !score.containsKey(other)) continue;
              score[by] = score[by]! + 1;
              score[other] = score[other]! - 1;
            }
            return Glass(
              child: Column(children: [
                for (final e in score.entries)
                  ListTile(
                    dense: true,
                    title: Text(nameOf(members, e.key)),
                    trailing: Text(e.value > 0 ? 'is owed ${e.value}' : e.value < 0 ? 'owes ${-e.value}' : 'even'),
                    onTap: (score[me] ?? 0) < 0 && e.value > 0 ? () => repay(context, e.key) : null,
                  ),
              ]),
            );
          }),
          const Text('If you owe a turn, tap the person to take their chore this round.'),
          head('Shopping list'),
          live(db.collection('shopping'), (docs) => Column(children: [
                for (final d in docs)
                  Glass(child: CheckboxListTile(value: false, title: Text(d['item']), subtitle: Text('Added by ${nameOf(members, d['by'])} · tick when bought'), onChanged: (_) => d.reference.delete())),
              ])),
          OutlinedButton(
            onPressed: () async {
              final v = await fields(context, 'We need', {'Item': ''});
              if (v != null && v[0].isNotEmpty) await db.collection('shopping').add({'item': v[0], 'by': me});
            },
            child: const Text('Add item'),
          ),
          head('House info'),
          StreamBuilder(
            stream: db.doc('settings/house').snapshots(),
            builder: (_, s) => Glass(child: ListTile(title: Text(s.data?.data()?['info'] ?? 'Nothing added yet.'))),
          ),
          StreamBuilder(
            stream: db.doc('deposits/$me').snapshots(),
            builder: (_, s) => Glass(child: ListTile(title: const Text('Your deposit'), trailing: Text(euro(s.data?.data()?['cents'] ?? 0)))),
          ),
        ]),
      ),
    );
  }
}

/// "I've paid" button; the admin confirms it.
Widget claimButton(String month) => StreamBuilder(
      stream: db.doc('claims/${month}_$me').snapshots(),
      builder: (_, s) => s.data?.exists == true
          ? const Text('Waiting for the admin to confirm your payment.')
          : OutlinedButton(onPressed: () => db.doc('claims/${month}_$me').set({'month': month, 'who': me}), child: const Text("I've paid")),
    );

Widget adminExtras(BuildContext context, Map<String, Map<String, dynamic>> members) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      head('Payments to confirm'),
      live(db.collection('claims'), (docs) => Column(children: [
            for (final d in docs)
              Glass(
                child: ListTile(
                  title: Text('${nameOf(members, d['who'])} · ${d['month']}'),
                  trailing: FilledButton(
                    onPressed: () => (db.batch()..set(db.doc('paid/${d.id}'), {'month': d['month'], 'who': d['who']})..delete(d.reference)).commit(),
                    child: const Text('Confirm'),
                  ),
                ),
              ),
          ])),
      head('Deposits'),
      for (final m in members.keys)
        StreamBuilder(
          stream: db.doc('deposits/$m').snapshots(),
          builder: (_, s) => Glass(
            child: ListTile(
              title: Text(nameOf(members, m)),
              trailing: Text(euro(s.data?.data()?['cents'] ?? 0)),
              onTap: () async {
                final v = await fields(context, 'Deposit paid', {'Amount in €': ''});
                final n = v == null ? null : double.tryParse(v[0].replaceAll(',', '.'));
                if (n != null && n >= 0) await db.doc('deposits/$m').set({'cents': (n * 100).round()});
              },
            ),
          ),
        ),
      OutlinedButton(
        onPressed: () async {
          final old = (await db.doc('settings/house').get()).data()?['info'] ?? '';
          if (!context.mounted) return;
          final text = await ask(context, 'House info: Wi-Fi, bin days, landlord, rules', old);
          if (text != null) await db.doc('settings/house').set({'info': text}, SetOptions(merge: true));
        },
        child: const Text('Edit house info'),
      ),
      head('Change history'),
      live(db.collection('history').orderBy('at', descending: true).limit(30), (docs) => Column(children: [
            for (final d in docs) ListTile(dense: true, title: Text(d['text']), subtitle: Text(nameOf(members, d['by']))),
          ])),
    ]);

Future<void> editSlip(BuildContext context, QueryDocumentSnapshot<Map<String, dynamic>> d) async {
  final v = await fields(context, 'Edit slip', {'What was bought': d['note'], 'Total in €': (d['cents'] / 100).toStringAsFixed(2)});
  final n = v == null ? null : double.tryParse(v[1].replaceAll(',', '.'));
  if (n != null && n > 0) {
    await d.reference.update({'note': v![0], 'cents': (n * 100).round()});
    await logChange('Edited slip ${v![0]}: ${euro(d['cents'])} to ${euro((n * 100).round())}');
  }
}

/// Notices that each person can swipe away or close, just for themselves.
class NoticeList extends StatelessWidget {
  final Docs notes;
  const NoticeList(this.notes, {super.key});
  @override
  Widget build(BuildContext context) {
    final ref = db.doc('dismissed/$me');
    return StreamBuilder(
      stream: ref.snapshots(),
      builder: (_, s) {
        if (!s.hasData) return const SizedBox();
        final hidden = List<String>.from(s.data!.data()?['ids'] ?? const []);
        void hide(String id) => ref.set({'ids': FieldValue.arrayUnion([id])}, SetOptions(merge: true));
        return Column(children: [
          for (final n in notes.where((n) => !hidden.contains(n.id)).take(5))
            Dismissible(
              key: ValueKey(n.id),
              onDismissed: (_) => hide(n.id),
              child: Glass(
                child: ListTile(
                  leading: const Icon(Icons.notifications),
                  title: Text(n['text']),
                  trailing: IconButton(tooltip: 'Delete notification', icon: const Icon(Icons.close), onPressed: () => hide(n.id)),
                ),
              ),
            ),
        ]);
      },
    );
  }
}
