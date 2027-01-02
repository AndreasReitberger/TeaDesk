import 'package:desktop_drop/desktop_drop.dart';
import 'image_diff.dart';
import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'dart:async';
import 'services.dart';
import 'workspace.dart';
import 'diff_pane.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'l10n/generated/app_localizations.dart';
import 'language_menu.dart';

const mint = Color(0xff70e1ba),
    panel = Color(0xff19232d),
    bg = Color(0xff101820);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(TeaDesk(prefs: prefs));
}

Future<bool> launchExternalUrl(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

class TeaDesk extends StatefulWidget {
  const TeaDesk(
      {super.key,
      required this.prefs,
      this.launchExternal = launchExternalUrl});
  final Future<bool> Function(Uri) launchExternal;
  final SharedPreferences prefs;
  @override
  State<TeaDesk> createState() => _TeaDeskState();
}

class _TeaDeskState extends State<TeaDesk> {
  late bool light = widget.prefs.getBool('light') ?? false;
  void toggleTheme() {
    setState(() => light = !light);
    widget.prefs.setBool('light', light);
  }

  late Locale locale =
      Locale(widget.prefs.getString('language') == 'de' ? 'de' : 'en');
  Future<bool> selectLanguage(Locale next) async {
    setState(() => locale = next);
    try {
      return await widget.prefs.setString('language', next.languageCode);
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      debugShowCheckedModeBanner: false,
      title: 'TeaDesk – Desktop Client for Gitea',
      theme: light
          ? ThemeData(
              colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xff067052),
                  primary: const Color(0xff046d54),
                  surface: const Color(0xfff5f8fa)),
              scaffoldBackgroundColor: Colors.white,
              inputDecorationTheme: const InputDecorationTheme(
                  border: OutlineInputBorder(), isDense: true))
          : ThemeData(
              brightness: Brightness.dark,
              scaffoldBackgroundColor: bg,
              colorScheme: ColorScheme.fromSeed(
                  seedColor: mint,
                  brightness: Brightness.dark,
                  surface: panel,
                  primary: mint),
              inputDecorationTheme: const InputDecorationTheme(
                  border: OutlineInputBorder(), isDense: true),
              dividerColor: Colors.white12),
      home: Desk(
          launchExternal: widget.launchExternal,
          onLanguage: selectLanguage,
          onTheme: toggleTheme));
}

class Desk extends StatefulWidget {
  const Desk(
      {super.key,
      required this.onLanguage,
      required this.onTheme,
      required this.launchExternal});
  final Future<bool> Function(Uri) launchExternal;
  final Future<bool> Function(Locale) onLanguage;
  final VoidCallback onTheme;
  @override
  State<Desk> createState() => _Desk();
}

class _Desk extends State<Desk> with WidgetsBindingObserver {
  bool get light => Theme.of(context).brightness == Brightness.light;
  Color get panel => light ? const Color(0xfff3f6f9) : const Color(0xff19232d);
  Color get mint => light ? const Color(0xff046d54) : const Color(0xff70e1ba);
  Color get secondary => light ? Colors.black54 : Colors.white70;
  final drafts = <String, (String, String)>{};
  List<String> pinned = [];
  String get draftKey => root + '|' + w.branch;
  void remember() {
    if (repo != null && !amend) drafts[draftKey] = (summary.text, body.text);
  }

