import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:image/image.dart' as img;
import 'package:share_plus/share_plus.dart';
import 'db.dart';
import 'main.dart';

Uint8List process((Uint8List, bool) input) {
  var image = img.decodeImage(input.$1)!;
  if (image.width > 1200) image = img.copyResize(image, width: 1200);
  if (input.$2) image = img.grayscale(image);
  var out = img.encodeJpg(image, quality: 70);
  while (out.length > 900000) {
    image = img.copyResize(image, width: (image.width * 0.8).round());
    out = img.encodeJpg(image, quality: 70);
  }
  return out;
}

class AddSlip extends StatefulWidget {
  final Map<String, Map<String, dynamic>> members;
  const AddSlip(this.members, {super.key});
  @override
  State<AddSlip> createState() => _AddSlipState();
}

class _AddSlipState extends State<AddSlip> {
  final amount = TextEditingController(), note = TextEditingController();
  late final among = widget.members.keys.toSet();
  Uint8List? original, preview;
  bool bw = false, busy = false;

  void say(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> render() async {
    final out = await compute(process, (original!, bw));
    if (mounted) setState(() => preview = out);
  }

  Future<void> scan() async {
    final scanner = DocumentScanner(
        options: DocumentScannerOptions(
            documentFormats: const {DocumentFormat.jpeg}, mode: ScannerMode.full, pageLimit: 1, isGalleryImport: true));
    try {
      final result = await scanner.scanDocument();
      final path = result.images?.firstOrNull;
      if (path == null) return;
      original = await File(path).readAsBytes();
      await render();
    } catch (_) {
      // Also reached when the user cancels the scanner.
    } finally {
      scanner.close();
    }
  }

  Future<void> save() async {
    final value = double.tryParse(amount.text.trim().replaceAll(',', '.'));
    if (preview == null || value == null || value <= 0 || among.isEmpty) {
      return say('Scan the slip, enter the total and choose who shares it.');
    }
    setState(() => busy = true);
    final ref = db.collection('expenses').doc();
    final month = monthKey();
    final batch = db.batch()
      ..set(ref, {
        'by': me,
        'cents': (value * 100).round(),
        'note': note.text.trim().isEmpty ? 'Shopping' : note.text.trim(),
        'among': among.toList(),
        'month': month,
        'at': FieldValue.serverTimestamp(),
      })
      ..set(db.doc('slips/${ref.id}'), {'by': me, 'month': month, 'jpg': Blob(preview!)});
    try {
      await batch.commit();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        say('Not saved. Is this month already closed? $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) => Backdrop(child: Scaffold(
        appBar: AppBar(title: const Text('Add slip')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          OutlinedButton.icon(onPressed: scan, icon: const Icon(Icons.document_scanner), label: const Text('Scan document')),
          if (preview != null) Image.memory(preview!, height: 280),
          SegmentedButton<bool>(
            segments: const [ButtonSegment(value: false, label: Text('Original')), ButtonSegment(value: true, label: Text('B&W'))],
            selected: {bw},
            onSelectionChanged: (s) {
              setState(() => bw = s.first);
              if (original != null) render();
            },
          ),
          TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Total in €')),
          TextField(controller: note, decoration: const InputDecoration(labelText: 'What was bought')),
          Wrap(spacing: 8, children: [
            for (final m in widget.members.entries)
              FilterChip(
                label: Text(m.value['name']),
                selected: among.contains(m.key),
                onSelected: (v) => setState(() => v ? among.add(m.key) : among.remove(m.key)),
              ),
          ]),
          const SizedBox(height: 16),
          FilledButton(onPressed: busy ? null : save, child: const Text('Save expense')),
        ]),
      ));
}

Future<void> showSlip(BuildContext context, String id) async {
  final doc = await db.doc('slips/$id').get();
  if (!context.mounted || !doc.exists) return;
  final bytes = (doc['jpg'] as Blob).bytes;
  showDialog(
    context: context,
    builder: (_) => Dialog(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: InteractiveViewer(child: Image.memory(bytes))),
        TextButton.icon(
          onPressed: () => SharePlus.instance.share(ShareParams(
              files: [XFile.fromData(bytes, mimeType: 'image/jpeg')], fileNameOverrides: ['slip.jpg'])),
          icon: const Icon(Icons.share),
          label: const Text('Share slip'),
        ),
      ]),
    ),
  );
}
