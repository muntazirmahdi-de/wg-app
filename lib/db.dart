import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

final db = FirebaseFirestore.instance;
String get me {
  final u = FirebaseAuth.instance.currentUser!;
  return u.email?.toLowerCase() ?? u.uid;
}

final joining = ValueNotifier(false);

/// Signs a flatmate in without Google, using a one-time invite code.
Future<void> join(String name, String code) async {
  joining.value = true;
  try {
    final user = (await FirebaseAuth.instance.signInAnonymously()).user!;
    final batch = db.batch()
      ..set(db.doc('members/${user.uid}'), {'name': name, 'code': code})
      ..delete(db.doc('invites/$code'));
    await batch.commit();
  } catch (_) {
    await FirebaseAuth.instance.currentUser?.delete();
    rethrow;
  } finally {
    joining.value = false;
  }
}

const defaultTasks = ['1st floor stairs + toilet', '2nd floor stairs + toilet', 'Kitchen', 'Washing area'];

String monthKey([DateTime? d]) {
  d ??= DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}';
}

int weekNumber() {
  final n = DateTime.now();
  return DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(2024, 1, 1)).inDays ~/ 7;
}

/// Total rent in cents split equally; leftover cents go to the first people.
Map<String, int> splitRent(int total, List<String> ids) {
  final s = [...ids]..sort();
  return {for (var i = 0; i < s.length; i++) s[i]: total ~/ s.length + (i < total % s.length ? 1 : 0)};
}

String euro(int cents) => '${(cents / 100).toStringAsFixed(2)} €';

/// What each person pays: rent + share of shopping - what they spent. All in cents.
Map<String, int> settle(Map<String, int> rent, List<Map<String, dynamic>> expenses) {
  final due = Map<String, int>.from(rent);
  for (final e in expenses) {
    final among = List<String>.from(e['among'])..sort();
    final cents = e['cents'] as int;
    for (var i = 0; i < among.length; i++) {
      final share = cents ~/ among.length + (i < cents % among.length ? 1 : 0);
      due[among[i]] = (due[among[i]] ?? 0) + share;
    }
    final buyer = e['by'] as String;
    due[buyer] = (due[buyer] ?? 0) - cents;
  }
  return due;
}

int dayNumber() {
  final n = DateTime.now();
  return DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(2024, 1, 1)).inDays;
}

/// Days until a chore that rotates every [n] days moves to the next person.
int daysLeft(int n) => n - dayNumber() % n;

/// Who has chore [t] now (turn 0) or later (turn 1, 2, ...).
String assignee(List<String> ids, int t, int n, [int turn = 0]) =>
    (turn == 0 ? overrides[doneKey(t, n)] : null) ?? ids[(t + dayNumber() ~/ n + turn) % ids.length];

/// Accepted swaps: chore key to the person doing it instead.
final overrides = <String, String>{};

String doneKey(int t, int n) => '$n-${dayNumber() ~/ n}-$t';

String inDays(int d) => d == 1 ? 'tomorrow' : 'in $d days';