  void updateRecent() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('recent', recent);
    await prefs.setStringList('pinned', pinned);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        repo != null &&
        !busy &&
        ModalRoute.of(context)?.isCurrent == true) {
      run(() => refresh());
    }
  }

  AppLocalizations get t => AppLocalizations.of(context)!;
  Workspace? repo;
  Workspace get w => repo!;
  List<String> recent = [];
  final summary = TextEditingController(),
      body = TextEditingController(),
      search = TextEditingController();
  bool busy = false,
      history = false,
      ignoreSpace = false,
      split = false,
      amend = false;
  int generation = 0, limit = 100;
  String selected = '', detail = '', caption = '', commitPath = '';
  List<String> paths = [];
  Revision? current;
  Change? active;
  bool indexed = false;
  PreviewStatus? status;
  String get root => w.root;
  String name(String value) => value.split(RegExp(r'[/\\]')).last;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SharedPreferences.getInstance().then((prefs) {
      if (mounted)
        setState(() {
          recent = prefs.getStringList('recent') ?? [];
          pinned = prefs.getStringList('pinned') ?? [];
        });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    summary.dispose();
    body.dispose();
    search.dispose();
    super.dispose();
  }

  void notify(String text) {
    if (mounted)
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted)
        notify(e is GiteaHttpError ? t.httpError(e.status) : e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void clearDraft() {
    summary.clear();
    body.clear();
    amend = false;
  }

  Future<void> refresh([String? path]) async {
    final next =
        await Workspace.read(path ?? root, limit: path == null ? limit : 100);
    if (!mounted) return;
    final changed = repo?.root != next.root;
    final switching = changed || repo?.branch != next.branch;
    if (switching) remember();
    if (switching || amend && repo?.head != next.head) clearDraft();
    if (changed) {
      history = false;
      limit = 100;
      search.clear();
    }
    repo = next;
    if (switching) {
      final draft = drafts[draftKey];
      if (draft != null) {
        summary.text = draft.$1;
        body.text = draft.$2;
      }
    }
    setState(() {
      recent = [root, ...recent.where((r) => r != root)].take(10).toList();
    });
    final prior = selected;
    choose(keep: !changed ? prior : null);
    if (path != null)
      await (await SharedPreferences.getInstance())
          .setStringList('recent', recent);
  }

  void choose({String? keep}) {
    generation++;
    detail = '';
    status = null;
    selected = '';
    current = null;
    paths = [];
    active = null;
    caption = '';
    if (history) {
      if (w.history.isNotEmpty)
        showCommit(w.history
            .firstWhere((c) => c.sha == keep, orElse: () => w.history.first));
    } else if (w.files.isNotEmpty) {
      final f = w.files
          .firstWhere((e) => e.path == keep, orElse: () => w.files.first);
      showFile(f, !f.pending);
    }
  }

  Future<void> inspect(String label, Future<String> data) async {
    final ticket = ++generation;
    setState(() {
      caption = label;
      detail = '';
      status = PreviewStatus.loading;
    });
    PreviewStatus? state;
    String text = '';
    try {
      text = await data;
      if (text.isEmpty) state = PreviewStatus.noText;
    } on PreviewStatus catch (e) {
      state = e;
    } catch (e) {
      text = e.toString();
    }
    if (mounted && ticket == generation)
      setState(() {
        detail = text;
        status = state;
      });
  }

  void showFile(Change file, bool staged) {
    active = file;
    indexed = staged;
    selected = file.path;
    inspect(file.path, preview(root, file, staged, ignoreSpace: ignoreSpace));
  }

  void showCommit(Revision c, [String? file]) {
    current = c;
    selected = c.sha;
    commitPath = file ?? '';
    if (file == null) {
      paths = [];
      w.paths(c.sha).then((list) {
        if (mounted && current == c) setState(() => paths = list);
      }, onError: (Object e) => notify(e.toString()));
    }
    inspect(c.short + '   ' + (file ?? c.subject),
        w.diff(c.sha, file, ignoreSpace: ignoreSpace));
  }

  Future<void> mutate(Future<void> Function() task, {String? done}) =>
      run(() async {
        try {
          await task();
        } finally {
          await refresh();
        }
        if (done != null) notify(done);
      });
  Future<void> command(List<String> args, {String? done}) => mutate(() async {
        await w.call(args);
      }, done: done);
  Future<bool> confirm(String action, String detail) async =>
      await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: Text(action),
                  content: SelectableText(detail),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(t.cancel)),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(action))
                  ])) ??
      false;
  Future<void> guarded(String label, String details, List<String> args) async {
    if (await confirm(label, details)) await command(args);
  }

  Future<String?> ask(String label, String prompt,
      {String value = '', bool secret = false, bool optional = false}) async {
    String input = value;
    return showDialog<String>(
        context: context,
        builder: (ctx) {
          void submit() {
            if (optional || input.trim().isNotEmpty)
              Navigator.pop(ctx, input.trim());
          }

          return AlertDialog(
              title: Text(label),
              content: SizedBox(
                  width: 410,
                  child: TextFormField(
                      initialValue: value,
                      autofocus: true,
                      obscureText: secret,
                      maxLines: optional ? 4 : 1,
                      decoration: InputDecoration(labelText: prompt),
                      onChanged: (v) => input = v,
                      onFieldSubmitted: (_) => submit())),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx), child: Text(t.cancel)),
                FilledButton(onPressed: submit, child: Text(label))
              ]);
        });
  }

  Future<String?> pick(String title, List<String> options) async {
    String q = '';
    return showDialog<String>(
        context: context,
        builder: (ctx) => StatefulBuilder(builder: (ctx, update) {
              final shown =
                  options.where((e) => e.toLowerCase().contains(q)).toList();
              return AlertDialog(
                  title: Text(title),
                  content: SizedBox(
                      width: 480,
                      height: 350,
                      child: Column(children: [
                        TextField(
                            autofocus: true,
                            decoration: InputDecoration(
                                prefixIcon: const Icon(Icons.search),
                                hintText: t.filter),
                            onChanged: (s) =>
                                update(() => q = s.toLowerCase())),
                        Expanded(
                            child: ListView.builder(
                                itemCount: shown.length,
                                itemBuilder: (_, i) => ListTile(
                                    title: Text(shown[i]),
                                    onTap: () => Navigator.pop(ctx, shown[i]))))
                      ])),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: Text(t.cancel))
                  ]);
            }));
  }

  Future<void> open() async {
    final path = await getDirectoryPath();
    if (path != null) await run(() => refresh(path));
  }

  Future<void> create() async {
    final parent = await getDirectoryPath();
    if (parent == null) return;
    final folder = await ask(t.createRepo, t.repoName);
    if (folder == null) return;
    await run(() async {
      final target = await destination(parent, folder);
      await git(parent, ['init', '-b', 'main', '--', target]);
      await refresh(target);
    });
  }

  Future<String> destination(String parent, String folder) async {
    final target = '$parent/$folder';
    if (!RegExp(r'^[\w.-][\w. -]*$').hasMatch(folder) ||
        folder.endsWith('.') ||
        await FileSystemEntity.type(target, followLinks: false) !=
            FileSystemEntityType.notFound) throw Exception(t.invalidFolder);
    return target;
  }

  Future<void> clone({bool manual = false}) async {
    final url = manual
        ? await ask(t.cloneUrl, t.url)
        : await showDialog<String>(
            context: context, builder: (_) => const Catalog());
    if (url == null) return;
    if (webAddress(url) == null) {
      notify(t.invalidServer);
      return;
    }
    final parent = await getDirectoryPath(confirmButtonText: t.cloneHere);
    if (parent == null) return;
    await run(() async {
      final folder = webAddress(url)!.pathSegments.last;
      final target = await destination(parent, folder);
      await git(parent, ['clone', '--', url, target]);
      await refresh(target);
    });
  }

  Future<void> branchAction(String action) async {
    final other = w.branches.where((b) => b != w.branch).toList();
    switch (action) {
      case 'new':
        final b = await ask(t.newBranch, t.branchName);
        if (b != null) await command(['switch', '-c', b]);
      case 'filter':
        final b = await pick(t.branchFilter, other);
        if (b != null) await branchAction('b:' + b);
      case 'squash':
        final b = await pick(t.squashMerge, [...other, ...w.remoteBranches]);
        if (b != null)
          await guarded(
              t.squashMerge,
              b + ' → ' + w.branch + '\n' + t.squashInfo,
              ['merge', '--squash', '--', b]);
      case 'remote':
        final b = await pick(t.remoteBranches, w.remoteBranches);
        if (b != null &&
            (w.files.isEmpty || await confirm(t.switchBranch, t.carry)))
          await command(['switch', '--track', '--', b]);
      case 'rename':
        final b = await ask(t.rename, t.branchName, value: w.branch);
        if (b != null) await command(['branch', '-m', '--', w.branch, b]);
      case 'delete':
        final b = await pick(t.deleteBranch, other);
        if (b != null)
          await guarded(t.deleteBranch, b, ['branch', '-d', '--', b]);
      case 'merge':
      case 'rebase':
      case 'compare':
        final label = action == 'merge'
            ? t.merge
            : action == 'rebase'
                ? t.rebase
                : t.compare;
        final b = await pick(label, [...other, ...w.remoteBranches]);
        if (b == null) return;
        if (action == 'compare') {
          setState(() {
            history = false;
            current = null;
            paths = [];
            search.clear();
            active = null;
            selected = '';
          });
          await inspect(
              '$b → ' + w.branch,
              w.call([
                'diff',
                '--no-ext-diff',
                '--no-textconv',
                '$b...HEAD',
                '--'
              ]));
        } else {
          await guarded(
              label,
              '$b → ' + w.branch + (action == 'rebase' ? '\n' + t.rewrite : ''),
              action == 'merge'
                  ? ['merge', '--no-edit', '--', b]
                  : ['rebase', '--', b]);
        }
      default:
        final b = action.substring(2);
        if (w.files.isEmpty || await confirm(t.switchBranch, t.carry))
          await command(['switch', '--', b]);
    }
  }

  Future<void> tag(String sha) async {
    final name = await ask(t.createTag, t.tagName);
    if (name != null) await command(['tag', '--', name, sha]);
  }

  Future<void> stash() async {
    if (await confirm(t.stash, t.stashInfo))
      await command(['stash', 'push', '-u', '-m', 'TeaDesk · ' + w.branch]);
  }

  Future<void> applyStash() async {
    final labels = [
      for (final entry in w.stashes)
        entry.substring(0, 8) + '  ' + entry.split('\t').last
    ];
    final chosen = await pick(t.restoreStash, labels);
    if (chosen == null) return;
    final index = labels.indexOf(chosen);
    final sha = w.stashes[index].split('\t').first;
    final result = await pick(
        chosen, [t.stashPreview, if (w.clean) t.restoreStash, t.dropStash]);
    if (result == t.stashPreview) {
      setState(() {
        active = null;
        current = null;
        paths = [];
        selected = '';
      });
      await inspect(
          chosen,
          w.call([
            'stash',
            'show',
            '-p',
            '--include-untracked',
            '--no-ext-diff',
            '--no-textconv',
            sha
          ]));
    } else if (result == t.restoreStash) {
      await guarded(t.restoreStash, chosen, ['stash', 'apply', '--index', sha]);
    } else if (result == t.dropStash &&
        await confirm(t.dropStash, chosen + '\n' + t.confirmDrop)) {
      await mutate(() async {
        final ref = 'stash@{' + index.toString() + '}';
        if ((await w.call(['rev-parse', ref])).trim() != sha)
          throw Exception(t.externalChanges);
        await w.call(['stash', 'drop', ref]);
      });
    }
  }

  Future<void> commit() async {
    if (!canSave) return;
    if (amend && !await confirm(t.amend, t.rewrite)) return;
    await mutate(() async {
      final currentHead =
          (await w.call(['rev-parse', '--verify', '-q', 'HEAD'], ok: [0, 1]))
              .trim();
      if (currentHead != w.head ||
          (await w.call(['branch', '--show-current'])).trim() != w.branch)
        throw Exception(t.externalChanges);
      await w.call([
        'commit',
        if (amend) '--amend',
        '-m',
        summary.text.trim(),
        if (body.text.trim().isNotEmpty) ...['-m', body.text.trim()]
      ]);
      clearDraft();
    }, done: t.commitDone);
  }

  bool get canSave =>
      w.canCommit &&
      (amend || w.files.any((f) => f.staged) || w.operation == 'merge') &&
      summary.text.trim().isNotEmpty;
  Future<void> toggleAmend() async {
    if (amend) {
      setState(clearDraft);
      return;
    }
    if ((summary.text.isNotEmpty || body.text.isNotEmpty) &&
        !await confirm(t.amend, t.replaceDraft)) return;
    await run(() async {
      final text =
          (await w.call(['log', '-1', '--format=%s%x00%b'])).split('\x00');
      setState(() {
        amend = true;
        summary.text = text.first;
        body.text = text.last.trimRight();
      });
    });
  }

  Future<void> revisionAction(String action, Revision c) async {
    switch (action) {
      case 'online':
        await visit('/commit/' + c.sha);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: c.sha));
        notify(t.copied);
      case 'tag':
        await tag(c.sha);
      case 'branch':
        final b = await ask(t.newBranch, t.branchName);
        if (b != null) await command(['switch', '-c', b, c.sha]);
      case 'pick':
        final target = await pick(t.cherry, w.branches);
        if (target != null &&
            await confirm(t.cherry, c.subject + ' → ' + target)) {
          await mutate(() async {
            if (target != w.branch) await w.call(['switch', '--', target]);
            await w.call(['cherry-pick', c.sha]);
          });
        }
      case 'revert':
        await guarded(t.revert, c.subject, ['revert', '--no-edit', c.sha]);
      case 'checkout':
        await guarded(t.checkout, t.detached, ['switch', '--detach', c.sha]);
      case 'undo':
        if (!await confirm(t.undo, t.undoHelp)) return;
        await mutate(() async {
          if ((await w.call(['rev-parse', 'HEAD'])).trim() != c.sha)
            throw Exception(t.refresh);
          final text = await w.call(['log', '-1', '--format=%b']);
          await w.call(['reset', '--soft', 'HEAD^']);
          summary.text = c.subject;
          body.text = text.trimRight();
          history = false;
          amend = false;
          search.clear();
        });
    }
  }

  Future<void> setRemote() async {
    final address =
        await ask(t.remoteUrl, t.url, value: w.web == null ? '' : w.origin);
    if (address == null) return;
    if (webAddress(address) == null) {
      notify(t.invalidServer);
      return;
    }
    await guarded(t.remoteUrl, address,
        ['remote', w.origin.isEmpty ? 'add' : 'set-url', 'origin', address]);
  }

  Future<void> visit(String suffix) async {
    final url = w.web;
    if (url == null) {
      notify(t.remoteUrl);
      return;
    }
    await openLink(Uri.parse('$url$suffix'));
  }

  Future<void> openLink(Uri uri) async {
    if (!{'https', 'vscode'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) return;
    if (!await confirm(t.openExternal, uri.toString()) || !mounted) return;
    await run(() async {
      if (!await widget.launchExternal(uri)) {
        notify(uri.toString());
      }
    });
  }

  Future<void> external(String program) async {
    if (program != 'explorer' && program != 'terminal') {
      return openLink(Uri(
          scheme: 'vscode',
          host: 'file',
          path: Platform.isWindows ? '/$root' : root));
    }
    await run(() async {
      if (!Platform.isWindows) {
        final terminal = program == 'terminal';
        await Process.start(
            Platform.isMacOS
                ? 'open'
                : terminal
                    ? 'x-terminal-emulator'
                    : 'xdg-open',
            Platform.isMacOS
                ? [
                    if (terminal) ...['-a', 'Terminal'],
                    root
                  ]
                : [if (!terminal) root],
            workingDirectory: root,
            mode: ProcessStartMode.detached);
      } else if (program == 'explorer') {
        await Process.start(
            'explorer.exe', [Directory(root).path.replaceAll('/', '\\')],
            mode: ProcessStartMode.detached);
      } else if (program == 'terminal') {
        await Process.start('cmd.exe', ['/D', '/K'],
            workingDirectory: root, mode: ProcessStartMode.detached);
      }
    });
  }

  Future<Forge?> credentials(Uri server) async {
    final token = await ask(t.connect + ' · ' + server.toString(), t.apiToken,
        secret: true);
    return token == null ? null : Forge(server, token);
  }

  Future<void> publishRepo() async {
    final address = await ask(t.publishRepo, t.server);
    if (address == null) return;
    Uri base;
    try {
      base = serverUri(address);
    } catch (_) {
      notify(t.invalidServer);
      return;
    }
    final api = await credentials(base);
    if (api == null) return;
    final project = await ask(t.publishRepo, t.repoName, value: name(root));
    if (project == null ||
        !await confirm(t.publishRepo, '$base\n$project\n' + t.privateInfo))
      return;
    await mutate(() async {
      final result = await api.request('user/repos', data: {
        'name': project,
        'private': true,
        'auto_init': false,
        if (w.branch.isNotEmpty) 'default_branch': w.branch
      });
      final address = result['clone_url'] as String;
      if (webAddress(address)?.origin != base.origin ||
          !address.startsWith('https://')) throw Exception(t.invalidServer);
      await w.call(['remote', 'add', 'origin', address]);
    });
  }

  Future<void> forge(String kind) async {
    if (!w.supportsForge) return;
    final web = w.web!;
    final api = await credentials(Forge.server(web));
    if (api == null) return;
    final endpoint = api.endpoint(web);
    if (kind == 'new') {
      final base = await ask(t.createPr, t.target, value: 'main');
      if (base == null) return;
      final label =
          await ask(t.createPr, t.prTitle, value: w.history.first.subject);
      if (label == null) return;
      final description = await ask(t.createPr, t.prBody, optional: true);
      if (description == null) return;
      if (!await confirm(t.createPr, w.upstream + ' → $base\n$label')) return;
      await run(() async {
        final data = await api.request('$endpoint/pulls', data: {
          'title': label,
          'base': base,
          'head': w.upstream.substring('origin/'.length),
          'body': description
        });
        notify(t.created + ' #' + data['number'].toString());
      });
      return;
    }
    List items = [];
    await run(() async {
      items = await api.request('$endpoint/$kind?state=open&limit=50' +
          (kind == 'issues' ? '&type=issues' : '')) as List;
      if (items.isEmpty) notify(t.noResults);
    });
    if (items.isEmpty) return;
    final choice = await pick(
        kind == 'pulls' ? t.pullRequests : t.issues,
        items
            .map((e) =>
                '#' + e['number'].toString() + '   ' + e['title'].toString())
            .toList());
    if (choice == null) return;
    final id = int.parse(choice.split(' ').first.substring(1));
    if (kind == 'pulls' && w.clean) {
      final next = await pick(choice, [t.viewOnline, t.checkoutPr]);
      if (next == null) return;
      if (next == t.checkoutPr) {
        await mutate(() async {
          await w.call(['fetch', 'origin', 'refs/pull/$id/head']);
          await w.call(['switch', '-c', 'pr-$id', 'FETCH_HEAD']);
        });
        return;
      }
    }
    await visit('/$kind/$id');
  }

  PopupMenuItem<String> item(String id, String label, IconData icon,
          {bool enabled = true}) =>
      PopupMenuItem(
          value: id,
          enabled: enabled,
          height: 39,
          child: Row(children: [
            Icon(icon, size: 17),
            const SizedBox(width: 12),
            Expanded(
                child:
                    Text(label, maxLines: 1, overflow: TextOverflow.ellipsis))
          ]));
  Widget block(IconData icon, String label, String value, {bool drop = true}) =>
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(children: [
            Icon(icon, size: 21, color: mint),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: secondary, fontSize: 11)),
                  Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 14))
                ])),
            if (drop) const Icon(Icons.expand_more, size: 17)
          ]));
  Widget repos() => PopupMenuButton<String>(
      tooltip: t.yourRepos,
      position: PopupMenuPosition.under,
      onSelected: (id) {
        switch (id) {
          case 'open':
            open();
          case 'create':
            create();
          case 'clone':
            clone();
          case 'url':
            clone(manual: true);
          case 'home':
            setState(() {
              remember();
              repo = null;
              generation++;
            });
          case 'pin':
            setState(() {
              if (!pinned.remove(root)) pinned.add(root);
            });
            updateRecent();
          case 'find':
            pick(t.yourRepos, {...pinned, ...recent}.toList()).then((path) {
              if (path != null) run(() => refresh(path));
            });
          default:
            run(() => refresh(id));
        }
      },
      itemBuilder: (_) => [
            item('home', 'TeaDesk', Icons.home_outlined),
            item('open', t.openFolder, Icons.folder_open),
            item('create', t.createRepo, Icons.create_new_folder_outlined),
            item('clone', t.cloneGitea, Icons.cloud_download_outlined),
            item('url', t.cloneUrl, Icons.link),
            if (repo != null)
              item('pin', pinned.contains(root) ? t.unpin : t.addFavorite,
                  Icons.star_outline),
            if (recent.isNotEmpty || pinned.isNotEmpty) ...[
              const PopupMenuDivider(),
              item('find', t.search, Icons.search),
              for (final r in {...pinned, ...recent})
                item(
                    r,
                    name(r),
                    r == repo?.root
                        ? Icons.check
                        : pinned.contains(r)
                            ? Icons.star
                            : Icons.folder_outlined)
            ]
          ],
      child: block(Icons.inventory_2_outlined, t.currentRepo,
          repo == null ? 'TeaDesk' : name(root)));
  Widget branches() => PopupMenuButton<String>(
      tooltip: t.branches,
      enabled: w.operation.isEmpty,
      position: PopupMenuPosition.under,
      onSelected: branchAction,
      itemBuilder: (_) => [
            item('new', t.newBranch, Icons.add),
            item('filter', t.branchFilter, Icons.search),
            item('remote', t.remoteBranches, Icons.cloud_outlined,
                enabled: w.remoteBranches.isNotEmpty),
            item('compare', t.compare, Icons.compare_arrows),
            item('merge', t.merge, Icons.merge,
                enabled: w.clean && w.branch.isNotEmpty),
            item('squash', t.squashMerge, Icons.compress,
                enabled: w.clean && w.branch.isNotEmpty),
            item('rebase', t.rebase, Icons.timeline,
                enabled: w.clean && w.branch.isNotEmpty),
            item('rename', t.rename, Icons.edit_outlined,
                enabled: w.branch.isNotEmpty),
            item('delete', t.deleteBranch, Icons.delete_outline,
                enabled: w.branches.length > 1),
            const PopupMenuDivider(),
            for (final b in w.branches)
              item('b:$b', b, b == w.branch ? Icons.check : Icons.fork_right,
                  enabled: b != w.branch)
          ],
      child: block(Icons.account_tree_outlined, t.currentBranch,
          w.branch.isEmpty ? 'Detached HEAD' : w.branch));
  String get remote => w.remote.isEmpty ? 'origin' : w.remote;
  Future<void> fetch() => command(['fetch', remote], done: t.fetchDone);
  Future<void> push() => !w.upstream.startsWith('$remote/')
      ? command(['push'], done: t.pushDone)
      : command([
          'push',
          remote,
          'HEAD:refs/heads/' + w.upstream.substring(remote.length + 1)
        ], done: t.pushDone);
  Future<void> pull() => command(['pull', '--ff-only'], done: t.pullDone);
  Future<void> publish() =>
      guarded(t.publishBranch, w.branch + ' → origin', w.publish);
  bool get connected => w.origin.isNotEmpty || w.remote.isNotEmpty;
  Widget syncButton() {
    final label = !connected
        ? t.publishRepo
        : w.upstream.isEmpty
            ? t.publishBranch
            : w.behind > 0
                ? 'Pull $remote'
                : w.ahead > 0
                    ? 'Push $remote'
                    : 'Fetch $remote';
    return InkWell(
        onTap: w.operation.isNotEmpty
            ? null
            : !connected
                ? publishRepo
                : w.upstream.isEmpty
                    ? (w.branch.isEmpty || w.head.isEmpty ? null : publish)
                    : w.behind > 0
                        ? pull
                        : w.ahead > 0
                            ? push
                            : fetch,
        child: block(
            !connected || w.upstream.isEmpty
                ? Icons.cloud_upload_outlined
                : w.behind > 0
                    ? Icons.south
                    : w.ahead > 0
                        ? Icons.north
                        : Icons.sync,
            label,
            w.upstream.isEmpty
                ? t.noTracking
                : '↓ ' +
                    w.behind.toString() +
                    '   ↑ ' +
                    w.ahead.toString() +
                    '   ' +
                    w.upstream,
            drop: false));
  }

  Widget more() => PopupMenuButton<String>(
      tooltip: t.actions,
      onSelected: (a) async {
        switch (a) {
          case 'fetch':
            await fetch();
          case 'pull':
            await pull();
          case 'push':
            await push();
          case 'url':
            await setRemote();
          case 'stash':
            await stash();
          case 'restore':
            await applyStash();
          case 'web':
            await visit('');
          case 'new':
          case 'pulls':
          case 'issues':
            await forge(a);
          case 'newIssue':
            await visit('/issues/new');
          case 'publishTag':
            final name = await pick(t.publishTag, w.tags);
            if (name != null)
              await guarded(
                  t.publishTag, name, ['push', 'origin', 'refs/tags/' + name]);
          case 'tags':
            final tagName = await pick(t.tags, w.tags);
            if (tagName != null)
              await guarded(t.checkout, tagName + '\n' + t.detached,
                  ['switch', '--detach', 'refs/tags/$tagName']);
          case 'tag':
            await tag(w.head);
          case 'identity':
            final user = await ask(t.identity, t.userName);
            if (user == null) return;
            final email = await ask(t.identity, 'Email');
            if (email == null) return;
            await mutate(() async {
              await w.call(['config', '--local', 'user.name', user]);
              await w.call(['config', '--local', 'user.email', email]);
            });
          default:
            await external(a);
        }
      },
      itemBuilder: (_) => [
            item('fetch', 'Fetch $remote', Icons.sync, enabled: connected),
            item('pull', 'Pull $remote', Icons.south,
                enabled: w.upstream.isNotEmpty && w.operation.isEmpty),
            item('push', 'Push $remote', Icons.north,
                enabled: w.upstream.isNotEmpty && w.operation.isEmpty),
            item('url', t.remoteUrl, Icons.link),
            item('identity', t.identity, Icons.person_outline),
            const PopupMenuDivider(),
            item('stash', t.stash, Icons.archive_outlined,
                enabled: w.head.isNotEmpty &&
                    !w.clean &&
                    !w.conflicts &&
                    w.operation.isEmpty),
            item('restore', t.restoreStash, Icons.unarchive_outlined,
                enabled: w.stashes.isNotEmpty),
            item('tag', t.createTag, Icons.sell_outlined,
                enabled: w.head.isNotEmpty),
            item('publishTag', t.publishTag, Icons.upload,
                enabled: w.tags.isNotEmpty && w.origin.isNotEmpty),
            item('tags', t.tags, Icons.local_offer_outlined,
                enabled: w.tags.isNotEmpty && w.clean),
            const PopupMenuDivider(),
            item('web', t.viewOnline, Icons.open_in_new,
                enabled: w.web != null),
            item('new', t.createPr, Icons.call_merge,
                enabled: w.supportsForge &&
                    w.branch.isNotEmpty &&
                    w.history.isNotEmpty &&
                    w.ahead == 0 &&
                    w.remote == 'origin' &&
                    w.upstream.startsWith('origin/')),
            item('pulls', t.pullRequests, Icons.fork_right,
                enabled: w.supportsForge),
            item('newIssue', t.newIssue, Icons.add, enabled: w.web != null),
            item('issues', t.issues, Icons.error_outline,
                enabled: w.supportsForge),
            const PopupMenuDivider(),
            item('explorer', t.explorer, Icons.folder_open),
            item('terminal', t.terminal, Icons.terminal),
            item('editor', 'Visual Studio Code', Icons.code)
          ]);
  Widget top() => Material(
      color: light ? const Color(0xffe6edf2) : const Color(0xff202c38),
      child: SizedBox(
          height: 66,
          child: Row(children: [
            Expanded(flex: 12, child: repos()),
            if (repo != null) ...[
              const VerticalDivider(width: 1),
              Expanded(flex: 11, child: branches()),
              const VerticalDivider(width: 1),
              Expanded(flex: 12, child: syncButton()),
              IconButton(
                  onPressed: () => run(() => refresh()),
                  tooltip: t.refresh,
                  icon: const Icon(Icons.refresh, size: 20)),
              more()
            ] else
              const Spacer(),
            IconButton(
                tooltip: t.projectRepo,
                onPressed: () => openLink(
                    Uri.https('github.com', '/AndreasReitberger/TeaDesk')),
                icon: const Icon(Icons.code)),
            IconButton(
                tooltip: t.toggleTheme,
                onPressed: widget.onTheme,
                icon: Icon(
                    light
                        ? Icons.dark_mode_outlined
                        : Icons.light_mode_outlined,
                    size: 19)),
            LanguageMenu(onSelected: (next) async {
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              if (!await widget.onLanguage(next) && mounted)
                notify(t.saveFailed);
            }),
            const SizedBox(width: 8)
          ])));
  Widget welcome() => Center(
      child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: SizedBox(
              width: 580,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.account_tree_rounded, color: mint, size: 42),
                    const SizedBox(height: 14),
                    Text(t.yourRepos,
                        style: TextStyle(
                            fontSize: 30, fontWeight: FontWeight.bold)),
                    Text(t.intro, style: TextStyle(color: secondary)),
                    const SizedBox(height: 20),
                    Wrap(spacing: 10, runSpacing: 10, children: [
                      FilledButton.icon(
                          onPressed: open,
                          icon: const Icon(Icons.folder_open),
                          label: Text(t.openFolder)),
                      OutlinedButton.icon(
                          onPressed: () => clone(),
                          icon: const Icon(Icons.cloud_download_outlined),
                          label: Text(t.cloneGitea))
                    ]),
                    Wrap(children: [
                      TextButton.icon(
                          onPressed: create,
                          icon: const Icon(Icons.add),
                          label: Text(t.createRepo)),
                      TextButton.icon(
                          onPressed: () => clone(manual: true),
                          icon: const Icon(Icons.link),
                          label: Text(t.cloneUrl))
                    ]),
                    Text(t.dropHere,
                        style: TextStyle(color: secondary, fontSize: 12)),
                    if (recent.isNotEmpty || pinned.isNotEmpty) ...[
                      const Divider(height: 32),
                      Text(t.recent,
                          style: TextStyle(
                              fontSize: 11, color: mint, letterSpacing: 1.6)),
                      for (final r in {...pinned, ...recent})
                        ListTile(
                            leading: const Icon(Icons.folder_outlined),
                            title: Text(name(r)),
                            subtitle: Text(r),
                            trailing: IconButton(
                                tooltip: t.removeRecent,
                                onPressed: () {
                                  setState(() {
                                    recent.remove(r);
                                    pinned.remove(r);
                                  });
                                  updateRecent();
                                },
                                icon: const Icon(Icons.close)),
                            onTap: () => run(() => refresh(r)))
                    ]
                  ]))));
  void tab(bool log) {
    setState(() {
      history = log;
      search.clear();
      choose();
    });
  }

  Widget tabButton(bool log, String label) => Expanded(
      child: InkWell(
          onTap: () => tab(log),
          child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  border: Border(
                      bottom: BorderSide(
                          width: 2,
                          color: history == log
                              ? mint
                              : light
                                  ? Colors.black12
                                  : Colors.white12))),
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      color: history == log ? mint : secondary,
                      fontWeight: FontWeight.w600)))));
  Widget fileTile(Change f) {
    final staged = f.staged && !f.pending;
    return Material(
        color: selected == f.path ? mint.withAlpha(29) : Colors.transparent,
        child: InkWell(
            onTap: () => showFile(f, staged),
            child: SizedBox(
                height: 36,
                child: Row(children: [
                  if (f.conflict)
                    IconButton(
                        icon: const Icon(Icons.warning_amber,
                            color: Colors.amber, size: 17),
                        tooltip: t.resolved,
                        onPressed: () =>
                            guarded(t.resolved, f.path, w.stage(true, f.path)))
                  else
                    Checkbox(
                        tristate: true,
                        value: f.staged && f.pending ? null : staged,
                        activeColor: mint,
                        onChanged: (_) => command(w.stage(!staged, f.path))),
                  Expanded(
                      child: Tooltip(
                          message: f.path,
                          child: Text(f.path,
                              style: TextStyle(fontSize: 13),
                              overflow: TextOverflow.ellipsis))),
                  Text(f.code.trim(),
                      style: TextStyle(
                          fontFamily: 'Consolas',
                          color: f.code.contains('D')
                              ? Colors.redAccent
                              : f.code.contains('M')
                                  ? Colors.amber
                                  : mint)),
                  const SizedBox(width: 12)
                ]))));
  }

  Future<void> coAuthor() async {
    final name = await ask(t.coAuthor, t.userName);
    if (name == null) return;
    final email = await ask(t.coAuthor, 'Email');
    if (email == null) return;
    body.text = body.text.trimRight() +
        (body.text.isEmpty ? '' : '\n\n') +
        'Co-authored-by: $name <$email>';
  }

  Future<void> ignoreFile(String path) async {
    if (!await confirm(t.ignoreFile, path)) return;
    await mutate(() async {
      final file = File('$root/.gitignore');
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type != FileSystemEntityType.file &&
          type != FileSystemEntityType.notFound)
        throw Exception(t.invalidFolder);
      final escaped =
          path.replaceAllMapped(RegExp(r'[*?\[\]\\]'), (m) => '\\' + m[0]!);
      await file.writeAsString('\n/$escaped\n',
          mode: FileMode.append, flush: true);
    });
  }

  Widget commitBox() => Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          border: Border(
              top: BorderSide(color: light ? Colors.black12 : Colors.white12))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
            controller: summary,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
                hintText: t.summary,
                prefixIcon: const Icon(Icons.edit_outlined, size: 16))),
        const SizedBox(height: 8),
        TextField(
            controller: body,
            minLines: 2,
            maxLines: 3,
            decoration: InputDecoration(
                hintText: t.description,
                suffixIcon: IconButton(
                    tooltip: t.coAuthor,
                    onPressed: coAuthor,
                    icon:
                        const Icon(Icons.person_add_alt_outlined, size: 17)))),
        if (w.head.isNotEmpty && w.operation.isEmpty && w.branch.isNotEmpty)
          Row(children: [
            Checkbox(value: amend, onChanged: (_) => toggleAmend()),
            Expanded(
                child: Text(t.amend,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12)))
          ]),
        const SizedBox(height: 6),
        FilledButton(
            onPressed: canSave ? commit : null,
            child: Text(amend ? t.amend : t.commitTo + ' ' + w.branch,
                maxLines: 1, overflow: TextOverflow.ellipsis))
      ]));
  Widget sidebar() {
    final q = search.text.toLowerCase();
    final files =
        w.files.where((f) => f.path.toLowerCase().contains(q)).toList();
    final commits = w.history
        .where((c) =>
            (c.sha + c.subject + c.author + c.date).toLowerCase().contains(q))
        .toList();
    final all = w.files.isNotEmpty && w.files.every((f) => !f.pending);
    return Container(
        width: MediaQuery.sizeOf(context).width < 950 ? 286 : 334,
        child: Material(
            color: panel,
            child: Column(children: [
              Row(children: [
                tabButton(false, t.changes(w.files.length)),
                tabButton(true, t.history)
              ]),
              Padding(
                  padding: const EdgeInsets.all(10),
                  child: TextField(
                      controller: search,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                          hintText: history ? t.filterHistory : t.filterFiles,
                          prefixIcon: const Icon(Icons.search, size: 18),
                          suffixIcon: q.isEmpty
                              ? null
                              : IconButton(
                                  onPressed: () => setState(search.clear),
                                  icon: const Icon(Icons.close, size: 16))))),
              if (history) ...[
                Expanded(
                    child: ListView.builder(
                        itemCount: commits.length,
                        itemBuilder: (_, i) {
                          final c = commits[i];
                          return ListTile(
                              dense: true,
                              selected: selected == c.sha,
                              selectedTileColor: mint.withAlpha(25),
                              onTap: () => showCommit(c),
                              title: Text(c.subject,
                                  maxLines: 2, overflow: TextOverflow.ellipsis),
                              subtitle: Text(c.author + '  ·  ' + c.date,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis));
                        })),
                if (w.history.length >= limit)
                  TextButton(
                      onPressed: () => run(() async {
                            limit += 100;
                            await refresh();
                          }),
                      child: Text(t.loadMore))
              ] else ...[
                Row(children: [
                  Checkbox(
                      tristate: true,
                      value: all
                          ? true
                          : w.files.any((f) => f.staged)
                              ? null
                              : false,
                      onChanged: w.files.isEmpty || w.conflicts
                          ? null
                          : (_) => command(w.stage(!all))),
                  Expanded(child: Text(all ? t.unstageAll : t.stageAll)),
                  if (w.files.any((f) => f.staged) && !all && !w.conflicts)
                    IconButton(
                        onPressed: () => command(w.stage(false)),
                        tooltip: t.unstageAll,
                        icon: const Icon(Icons.remove_done, size: 18))
                ]),
                Expanded(
                    child: ListView.builder(
                        itemCount: files.length,
                        itemBuilder: (_, i) => fileTile(files[i]))),
                if (w.stashes.isNotEmpty)
                  ListTile(
                      dense: true,
                      leading: const Icon(Icons.inventory_2_outlined),
                      title: Text(t.restoreStash),
                      trailing: Text(w.stashes.length.toString()),
                      onTap: applyStash),
                commitBox()
              ]
            ])));
  }

  Widget revisionMenu(Revision c) => PopupMenuButton<String>(
      tooltip: t.actions,
      onSelected: (v) => revisionAction(v, c),
      itemBuilder: (_) => [
            if (w.web != null) item('online', t.showCommit, Icons.open_in_new),
            item('copy', t.copySha, Icons.copy),
            item('branch', t.newBranch, Icons.fork_right, enabled: w.clean),
            item('tag', t.createTag, Icons.sell_outlined),
            item('checkout', t.checkout, Icons.history, enabled: w.clean),
            item('pick', t.cherry, Icons.content_copy,
                enabled: w.clean && w.branches.isNotEmpty),
            item('revert', t.revert, Icons.undo,
                enabled: w.clean && w.branch.isNotEmpty),
            if (c.sha == w.head && w.history.length > 1)
              item('undo', t.undo, Icons.restore,
                  enabled: w.clean &&
                      w.branch.isNotEmpty &&
                      (w.upstream.isEmpty || w.ahead > 0))
          ]);
  Widget viewer() {
    if (caption.isEmpty)
      return Center(
          child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(history ? Icons.history : Icons.check_circle_outline,
            size: 48, color: mint),
        const SizedBox(height: 14),
        Text(history ? t.noCommits : t.noChanges,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 19)),
        const SizedBox(height: 16),
        OutlinedButton.icon(
            onPressed: () => external('explorer'),
            icon: const Icon(Icons.folder_open),
            label: Text(t.explorer)),
        if (w.supportsForge &&
            w.remote == 'origin' &&
            w.upstream.startsWith('origin/') &&
            w.ahead == 0 &&
            w.branch.isNotEmpty)
          TextButton.icon(
              onPressed: () => forge('new'),
              icon: const Icon(Icons.call_merge),
              label: Text(t.createPr)),
        if (w.web != null)
          TextButton(onPressed: () => visit(''), child: Text(t.viewOnline)),
        if (w.clean &&
            w.upstream.isEmpty &&
            w.origin.isNotEmpty &&
            w.head.isNotEmpty &&
            w.branch.isNotEmpty)
          TextButton(onPressed: publish, child: Text(t.publishBranch))
      ])));
    final f = active, c = current;
    final content = switch (status) {
      PreviewStatus.loading => t.loading,
      PreviewStatus.noText => t.noText,
      PreviewStatus.noPreview => t.noPreview,
      PreviewStatus.tooLarge => t.tooLarge,
      PreviewStatus.binary => t.binary,
      null => detail
    };
    final patch =
        f != null && !f.conflict && !ignoreSpace ? Patch.parse(detail) : null;
    return Column(children: [
      Container(
          height: 50,
          color: panel,
          padding: const EdgeInsets.only(left: 14),
          child: Row(children: [
            Expanded(
                child: Tooltip(
                    message: caption,
                    child: Text(caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.w600)))),
            if (c != null && paths.isNotEmpty)
              IconButton(
                  icon: const Icon(Icons.list_alt, size: 19),
                  tooltip: t.files,
                  onPressed: () async {
                    final choice = await pick(t.files, [t.allFiles, ...paths]);
                    if (choice != null)
                      showCommit(c, choice == t.allFiles ? null : choice);
                  }),
            if (f?.code == '??' && f!.path != '.gitignore')
              IconButton(
                  tooltip: t.ignoreFile,
                  onPressed: () => ignoreFile(f.path),
                  icon: const Icon(Icons.visibility_off_outlined, size: 17)),
            if (f != null || c != null)
              IconButton(
                  tooltip: t.ignoreWhitespace,
                  onPressed: () {
                    setState(() => ignoreSpace = !ignoreSpace);
                    if (f != null) showFile(f, indexed);
                    if (c != null)
                      showCommit(c, commitPath.isEmpty ? null : commitPath);
                  },
                  icon:
                      Icon(Icons.space_bar, color: ignoreSpace ? mint : null)),
            IconButton(
                tooltip: split ? t.unified : t.split,
                icon: Icon(Icons.vertical_split_outlined,
                    color: split ? mint : null),
                onPressed: () => setState(() => split = !split)),
            if (c != null) revisionMenu(c),
            if (f != null &&
                f.pending &&
                !f.staged &&
                !f.conflict &&
                w.head.isNotEmpty &&
                w.operation.isEmpty)
              IconButton(
                  tooltip: t.discard,
                  icon: const Icon(Icons.restore, size: 19),
                  onPressed: () => guarded(
                          t.discard, f.path + '\n' + t.discardInfo, [
                        'stash',
                        'push',
                        '-u',
                        '-m',
                        'TeaDesk: ' + f.path,
                        '--',
                        f.path
                      ]))
          ])),
      if (f != null && f.staged && f.pending && !f.conflict)
        Row(children: [
          TextButton(
              onPressed: () => showFile(f, false), child: Text(t.workingTree)),
          TextButton(onPressed: () => showFile(f, true), child: Text(t.staged)),
          IconButton(
              onPressed: () => command(w.stage(false, f.path)),
              tooltip: t.unstage,
              icon: const Icon(Icons.remove))
        ]),
      if (f != null)
        Align(
            alignment: Alignment.centerLeft,
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Text(
                    f.conflict
                        ? t.conflict
                        : indexed
                            ? t.staged
                            : t.workingTree,
                    style: TextStyle(
                        color: f.conflict ? Colors.amber : mint,
                        fontSize: 12)))),
      Expanded(
          child: f != null && !f.conflict && ImageDiff.supports(f.path)
              ? ImageDiff(
                  key: ValueKey(generation),
                  root: root,
                  file: f,
                  staged: indexed)
              : DiffPane(
                  key: ValueKey('$generation/$split'),
                  text: content,
                  split: split,
                  patch: patch,
                  lineAction: indexed ? t.unstageLine : t.stageLine,
                  action: indexed ? t.unstageHunk : t.stageHunk,
                  onApply: (line) =>
                      mutate(() => patch!.apply(root, line, reverse: indexed))))
    ]);
  }

  Widget operationBar() => ColoredBox(
      color: light ? Colors.amber.shade100 : const Color(0xff46371e),
      child: Row(children: [
        const SizedBox(width: 16),
        Expanded(
            child: Text(
                w.operation + ' · ' + (w.conflicts ? t.conflict : t.inProgress),
                maxLines: 2)),
        TextButton(
            onPressed:
                w.conflicts ? null : () => command([w.operation, '--continue']),
            child: Text(t.proceed)),
        TextButton(
            onPressed: () =>
                guarded(t.abort, t.abortInfo, [w.operation, '--abort']),
            child: Text(t.abort))
      ]));
  @override
  Widget build(BuildContext context) => DropTarget(
      onDragDone: (d) async {
        if (!busy &&
            d.files.length == 1 &&
            ModalRoute.of(context)?.isCurrent == true) {
          final path = d.files.single.path;
          if (await Directory(path).exists() &&
              mounted &&
              await confirm(t.openFolder, path)) await run(() => refresh(path));
        }
      },
      child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyO, control: true): () {
              if (!busy) open();
            },
            const SingleActivator(LogicalKeyboardKey.f5): () {
              if (!busy && repo != null) run(() => refresh());
            },
            const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
              if (!busy && repo != null && !history) commit();
            },
            const SingleActivator(LogicalKeyboardKey.digit1, control: true):
                () {
              if (!busy && repo != null) tab(false);
            },
            const SingleActivator(LogicalKeyboardKey.digit2, control: true):
                () {
              if (!busy && repo != null) tab(true);
            }
          },
          child: Focus(
              autofocus: true,
              child: Scaffold(
                  body: AbsorbPointer(
                      absorbing: busy,
                      child: LayoutBuilder(
                          builder: (_, box) => SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: SizedBox(
                                  width: box.maxWidth
                                      .clamp(repo == null ? 600.0 : 800.0,
                                          double.infinity)
                                      .toDouble(),
                                  child: SingleChildScrollView(
                                      child: SizedBox(
                                          height: box.maxHeight
                                              .clamp(610.0, double.infinity)
                                              .toDouble(),
                                          child: Column(children: [
                                            top(),
                                            SizedBox(
                                                height: 2,
                                                child: busy
                                                    ? const LinearProgressIndicator()
                                                    : null),
                                            if (repo != null &&
                                                w.operation.isNotEmpty)
                                              operationBar(),
                                            Expanded(
                                                child: repo == null
                                                    ? welcome()
                                                    : Row(children: [
                                                        sidebar(),
                                                        const VerticalDivider(
                                                            width: 1),
                                                        Expanded(
                                                            child: viewer())
                                                      ]))
                                          ])))))))))));
}

