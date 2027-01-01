#!/usr/bin/env python3
"""publish_release.py against a made-up GitHub: python3 scripts/test_publish_release.py

Only `gh` is faked. latest.json is really written and signed, with a key made for the test."""

import base64
import contextlib
import io
import json
import os
import re
import subprocess
import sys
import tempfile
import unittest
import zipfile
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import publish_release as pr  # noqa: E402

LINUX, ARM, WINDOWS, ANDROID = 'Linux (x64)', 'Linux (arm64)', 'Windows (x64)', 'Android'
MAC, IOS = 'macOS (Apple silicon)', 'iOS (unsigned .ipa, for sideloading)'


class GitHub:
    """One release and one run. [looks] is how the jobs stand each time they are asked for."""

    def __init__(self, looks, latest='v1.5.0'):
        self.looks, self.latest = list(looks), latest
        self.release, self.assets, self.history = None, {}, []
        self.fail = lambda args: False

    def __call__(self, *args, out=None):
        if self.fail(args):
            raise RuntimeError('GitHub said no')
        if args[0] == 'api':
            return self.api(args[1], out)
        verb, rest = args[1], args[3:]
        if verb == 'create':
            assert self.release is None, 'created twice'
            self.release = {'prerelease': '--prerelease' in rest}
        elif verb == 'upload':
            for path in rest[:rest.index('-R')]:
                with open(path, 'rb') as f:
                    self.assets[os.path.basename(path)] = f.read()
            self.check()
        elif verb == 'edit':
            self.release['prerelease'] = False
            if '--latest=true' in rest:
                self.latest = 'v1.6.0'
        elif verb == 'download':
            with open(os.path.join(rest[rest.index('-D') + 1], 'latest.json'), 'wb') as f:
                f.write(self.assets['latest.json'])
        self.history.append((verb, self.latest, sorted(self.assets)))
        return ''

    def api(self, path, out):
        if path.endswith('releases?per_page=100'):
            found = [{'tag_name': 'v1.5.0', 'prerelease': False, 'draft': False, 'assets': []}]
            if self.latest not in ('v1.5.0', 'v1.6.0'):
                found.append({'tag_name': self.latest, 'prerelease': False, 'draft': False, 'assets': []})
            if self.release:
                found.append({'tag_name': 'v1.6.0', 'draft': False, 'assets': [{'name': n} for n in self.assets], **self.release})
            return json.dumps(found)
        if '/attempts/' in path:
            now = self.looks.pop(0)
            return json.dumps({'jobs': [{'name': j, 'status': 'completed' if j in now else 'in_progress', 'conclusion': now.get(j)} for j in pr.BUILDS]})
        name = re.search(r'artifacts\?name=([^&]+)', path)
        if name:
            return json.dumps({'artifacts': [{'id': name.group(1), 'expired': False, 'created_at': '2027-01-01T00:00:00Z'}]})
        artifact = path.split('/')[-2]
        with zipfile.ZipFile(out, 'w') as z:
            for built, _, platform in next(files for a, files in pr.BUILDS.values() if a == artifact):
                z.writestr(built, platform)
        return ''

    def list(self):
        return json.loads(self.assets['latest.json'])

    def check(self):
        """Whatever the list names is there already."""
        if 'latest.json' in self.assets:
            for f in self.list()['files'].values():
                assert f['urls'][0].split('/')[-1] in self.assets, f


class PublishTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.addCleanup(self.dir.cleanup)
        self.pem = os.path.join(self.dir.name, 'key.pem')
        self.notes = os.path.join(self.dir.name, 'notes.txt')
        subprocess.run(['openssl', 'ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', self.pem], check=True)
        with open(self.notes, 'w') as f:
            f.write('New\n- A thing (#1)\n')

    def run_it(self, github):
        """What the job printed, and whether it passed."""
        with open(self.pem) as f:
            env = {'GITHUB_REPOSITORY': 'o/r', 'GITHUB_RUN_ID': '1', 'GITHUB_RUN_ATTEMPT': '1', 'GITHUB_REF_NAME': 'v1.6.0', 'UPDATE_SIGNING_KEY': f.read()}
        printed = io.StringIO()
        with mock.patch.dict(os.environ, env), mock.patch.object(pr, 'gh', github), \
                mock.patch.object(sys, 'argv', ['x', '--notes-file', self.notes, '--every', '0']), contextlib.redirect_stdout(printed):
            try:
                pr.main()
                return printed.getvalue(), True
            except SystemExit:
                return printed.getvalue(), False

    def assert_signed(self, github):
        data, sig = (os.path.join(self.dir.name, n) for n in ('data', 'sig'))
        with open(data, 'wb') as f:
            f.write(github.assets['latest.json'])
        with open(sig, 'wb') as f:
            f.write(base64.b64decode(github.assets['latest.json.sig']))
        subprocess.run(['openssl', 'dgst', '-sha256', '-prverify', self.pem, '-signature', sig, data], check=True, stdout=subprocess.DEVNULL)

    def test_each_goes_out_as_it_is_done(self):
        steps = [LINUX, ANDROID, WINDOWS, ARM, IOS, MAC]
        g = GitHub([{j: 'success' for j in steps[:n]} for n in range(len(steps) + 1)])
        _, passed = self.run_it(g)
        self.assertTrue(passed)
        before = [assets for _, latest, assets in g.history if latest == 'v1.5.0']
        self.assertIn('Bijou-x86_64.AppImage', before[-1])
        first = next(assets for _, latest, assets in g.history if latest == 'v1.6.0')
        self.assertIn('Bijou-Android-arm64.apk', first)
        self.assertNotIn('Bijou-macOS.dmg', first)
        self.assertEqual(len(g.assets), 11)
        self.assertEqual(len(g.list()['files']), 9)
        self.assertNotIn('pending', g.list())
        self.assert_signed(g)

    def test_a_failed_one_is_added_by_a_second_run(self):
        ended = {j: 'failure' if j == MAC else 'success' for j in pr.BUILDS}
        g = GitHub([ended])
        printed, passed = self.run_it(g)
        self.assertFalse(passed)
        self.assertIn(f'{MAC} is not on the release', printed)
        self.assertEqual(g.latest, 'v1.6.0')
        self.assertEqual(g.list()['pending'], ['macos'])
        self.assert_signed(g)
        listed = g.list()['files']
        uploads = len(g.history)

        g.looks = [{j: 'success' for j in pr.BUILDS if j != MAC}, {j: 'success' for j in pr.BUILDS}]
        _, passed = self.run_it(g)
        self.assertTrue(passed)
        self.assertNotIn('pending', g.list())
        self.assertEqual({k: v for k, v in g.list()['files'].items() if k != 'macos'}, listed)
        self.assertEqual([v for v, _, _ in g.history[uploads:]].count('upload'), 2)
        self.assert_signed(g)

    def test_without_android_it_is_not_the_latest(self):
        g = GitHub([{j: 'failure' if j == ANDROID else 'success' for j in pr.BUILDS}])
        _, passed = self.run_it(g)
        self.assertFalse(passed)
        self.assertEqual(g.latest, 'v1.5.0')
        self.assertTrue(g.release['prerelease'])

    def test_a_newer_release_stays_the_latest(self):
        g = GitHub([{j: 'success' for j in pr.BUILDS}], latest='v1.10.0')
        _, passed = self.run_it(g)
        self.assertTrue(passed)
        self.assertEqual(g.latest, 'v1.10.0')

    def test_one_that_cannot_be_published_leaves_the_others(self):
        g = GitHub([{j: 'success' for j in pr.BUILDS}])
        g.fail = lambda args: args[0] == 'api' and 'vysetv-macos' in args[1]
        _, passed = self.run_it(g)
        self.assertFalse(passed)
        self.assertEqual(g.latest, 'v1.6.0')
        self.assertEqual(g.list()['pending'], ['macos'])

    def test_the_names_are_the_workflows(self):
        with open(os.path.join(pr.HERE, '..', '.github', 'workflows', 'build.yml'), encoding='utf-8') as f:
            workflow = f.read()
        for job, (artifact, _) in pr.BUILDS.items():
            arch = re.fullmatch(r'Linux \((\w+)\)', job)
            if arch:
                job, artifact = 'Linux (${{ matrix.arch }})', artifact.replace(arch.group(1), '${{ matrix.arch }}')
            self.assertIn(f'    name: {job}\n', workflow)
            self.assertIn(f'name: {artifact}\n', workflow)


if __name__ == '__main__':
    unittest.main()
