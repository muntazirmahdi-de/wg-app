import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

final db = FirebaseFirestore.instance;
String get me => FirebaseAuth.instance.currentUser!.email!.toLowerCase();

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