class Catalog extends StatefulWidget {
  const Catalog({super.key});
  @override
  State<Catalog> createState() => _Catalog();
}

class _Catalog extends State<Catalog> {
  AppLocalizations get t => AppLocalizations.of(context)!;
  final server = TextEditingController(), token = TextEditingController();
  Map<String, String> repos = {};
  SecurityContext? certificate;
  Future<void> chooseCertificate() async {
    if (certificate != null) {
      setState(() => certificate = null);
      return;
    }
    final address = server.text;
    try {
      final file = await openFile(acceptedTypeGroups: const [
        XTypeGroup(
            label: 'PEM',
            extensions: ['pem'],
            uniformTypeIdentifiers: ['public.pem'])
      ]);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final trust = SecurityContext()..setTrustedCertificatesBytes(bytes);
      if (mounted && server.text == address) {
        setState(() {
          certificate = trust;
          error = '';
        });
      }
    } catch (_) {
      if (mounted) setState(() => error = t.tlsFailure);
    }
  }

  String error = '', query = '';
  bool loading = false;
  @override
  void dispose() {
    server.dispose();
    token.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = '';
      repos = {};
    });
    try {
      if (token.text.trim().isEmpty) {
        setState(() => error = t.needToken);
        return;
      }
      if (Uri.tryParse(server.text.trim())?.scheme == 'http') {
        setState(() => error = t.httpServer);
        return;
      }
      final data = await repositories(serverUri(server.text), token.text,
          context: certificate);
      if (mounted)
        setState(() {
          repos = data;
          if (data.isEmpty) error = t.noRepos;
        });
    } catch (e) {
      if (mounted)
        setState(() => error = switch (e) {
              GiteaHttpError(:final status) => t.httpError(status),
              FormatException() => t.invalidServer,
              TlsException() => t.tlsFailure,
              IOException() || TimeoutException() => t.connection,
              _ => e.toString()
            });
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: Text(t.cloneGitea),
          content: SizedBox(
              width: 540,
              height: 470,
              child: Column(children: [
                TextField(
                    controller: server,
                    enabled: !loading,
                    onChanged: (_) => setState(() {
                          certificate = null;
                          repos = {};
                          error = '';
                        }),
                    decoration: InputDecoration(
                        suffixIcon: IconButton(
                            tooltip:
                                certificate == null ? t.choosePem : t.clearPem,
                            onPressed: loading ? null : chooseCertificate,
                            icon: Icon(certificate == null
                                ? Icons.shield_outlined
                                : Icons.verified_user)),
                        labelText: 'Server • https://git.example.org')),
                const SizedBox(height: 12),
                TextField(
                    controller: token,
                    enabled: !loading,
                    obscureText: true,
                    decoration: InputDecoration(labelText: t.token)),
                const SizedBox(height: 12),
                Row(children: [
                  FilledButton(
                      onPressed: loading ? null : load,
                      child: Text(t.loadRepos)),
                  const SizedBox(width: 12),
                  Expanded(child: Text(t.credentials))
                ]),
                if (loading) const LinearProgressIndicator(),
                if (error.isNotEmpty)
                  Text(error, style: const TextStyle(color: Colors.redAccent)),
                const SizedBox(height: 12),
                TextField(
                    onChanged: (s) => setState(() => query = s.toLowerCase()),
                    decoration: InputDecoration(
                        prefixIcon: Icon(Icons.search), hintText: t.search)),
                Expanded(
                    child: ListView(children: [
                  for (final e in repos.entries
                      .where((e) => e.key.toLowerCase().contains(query)))
                    ListTile(
                        title: Text(e.key),
                        trailing: const Icon(Icons.download),
                        onTap: () => Navigator.pop(context, e.value))
                ]))
              ])),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context), child: Text(t.cancel))
          ]);
}
