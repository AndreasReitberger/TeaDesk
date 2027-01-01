import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'services.dart';

class Revision {
  final String sha, author, date, subject;
  Revision(this.sha, this.author, this.date, this.subject);
  String get short => sha.substring(0, 8);
  static Future<List<Revision>> read(String root, {int limit = 100}) async {
    final lines =
        await git(root, ['log', '-$limit', '--format=%H%x09%an%x09%as%x09%s']);
    return const LineSplitter().convert(lines).map((s) {
      final f = s.split('\t');
      return Revision(f[0], f[1], f[2], f.skip(3).join('\t'));
    }).toList();
  }
}

extension FileState on Change {
  bool get conflict =>
      const ['DD', 'AU', 'UD', 'UA', 'DU', 'AA', 'UU'].contains(code);
}

Uri? webAddress(String raw) {
  final scp = RegExp(r'^git@([a-zA-Z0-9.-]+):(.+)$').firstMatch(raw);
  if (scp != null) raw = 'https://' + scp[1]! + '/' + scp[2]!;
  final u = Uri.tryParse(raw.replaceFirst(RegExp(r'\.git$'), ''));
  if (u == null ||
      u.scheme != 'https' ||
      u.host.isEmpty ||
      u.userInfo.isNotEmpty ||
      u.hasQuery ||
      u.hasFragment ||
      u.pathSegments.length < 2) return null;
  return u;
}

class Workspace {
  final String root;
  Workspace(this.root);
  String branch = '',
      upstream = '',
      operation = '',
      origin = '',
      remote = '',
      head = '';
  int ahead = 0, behind = 0;
  List<String> branches = [], remoteBranches = [], stashes = [], tags = [];
  List<Revision> history = [];
  List<Change> files = [];
  bool get clean => files.isEmpty && operation.isEmpty;
  bool get conflicts => files.any((f) => f.conflict);
  bool get canCommit =>
      branch.isNotEmpty &&
      !conflicts &&
      (operation.isEmpty || operation == 'merge');
  Uri? get web => webAddress(origin);
  bool get supportsForge =>
      web != null &&
      !const {'github.com', 'gitlab.com', 'bitbucket.org', 'dev.azure.com'}
          .contains(web!.host);

  Future<String> call(List<String> args, {List<int> ok = const [0]}) =>
      git(root, args, ok: ok);
  Future<List<String>> lines(List<String> args) async =>
      const LineSplitter().convert(await call(args));
  static Future<Workspace> read(String path, {int limit = 100}) async {
    final dir = (await git(path, ['rev-parse', '--show-toplevel'])).trimRight();
    final w = Workspace(dir);
    final status =
        (await w.call(['status', '--porcelain=v2', '--branch', '-uno', '-z']))
            .split('\x00');
    for (final s in status) {
      if (s.startsWith('# branch.head '))
        w.branch = s.substring(14) == '(detached)' ? '' : s.substring(14);
      if (s.startsWith('# branch.oid ') && !s.contains('(initial)'))
        w.head = s.substring(13);
      if (s.startsWith('# branch.upstream ')) w.upstream = s.substring(18);
      if (s.startsWith('# branch.ab ')) {
        final parts = s.split(' ');
        w.ahead = int.parse(parts[2]);
        w.behind = -int.parse(parts[3]);
      }
    }
    await Future.wait([
      () async {
        w.files = Change.parse(await w
            .call(['status', '--porcelain=v1', '--no-renames', '-z', '-uall']));
      }(),
      () async {
        final refs = await w.lines([
          'for-each-ref',
          '--sort=-committerdate',
          '--format=%(refname)%09%(symref)%09%(upstream:remotename)',
          'refs/heads',
          'refs/remotes',
          'refs/tags'
        ]);
        for (final row in refs) {
          final a = row.split('\t');
          if (a[1].isNotEmpty) continue;
          final ref = a[0];
          if (ref.startsWith('refs/heads/')) {
            w.branches.add(ref.substring(11));
            if (ref == 'refs/heads/' + w.branch) w.remote = a[2];
          } else if (ref.startsWith('refs/remotes/')) {
            w.remoteBranches.add(ref.substring(13));
          } else {
            w.tags.add(ref.substring(10));
          }
        }
      }(),
      () async {
        w.origin =
            (await w.call(['remote', 'get-url', 'origin'], ok: [0, 2])).trim();
      }(),
      () async {
        w.stashes = await w.lines(['stash', 'list', '--format=%H%x09%gs']);
      }(),
      if (w.head.isNotEmpty)
        () async {
          w.history = await Revision.read(dir, limit: limit);
        }(),
      () async {
        final gitDir =
            (await w.call(['rev-parse', '--absolute-git-dir'])).trimRight();
        for (final marker in {
          'rebase-merge': 'rebase',
          'rebase-apply': 'rebase',
          'MERGE_HEAD': 'merge',
          'CHERRY_PICK_HEAD': 'cherry-pick',
          'REVERT_HEAD': 'revert'
        }.entries) {
          if (await FileSystemEntity.type('$gitDir/' + marker.key) !=
              FileSystemEntityType.notFound) {
            w.operation = marker.value;
            break;
          }
        }
      }()
    ]);
    return w;
  }

