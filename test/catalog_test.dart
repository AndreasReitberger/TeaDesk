import 'package:flutter_test/flutter_test.dart';
import 'package:gitea_desktop/services.dart';

void main() {
  test(
      'Skip orphaned repositories, continue pagination and stop on repeated pages',
      () async {
    final base = Uri.parse('https://git.example.org');
    final valid = {
      'owner': {'id': 1},
      'full_name': 'a/b',
      'clone_url': '$base/a/b.git'
    };
    final calls = <int>[];
    final repos = await collectRepositories(base, (page) async {
      calls.add(page);
      if (page > 3) fail('Repeated page was not detected');
      if (page == 1)
        return [
          {...valid, 'owner': null, 'full_name': 'deleted/b'},
          {
            ...valid,
            'full_name': 'external/b',
            'clone_url': 'https://other.example.org/b.git'
          }
        ];
      return [valid];
    });
    expect(calls, [1, 2, 3]);
    expect(repos, {'a/b': '$base/a/b.git'});
  });
}
