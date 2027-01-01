import 'dart:convert';
import 'dart:io';

enum PreviewStatus { loading, noText, noPreview, tooLarge, binary }

class GiteaHttpError implements Exception {
  final int status;
  GiteaHttpError(this.status);
}

class Change {
  final String code, path;
  Change(this.code, this.path);
  bool get staged => ![' ', '?'].contains(code[0]);
  bool get pending => code[1] != ' ';
  static List<Change> parse(String data) {
    final entries = data.split('\x00');
    final result = <Change>[];
    for (int i = 0; i < entries.length; i++) {
      final line = entries[i];
      if (line.isEmpty) continue;
      result.add(Change(line.substring(0, 2), line.substring(3)));
      if (RegExp('[RC]').hasMatch(line.substring(0, 2))) i++;
    }
    return result;
  }
}

Future<String> git(String? cwd, List<String> args,
    {List<int> ok = const [0]}) async {
  final r = await Process.run('git.exe', ['--literal-pathspecs', ...args],
      workingDirectory: cwd,
      environment: {'GIT_TERMINAL_PROMPT': '0', 'GIT_EDITOR': 'true'},
      stdoutEncoding: null,
      stderrEncoding: null);
  String read(List<int> data) => utf8.decode(data, allowMalformed: true);
  if (!ok.contains(r.exitCode)) {
    throw Exception(read(r.stderr)
        .trim()
        .replaceAll(RegExp(r'https?://[^/\s]+@'), 'https://***@'));
  }
  return read(r.stdout);
}

Future<String> preview(String dir, Change c, bool staged,
    {bool ignoreSpace = false}) async {
  if (c.code == '??') {
    final file = File(dir + '/' + c.path);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) throw PreviewStatus.noPreview;
    if (await file.length() > 256000) throw PreviewStatus.tooLarge;
    final bytes = await file.readAsBytes();
    if (bytes.contains(0)) throw PreviewStatus.binary;
    return const LineSplitter()
        .convert(utf8.decode(bytes, allowMalformed: true))
        .map((s) => '+$s')
        .join('\n');
  }
  return git(dir, [
    'diff',
    '--no-ext-diff',
    '--no-textconv',
    if (staged) '--cached',
    if (ignoreSpace) '--ignore-all-space',
    '--',
    c.path
  ]);
}

Uri serverUri(String input) {
  final uri = Uri.parse(input.trim().replaceFirst(RegExp(r'/+$'), ''));
  if (uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException();
  }
  return uri;
}

Future<Map<String, String>> repositories(Uri base, String token,
    {SecurityContext? context}) async {
  final client = HttpClient(context: context)
    ..connectionTimeout = const Duration(seconds: 12);
  try {
    return await collectRepositories(base, (page) async {
      final uri = Uri.parse('$base/api/v1/user/repos?limit=50&page=$page');
      final req = await client.getUrl(uri);
      req.followRedirects = false;
      req.headers.set('Authorization', 'token ' + token.trim());
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw GiteaHttpError(res.statusCode);
      final list = jsonDecode(await res
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 30))) as List;
      return list;
    });
  } finally {
    client.close(force: true);
  }
}

// Adapted from streamUserRepositories in app/src/lib/api.ts (LICENSE.upstream).
Future<Map<String, String>> collectRepositories(
    Uri base, Future<List<dynamic>> Function(int) fetchPage) async {
  final result = <String, String>{};
  final seen = <String>{};
  for (int page = 1;; page++) {
    final items = await fetchPage(page);
    if (items.isEmpty ||
        !seen.add(jsonEncode(items
            .map((r) => r is Map ? r['id'] ?? r['full_name'] : null)
            .toList()))) break;
    for (final repo in items) {
      if (repo is! Map || repo['owner'] == null) continue;
      final name = repo['full_name'], raw = repo['clone_url'];
      if (name is! String || raw is! String) continue;
      final url = Uri.tryParse(raw);
      if (url != null &&
          url.scheme == 'https' &&
          url.host.isNotEmpty &&
          url.origin == base.origin &&
          url.userInfo.isEmpty &&
          !url.hasQuery &&
          !url.hasFragment) result[name] = url.toString();
    }
  }
  return result;
}
