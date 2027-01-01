import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:tea_desk/workspace.dart';
import 'package:tea_desk/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tea_desk/main.dart' as app;
import 'package:flutter/widgets.dart';

Future<Workspace> sandbox() async {
  final dir = await Directory.systemTemp.createTemp('TeaDesk Git ');
  addTearDown(() => dir.delete(recursive: true));
  await git(dir.path, ['init', '-b', 'main']);
  for (final setting in {
    'user.name': 'Test',
    'user.email': 'user@example.invalid',
    'commit.gpgsign': 'false',
    'tag.gpgsign': 'false',
    'core.autocrlf': 'false'
  }.entries) {
    await git(dir.path, ['config', setting.key, setting.value]);
  }
  return Workspace.read(dir.path);
}

Future<void> save(Workspace w, String message) async {
  await w.call(w.stage(true));
  await w.call(['commit', '-m', message]);
}

void main() {
  test('Select a single added line, reverse it, then select a deletion',
      () async {
    var w = await sandbox();
    final file = File(w.root + '/one.txt');
    await file.writeAsString('a\nb\nc\nd\ne\nf\ng\n');
    await save(w, 'one');
    await file.writeAsString('a\nX\nY\nb\nc\ne\nf\ng\n');
    w = await Workspace.read(w.root);
    Future<void> one(String marker, {bool reverse = false}) async {
      final diff = await preview(w.root, w.files.single, reverse);
      final line = diff.split('\n').indexOf(marker);
      expect(line, greaterThan(0));
      await Patch.parse(diff)!.apply(w.root, line, reverse: reverse);
    }

    await one('+Y');
    expect(await w.call(['show', ':one.txt']), 'a\nY\nb\nc\nd\ne\nf\ng\n');
    await one('+Y', reverse: true);
    expect(await w.call(['diff', '--cached']), isEmpty);
    await one('-d');
    expect(await w.call(['show', ':one.txt']), 'a\nb\nc\ne\nf\ng\n');
  });
  test(
      'Create, squash, amend, cherry-pick and revert without working tree loss',
      () async {
    var w = await sandbox();
    final file = File(w.root + '/readme.txt');
    await file.writeAsString('original');
    await save(w, 'Base');
    await w.call(['switch', '-c', 'topic']);
    await file.writeAsString('updated');
    await save(w, 'Update');
    await w.call(['commit', '--amend', '-m', 'Revised']);
    final sha = (await w.call(['rev-parse', 'HEAD'])).trim();
    await w.call(['switch', 'main']);
    await w.call(['commit', '--allow-empty', '-m', 'Independent commit']);
    await w.call(['cherry-pick', sha]);
    await w.call(['revert', '--no-edit', 'HEAD']);
    expect(await file.readAsString(), 'original');
    await w.call(['merge', '--squash', '--', 'topic']);
    expect(await file.readAsString(), 'updated');
    expect((await Workspace.read(w.root)).files.single.staged, isTrue);
  });

  test('Initial commit, individual hunk staging, unstaging, stash and history',
      () async {
    var w = await sandbox();
    expect(w.branch, 'main');
    expect(w.head, isEmpty);
    final file = File(w.root + '/file [1].txt');
    final lines = List.generate(25, (i) => 'line $i');
    await file.writeAsString(lines.join('\n') + '\n');
    await w.call(w.stage(true));
    await w.call(w.stage(false));
    expect(await file.exists(), isTrue);
    await save(w, 'First');
    w = await Workspace.read(w.root);
    expect(w.history.single.subject, 'First');
    expect(await w.paths(w.head), ['file [1].txt']);
    lines[0] = 'first';
    lines[21] = 'next';
    await file.writeAsString(lines.join('\n') + '\n');
    w = await Workspace.read(w.root);
    final patch = Patch.parse(await preview(w.root, w.files.single, false))!;
    expect(patch.hunks.length, 2);
    await patch.apply(w.root, patch.hunks.keys.first);
    w = await Workspace.read(w.root);
    expect(w.files.single.code, 'MM');
    final staged = await preview(w.root, w.files.single, true);
    expect(staged, contains('+first'));
    expect(staged, isNot(contains('+next')));
    final reverse = Patch.parse(staged)!;
    await reverse.apply(w.root, reverse.hunks.keys.first, reverse: true);
    expect(await w.call(['diff', '--cached']), isEmpty);
    await w.call(['stash', 'push', '-u', '--', 'file [1].txt']);
    w = await Workspace.read(w.root);
    expect(w.clean, isTrue);
    await w.call(
        ['stash', 'apply', '--index', w.stashes.single.split('\t').first]);
    expect(await file.readAsString(), startsWith('first'));
  });
  test(
      'Publish branch, read tracking counts, switch to remote branch, compare and tag',
      () async {
    var w = await sandbox();
    final remote = await Directory.systemTemp.createTemp('teadesk remote ');
    addTearDown(() => remote.delete(recursive: true));
    await git(remote.path, ['init', '--bare', '-b', 'main']);
    await w.call(['remote', 'add', 'origin', remote.path]);
    final file = File(w.root + '/a');
    await file.writeAsString('a');
    await save(w, 'One');
    await w.call(w.publish);
    w = await Workspace.read(w.root);
    expect(w.upstream, 'origin/main');
    expect(w.remote, 'origin');
    expect(w.ahead, 0);
    await file.writeAsString('b');
    await save(w, 'Two');
    w = await Workspace.read(w.root);
    expect(w.ahead, 1);
    await w.call(['push', 'origin', 'HEAD:refs/heads/topic']);
    await w.call(['switch', '--track', '--', 'origin/topic']);
    await w.call(['tag', '--', 'test-tag', 'HEAD']);
    w = await Workspace.read(w.root);
    expect(w.branch, 'topic');
    expect(w.tags, ['test-tag']);
    expect(w.remoteBranches, contains('origin/main'));
    await w.call(['branch', '-m', '--', 'topic', 'review']);
    await w.call(['switch', '--', 'main']);
    await w.call(['branch', '-d', '--', 'review']);
    await w.call(['rebase', '--', 'origin/main']);
    await w.call(['reset', '--soft', 'HEAD^']);
    w = await Workspace.read(w.root);
    expect(w.files.single.staged, isTrue);
  });
  test('Detect conflicting files and stop commit until resolved', () async {
    var w = await sandbox();
    final file = File(w.root + '/a');
    await file.writeAsString('a');
    await save(w, 'One');
    await w.call(['switch', '-c', 'topic']);
    await file.writeAsString('b');
    await save(w, 'Topic');
    await w.call(['switch', 'main']);
    await file.writeAsString('c');
    await save(w, 'Main');
    await w.call(['merge', '--no-edit', '--', 'topic'], ok: [1]);
    w = await Workspace.read(w.root);
    expect(w.operation, 'merge');
    expect(w.conflicts, isTrue);
    expect(w.canCommit, isFalse);
    await w.call(['merge', '--abort']);
    expect((await Workspace.read(w.root)).clean, isTrue);
  });
  test('Merge commit shows changes relative to the first parent', () async {
    var w = await sandbox();
    await File(w.root + '/first').writeAsString('a');
    await save(w, 'First');
    await w.call(['switch', '-c', 'topic']);
    await File(w.root + '/second').writeAsString('b');
    await save(w, 'Second');
    await w.call(['switch', 'main']);
    await w.call(['merge', '--no-ff', '--no-edit', 'topic']);
    w = await Workspace.read(w.root);
    expect(await w.paths(w.head), ['second']);
    expect(await w.diff(w.head, 'second'), contains('+b'));
  });
  test('HTTPS server subpaths, SSH and credential rejection', () {
    final u = webAddress('https://example.org/git/team/tools.git')!;
    final api = Forge(Forge.server(u), 'fake');
    expect(api.base.path, '/git');
    expect(api.endpoint(u), 'repos/team/tools');
    expect(webAddress('git@example.org:team/tools.git').toString(),
        'https://example.org/team/tools');
    expect(webAddress('https://secret@example.org/team/tools.git'), isNull);
    expect(webAddress('http://example.org/team/tools.git'), isNull);
    expect(webAddress('ext::command'), isNull);
  });
  testWidgets('Open a working copy and inspect Changes and History in German',
      (tester) async {
    final dir = await tester.runAsync(() async {
      final w = await sandbox();
      final file = File(w.root + '/notes.md');
      await file.writeAsString('hello');
      await save(w, 'Hello');
      await file.writeAsString('bonjour');
      return w.root;
    });
    SharedPreferences.setMockInitialValues({
      'recent': [dir!],
      'language': 'de'
    });
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(app.TeaDesk(prefs: prefs));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text(dir));
      for (var i = 0; i < 60; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
        if (find.text('Verlauf').evaluate().isNotEmpty) break;
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('Änderungen (1)'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Verlauf'));
      await Future<void>.delayed(const Duration(milliseconds: 600));
    });
    await tester.pumpAndSettle();
    expect(find.text('Hello'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
