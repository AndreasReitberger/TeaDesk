import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:io';
import 'dart:async';
import 'services.dart';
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

class TeaDesk extends StatefulWidget {
  const TeaDesk({super.key, required this.prefs});
  final SharedPreferences prefs;
  @override
  State<TeaDesk> createState() => _TeaDeskState();
}

class _TeaDeskState extends State<TeaDesk> {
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
      theme: ThemeData(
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
      home: Desk(onLanguage: selectLanguage));
}

class Desk extends StatefulWidget {
  const Desk({super.key, required this.onLanguage});
  final Future<bool> Function(Locale) onLanguage;
  @override
  State<Desk> createState() => _Desk();
}

class _Desk extends State<Desk> {
  AppLocalizations get t => AppLocalizations.of(context)!;
  final message = TextEditingController();
  List<String> recent = [], branches = [], history = [];
  List<Change> changes = [];
  String dir = '', branch = '', detail = '', selected = '', title = '';
  bool busy = false, log = false, hasHead = false;
  int revision = 0;
  PreviewStatus? previewStatus;
  String name(String path) => path.split(RegExp(r'[/\\]')).last;
  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => recent = p.getStringList('recent') ?? []);
    });
  }

  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  void notify(String text) {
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
      if (mounted) notify(e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh([String? path]) async {
    final root = path == null
        ? dir
        : (await git(path, ['rev-parse', '--show-toplevel'])).trimRight();
    final files = Change.parse(await git(
        root, ['status', '--porcelain=v1', '--no-renames', '-z', '-uall']));
    final current = (await git(root, ['branch', '--show-current'])).trim();
    final refs = (await git(root, ['branch', '--format=%(refname:short)']))
        .trim()
        .split('\n')
        .where((s) => s.isNotEmpty)
        .toList();
    final valid =
        (await git(root, ['rev-parse', '--verify', '-q', 'HEAD'], ok: [0, 1]))
            .isNotEmpty;
    final commits = valid
        ? (await git(root, ['log', '-100', '--format=%H%x09%an · %as%x09%s']))
            .trimRight()
            .split('\n')
        : <String>[];
    if (root != dir) {
      message.clear();
      log = false;
    }
    setState(() {
      dir = root;
      changes = files;
      branch = current;
      branches = refs;
      hasHead = valid;
      history = commits;
      recent = [root, ...recent.where((s) => s != root)].take(10).toList();
      revision++;
      selected = '';
      detail = '';
      title = '';
    });
    if (log && commits.isNotEmpty) {
      showCommit(commits.first);
    }
    if (!log && files.isNotEmpty) {
      showFile(files.first, !files.first.pending);
    }
    if (path != null)
      await (await SharedPreferences.getInstance())
          .setStringList('recent', recent);
  }

  Future<void> command(List<String> args, {String? success}) => run(() async {
        await git(dir, args);
        if (args.first == 'commit') message.clear();
        await refresh();
        if (success != null) notify(success);
      });
  Future<void> inspect(String id, String label, Future<String> data) async {
    final ticket = ++revision;
    setState(() {
      selected = id;
      title = label;
      detail = '';
      previewStatus = PreviewStatus.loading;
    });
    String value = '';
    PreviewStatus? status;
    try {
      value = await data;
      if (value.isEmpty) status = PreviewStatus.noText;
    } on PreviewStatus catch (reason) {
      status = reason;
    } catch (e) {
      value = e.toString();
    }
    if (mounted && ticket == revision)
      setState(() {
        detail = value;
        previewStatus = status;
      });
  }

  void showFile(Change f, bool staged) =>
      inspect('$staged' + f.path, f.path, preview(dir, f, staged));
  void showCommit(String line) {
    final hash = line.split('\t').first;
    inspect(
        hash,
        hash.substring(0, 8),
        git(dir, [
          'show',
          '--no-ext-diff',
          '--no-textconv',
          '--format=medium',
          hash
        ]));
  }

  Future<void> open() async {
    final path = await getDirectoryPath();
    if (path != null) await run(() => refresh(path));
  }

  Future<void> clone() async {
    final url = await showDialog<String>(
        context: context, builder: (_) => const Catalog());
    if (url == null) return;
    final parent = await getDirectoryPath(confirmButtonText: t.cloneHere);
    if (parent == null) return;
    await run(() async {
      final folder =
          Uri.parse(url).pathSegments.last.replaceFirst(RegExp(r'\.git$'), '');
      if (!RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(folder) ||
          folder == '.' ||
          folder == '..') throw Exception(t.invalidFolder);
      final target = '$parent/$folder';
      await git(parent, ['clone', '--', url, target]);
      await refresh(target);
    });
  }

  Future<void> switchTo(String value) async {
    if (value.isNotEmpty) {
      await command(['switch', '--', value]);
      return;
    }
    String input = '';
    final result = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: Text(t.newBranch),
                content: TextField(
                    autofocus: true,
                    onChanged: (s) => input = s.trim(),
                    decoration: InputDecoration(labelText: t.branchName)),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: Text(t.cancel)),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, input),
                      child: Text(t.createSwitch))
                ]));
    if (result != null && result.isNotEmpty)
      await command(['switch', '-c', result]);
  }

  Widget action(IconData icon, String label, VoidCallback press) =>
      TextButton.icon(
          onPressed: press, icon: Icon(icon, size: 18), label: Text(label));
  Widget top() => Container(
      color: panel,
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(children: [
        const Icon(Icons.account_tree_rounded, color: mint),
        const SizedBox(width: 10),
        const Text('TeaDesk',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(width: 14),
        LanguageMenu(onSelected: (next) async {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          final saved = await widget.onLanguage(next);
          if (mounted && !saved) notify(t.saveFailed);
        }),
        const VerticalDivider(indent: 16, endIndent: 16),
        action(Icons.folder_open, t.open, open),
        action(Icons.cloud_download_outlined, t.clone, clone),
        if (dir != '') ...[
          const VerticalDivider(indent: 16, endIndent: 16),
          Flexible(
              child: PopupMenuButton<String>(
                  tooltip: t.branches,
                  onSelected: switchTo,
                  itemBuilder: (_) => [
                        PopupMenuItem(
                            value: '', child: Text('+ ' + t.newBranch)),
                        for (final b in branches)
                          PopupMenuItem(
                              value: b, enabled: b != branch, child: Text(b))
                      ],
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.fork_right, size: 19),
                    Flexible(
                        child: Text(branch.isEmpty ? 'Detached HEAD' : branch,
                            overflow: TextOverflow.ellipsis)),
                    const Icon(Icons.arrow_drop_down)
                  ]))),
          const Spacer(),
          action(Icons.sync, 'Fetch',
              () => command(['fetch'], success: t.fetchDone)),
          action(Icons.south, 'Pull',
              () => command(['pull', '--ff-only'], success: t.pullDone)),
          action(Icons.north, 'Push',
              () => command(['push'], success: t.pushDone)),
          IconButton(
              tooltip: t.refresh,
              onPressed: () => run(() => refresh()),
              icon: const Icon(Icons.refresh))
        ]
      ]));
  Widget welcome() => Center(
      child: SingleChildScrollView(
          child: SizedBox(
              width: 510,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.account_tree_rounded,
                        size: 54, color: mint),
                    const SizedBox(height: 20),
                    Text(t.yourRepos,
                        style: TextStyle(
                            fontSize: 32, fontWeight: FontWeight.w600)),
                    Text(t.intro, style: TextStyle(color: Colors.white70)),
                    const SizedBox(height: 24),
                    Wrap(runSpacing: 10, children: [
                      FilledButton.icon(
                          onPressed: open,
                          icon: const Icon(Icons.folder_open),
                          label: Text(t.openFolder)),
                      const SizedBox(width: 12),
                      OutlinedButton.icon(
                          onPressed: clone,
                          icon: const Icon(Icons.cloud_download_outlined),
                          label: Text(t.cloneGitea))
                    ]),
                    if (recent.isNotEmpty) ...[
                      const SizedBox(height: 32),
                      Text(t.recent,
                          style: TextStyle(
                              color: mint, letterSpacing: 1.5, fontSize: 11)),
                      for (final r in recent)
                        ListTile(
                            leading: const Icon(Icons.folder_outlined),
                            title: Text(name(r)),
                            subtitle: Text(r),
                            onTap: () => run(() => refresh(r)))
                    ]
                  ]))));
  Widget fileRow(Change f, bool staged) => ListTile(
      dense: true,
      selected: selected == '$staged' + f.path,
      selectedTileColor: mint.withAlpha(20),
      leading: Text(f.code[staged ? 0 : 1],
          style: const TextStyle(color: mint, fontFamily: 'Consolas')),
      title: Tooltip(
          message: f.path,
          child: Text(f.path, overflow: TextOverflow.ellipsis)),
      onTap: () => showFile(f, staged),
      trailing: IconButton(
          tooltip: staged ? t.unstage : t.stage,
          icon: Icon(staged ? Icons.remove : Icons.add, size: 18),
          onPressed: () => command(staged
              ? (hasHead
                  ? ['restore', '--staged', '--', f.path]
                  : ['rm', '--cached', '--', f.path])
              : ['add', '--', f.path])));
  Widget sidebar() => Container(
      width: 330,
      color: panel,
      child: Column(children: [
        ListTile(
            leading: const Icon(Icons.folder_outlined),
            title: Text(name(dir), overflow: TextOverflow.ellipsis),
            subtitle: Text(dir, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: IconButton(
                tooltip: t.overview,
                onPressed: () => setState(() {
                      dir = '';
                      revision++;
                    }),
                icon: const Icon(Icons.home_outlined))),
        SegmentedButton<bool>(
            segments: [
              ButtonSegment(
                  value: false, label: Text(t.changes(changes.length))),
              ButtonSegment(value: true, label: Text(t.history))
            ],
            selected: {
              log
            },
            showSelectedIcon: false,
            onSelectionChanged: (v) {
              setState(() => log = v.first);
              run(() => refresh());
            }),
        const SizedBox(height: 10),
        if (log)
          Expanded(
              child: ListView.builder(
                  itemCount: history.length,
                  itemBuilder: (_, i) {
                    final parts = history[i].split('\t');
                    return ListTile(
                        selected: selected == parts.first,
                        selectedTileColor: mint.withAlpha(20),
                        title: Text(parts.skip(2).join(' '),
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Text(parts[1]),
                        onTap: () => showCommit(history[i]));
                  }))
        else ...[
          Expanded(
              child: ListView(children: [
            for (final staged in [false, true])
              if (changes.any((f) => staged ? f.staged : f.pending)) ...[
                Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 0, 6),
                    child: Text(staged ? t.staged : t.workingTree,
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.white70))),
                for (final f
                    in changes.where((f) => staged ? f.staged : f.pending))
                  fileRow(f, staged)
              ]
          ])),
          Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                        controller: message,
                        minLines: 2,
                        maxLines: 4,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(hintText: t.commitMessage)),
                    const SizedBox(height: 10),
                    FilledButton(
                        onPressed: changes.any((c) => c.staged) &&
                                message.text.trim().isNotEmpty &&
                                branch.isNotEmpty
                            ? () => command(
                                ['commit', '-m', message.text.trim()],
                                success: t.commitDone)
                            : null,
                        child: Text(t.commit))
                  ]))
        ]
      ]));
  Widget viewer() {
    if (selected.isEmpty)
      return Center(
          child: Text(log ? t.noCommits : t.noChanges,
              style: const TextStyle(color: Colors.white60)));
    final content = switch (previewStatus) {
      PreviewStatus.loading => t.loading,
      PreviewStatus.noText => t.noText,
      PreviewStatus.noPreview => t.noPreview,
      PreviewStatus.tooLarge => t.tooLarge,
      PreviewStatus.binary => t.binary,
      null => detail
    };
    final lines = content.split('\n');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
          padding: const EdgeInsets.all(18),
          child:
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600))),
      const Divider(height: 1),
      Expanded(
          child: SelectionArea(
              child: ListView.builder(
                  key: ValueKey(selected),
                  itemCount: lines.length,
                  itemBuilder: (_, i) {
                    final s = lines[i];
                    final color = s.startsWith('+')
                        ? mint
                        : s.startsWith('-')
                            ? const Color(0xffff948f)
                            : s.startsWith('@@')
                                ? Colors.lightBlueAccent
                                : null;
                    return Container(
                        color: color?.withAlpha(19),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(s,
                            style: TextStyle(
                                fontFamily: 'Consolas',
                                height: 1.55,
                                fontSize: 14,
                                color: color ?? Colors.white70)));
                  })))
    ]);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      body: AbsorbPointer(
          absorbing: busy,
          child: Column(children: [
            SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                    width: MediaQuery.sizeOf(context)
                        .width
                        .clamp(dir.isEmpty ? 640.0 : 1050.0, double.infinity)
                        .toDouble(),
                    child: top())),
            SizedBox(
                height: 2,
                child: busy ? const LinearProgressIndicator() : null),
            Expanded(
                child: dir.isEmpty
                    ? welcome()
                    : Row(children: [sidebar(), Expanded(child: viewer())]))
          ])));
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
      final data = await repositories(serverUri(server.text), token.text);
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
                    decoration: InputDecoration(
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
