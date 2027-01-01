import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'db.dart';

String eur(num cents) => 'EUR ${(cents / 100).toStringAsFixed(2)}';

Future<void> shareReport(String month, Map<String, String> names, Map<String, int> items,
    Map<String, int> rent, List<Map<String, dynamic>> expenses, Set<dynamic> paid, {String? only}) async {
  String name(Object? id) => names[id] ?? 'Former member';
  final due = settle(rent, expenses);
  final share = settle({}, [for (final e in expenses) {...e, 'by': ''}]);
  int spent(String id) => expenses.where((e) => e['by'] == id).fold(0, (a, e) => a + (e['cents'] as int));
  pw.Widget table(String title, List<String> head, List<List<String>> rows) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(height: 18),
            pw.Text(title, style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 6),
            pw.TableHelper.fromTextArray(headers: head, data: rows),
          ]);
  final doc = pw.Document();
  doc.addPage(pw.MultiPage(
      build: (_) => [
            pw.Text('WG Flat - Monthly report $month', style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
            table('What each person pays', ['Name', 'Rent', 'Shopping share', 'Already paid', 'To pay', 'Status'], [
              for (final e in due.entries)
                if (only == null || e.key == only)
                [name(e.key), eur(rent[e.key] ?? 0), eur(share[e.key] ?? 0), eur(spent(e.key)), eur(e.value), paid.contains(e.key) ? 'Paid' : 'Open']
            ]),
            table('Rent and bills', ['Item', 'Amount'], [
              for (final i in items.entries) [i.key, eur(i.value)],
              ['Total', eur(items.values.fold(0, (a, b) => a + b))]
            ]),
            table('Shopping', ['Bought', 'Paid by', 'Amount'], [
              for (final e in expenses) ['${e['note']}', name(e['by']), eur(e['cents'])]
            ]),
          ]));
  await SharePlus.instance.share(ShareParams(
      files: [XFile.fromData(await doc.save(), mimeType: 'application/pdf')],
      fileNameOverrides: ['wg-report-$month.pdf']));
}
