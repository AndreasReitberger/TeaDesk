import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'services.dart';
import 'l10n/generated/app_localizations.dart';

class ImageDiff extends StatefulWidget {
  const ImageDiff(
      {super.key,
      required this.root,
      required this.file,
      required this.staged});
  final String root;
  final Change file;
  final bool staged;
  static bool supports(String path) =>
      RegExp(r'\.(png|jpe?g|gif|webp|bmp)$', caseSensitive: false)
          .hasMatch(path);
  @override
  State<ImageDiff> createState() => _ImageDiffState();
}

class _ImageDiffState extends State<ImageDiff> {
  static const maxBytes = 12 * 1024 * 1024;
  Future<Uint8List?> read(String? ref) async {
    final path = widget.file.path;
    if (ref == null) {
      final file = File(widget.root + '/' + path);
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) return null;
      if (await file.length() > maxBytes) throw PreviewStatus.tooLarge;
      return file.readAsBytes();
    }
    final size = await git(widget.root, ['cat-file', '-s', ref + ':' + path],
        ok: [0, 128]);
    final length = int.tryParse(size.trim());
    if (length == null) return null;
    if (length > maxBytes) throw PreviewStatus.tooLarge;
    final r = await Process.run(
        'git.exe', ['cat-file', 'blob', ref + ':' + path],
        workingDirectory: widget.root, stdoutEncoding: null);
    return r.exitCode == 0 ? r.stdout as Uint8List : null;
  }

  late final before = read(widget.staged ? 'HEAD' : '');
  late final after = read(widget.staged ? '' : null);
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    Widget pane(String label, Future<Uint8List?> data) => Expanded(
            child: Column(children: [
          Padding(padding: const EdgeInsets.all(14), child: Text(label)),
          Expanded(
              child: FutureBuilder<Uint8List?>(
                  future: data,
                  builder: (_, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done)
                      return const Center(child: CircularProgressIndicator());
                    if (snapshot.data == null)
                      return Center(
                          child: Text(snapshot.error == PreviewStatus.tooLarge
                              ? t.tooLarge
                              : t.noPreview));
                    return InteractiveViewer(
                        child: Center(
                            child: Image.memory(snapshot.data!,
                                cacheWidth: 1200,
                                fit: BoxFit.contain,
                                errorBuilder: (_, e, s) => Text(t.noPreview))));
                  }))
        ]));
    return Row(children: [
      pane(t.before, before),
      const VerticalDivider(),
      pane(t.after, after)
    ]);
  }
}