  List<String> stage(bool add, [String? file]) => add
      ? ['add', '-A', '--', file ?? '.']
      : head.isEmpty
          ? ['rm', '-r', '--cached', '--', file ?? '.']
          : ['restore', '--staged', '--', file ?? '.'];
  List<String> get publish => [
        'push',
        '--set-upstream',
        'origin',
        'refs/heads/$branch:refs/heads/$branch'
      ];
  Future<String> diff(String sha, String? path, {bool ignoreSpace = false}) =>
      call([
        'show',
        '--no-ext-diff',
        '--no-textconv',
        if (ignoreSpace) '--ignore-all-space',
        '--format=medium',
        '--diff-merges=first-parent',
        sha,
        '--',
        if (path != null) path
      ]);
  Future<List<String>> paths(String sha) async => (await call([
        'diff-tree',
        '--root',
        '-r',
        '--diff-merges=first-parent',
        '--no-commit-id',
        '--name-only',
        '-z',
        sha
      ]))
          .split('\x00')
          .where((s) => s.isNotEmpty)
          .toSet()
          .toList();
}

// Keep Git's headers and original line endings for applying one text hunk.
class Patch {
  final String header;
  final Map<int, String> hunks;
  Patch(this.header, this.hunks);
  static Patch? parse(String diff) {
    final lines = diff.split('\n');
    final starts = [
      for (int i = 0; i < lines.length; i++)
        if (lines[i].startsWith('@@ ')) i
    ];
    if (starts.isEmpty ||
        !diff.endsWith('\n') ||
        !diff.startsWith('diff --git ') ||
        diff.contains('\uFFFD') ||
        diff.contains('\ndiff --git ') ||
        RegExp(r'^(new file|deleted file|old mode|new mode|rename from)',
                multiLine: true)
            .hasMatch(diff)) return null;
    return Patch(lines.take(starts.first).join('\n') + '\n', {
      for (int i = 0; i < starts.length; i++)
        starts[i]: lines
                .sublist(starts[i],
                    i + 1 < starts.length ? starts[i + 1] : lines.length - 1)
                .join('\n') +
            '\n'
    });
  }

  // Omitted deletions become context. In reverse mode the index is the new side.
  String singleLine(int line, bool reverse) {
    final start = hunks.keys.lastWhere((i) => i < line);
    final lines = hunks[start]!.split('\n');
    final result = <String>[lines.first];
    final keep = reverse ? '+' : '-';
    for (int i = 1; i < lines.length; i++) {
      final s = lines[i];
      if (start + i == line || s.startsWith(' ')) {
        result.add(s);
      } else if (s.startsWith(keep)) {
        result.add(' ' + s.substring(1));
      }
    }
    return result.join('\n') + '\n';
  }

  Future<void> apply(String root, int line, {bool reverse = false}) async {
    final block = hunks[line] ?? singleLine(line, reverse);

    final p = await Process.start(
        'git.exe',
        [
          'apply',
          '--cached',
          '--recount',
          if (reverse) '--reverse',
          '--whitespace=nowarn',
          '-'
        ],
        workingDirectory: root);
    final error = p.stderr.transform(utf8.decoder).join();
    final output = p.stdout.drain<void>();
    p.stdin.add(utf8.encode(header + block));
    await p.stdin.close();
    final code = await p.exitCode;
    await output;
    final reason = await error;
    if (code != 0) throw Exception(reason);
  }
}

class Forge {
  final Uri base;
  final String token;
  Forge(this.base, this.token);
  static Uri server(Uri web) => web.replace(
      pathSegments: web.pathSegments.take(web.pathSegments.length - 2));
  Future<dynamic> request(String path, {Map<String, dynamic>? data}) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse(
          base.toString().replaceFirst(RegExp(r'/$'), '') + '/api/v1/' + path);
      if (uri.scheme != 'https' || uri.origin != base.origin)
        throw const FormatException();
      final req = await client.openUrl(data == null ? 'GET' : 'POST', uri);
      req.followRedirects = false;
      req.headers.set('Authorization', 'token $token');
      if (data != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(data)));
      }
      final response = await req.close().timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300)
        throw GiteaHttpError(response.statusCode);
      return jsonDecode(await response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 30)));
    } finally {
      client.close(force: true);
    }
  }

  String endpoint(Uri web) =>
      'repos/' +
      web.pathSegments
          .skip(web.pathSegments.length - 2)
          .map(Uri.encodeComponent)
          .join('/');
}
