#!/usr/bin/env python3
"""Puts a tag's builds on its GitHub release as each platform finishes (the Build workflow's release job).

It runs beside the platform jobs of the same run, and looks every half minute at which are done:

  * The first finished platform opens the release, as a pre-release.
  * Each platform after it adds its files, and latest.json is written and signed again.
  * Once the platforms in LATEST_NEEDS are on it, the release becomes the Latest one. Installed
    copies read latest.json from the Latest release, and the Android install codes point there, so
    from then on everybody whose platform is on it is offered the version.
  * latest.json names the platforms still missing under "pending": those copies are not offered the
    version until their file is there (UpdateInfo.waitsFor in lib/data/updates/updater.dart).

One that is slow or fails keeps only itself back. At the end the job fails if any is missing;
"Re-run failed jobs" builds those again and adds them to the same release. What is already
published is left as it is.

It reads GITHUB_REPOSITORY, GITHUB_RUN_ID, GITHUB_RUN_ATTEMPT, GITHUB_REF_NAME and GH_TOKEN, and the update key from
UPDATE_SIGNING_KEY. The notes are read from --notes-file.
"""

import argparse
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))

# Per job (its name in build.yml): the artifact it leaves, and for each file in it the name on
# the release and the platform latest.json lists it under.
BUILDS = {
    'Android': ('vysetv-android', [
        ('app-arm64-v8a-release.apk', 'Bijou-Android-arm64.apk', 'android-arm64-v8a'),
        ('app-armeabi-v7a-release.apk', 'Bijou-Android-armv7.apk', 'android-armeabi-v7a'),
        ('app-x86_64-release.apk', 'Bijou-Android-x86_64.apk', 'android-x86_64'),
    ]),
    'Windows (x64)': ('vysetv-windows-release', [
        ('VyseTV-Setup.exe', 'Bijou-Windows-Setup.exe', 'windows-x64-setup'),
        ('VyseTV-Windows.zip', 'Bijou-Windows.zip', 'windows-x64'),
    ]),
    'Linux (x64)': ('vysetv-linux-x64-appimage', [('VyseTV-x86_64.AppImage', 'Bijou-x86_64.AppImage', 'linux-x64')]),
    'Linux (arm64)': ('vysetv-linux-arm64-appimage', [('VyseTV-aarch64.AppImage', 'Bijou-aarch64.AppImage', 'linux-arm64')]),
    'macOS (Apple silicon)': ('vysetv-macos', [('VyseTV-macos.dmg', 'Bijou-macOS.dmg', 'macos')]),
    'iOS (unsigned .ipa, for sideloading)': ('vysetv-ios-unsigned', [('VyseTV-unsigned.ipa', 'Bijou-iOS-unsigned.ipa', 'ios')]),
}

# The TVs are installed with codes for releases/latest/download/Bijou-Android-*.apk, which answer
# nothing while the Latest release has no Android files.
LATEST_NEEDS = ('Android',)


def gh(*args, out=None):
    """Runs gh, trying again when GitHub doesn't answer."""
    for left in (3, 2, 1, 0):
        r = subprocess.run(['gh', *args], stdout=out or subprocess.PIPE, stderr=subprocess.PIPE)
        if r.returncode == 0:
            return '' if out else r.stdout.decode('utf-8')
        if left:
            time.sleep(10)
            if out:
                out.seek(0)
                out.truncate()
    raise RuntimeError(f"gh {' '.join(args[:3])}: {r.stderr.decode('utf-8', 'replace').strip()}")


def keys(job):
    return [platform for _, _, platform in BUILDS[job][1]]


def number(version):
    return tuple(int(p) for p in version.split('.'))


class Release:
    def __init__(self, repo, run, tag, notes_file, signing_key, work):
        self.repo, self.run, self.tag, self.notes_file = repo, run, tag, notes_file
        self.signing_key, self.work = signing_key, work
        self.version = tag[1:]
        self.find()

    def find(self):
        """What the release holds already, from a run before this one."""
        found = [r for r in json.loads(gh('api', f'repos/{self.repo}/releases?per_page=100')) if r['tag_name'] == self.tag]
        self.manifest = None
        self.exists = bool(found)
        self.prerelease = found[0]['prerelease'] if found else True
        if found and any(a['name'] == 'latest.json' for a in found[0]['assets']):
            gh('release', 'download', self.tag, '-R', self.repo, '-p', 'latest.json', '-D', self.work, '--clobber')
            self.manifest = os.path.join(self.work, 'latest.json')

    def published(self):
        if not self.manifest:
            return set()
        with open(self.manifest, encoding='utf-8') as f:
            files = json.load(f)['files']
        return {job for job in BUILDS if all(k in files for k in keys(job))}

    def fetch(self, job):
        """Downloads what [job] built: (platform, path, name on the release) of each file."""
        artifact, files = BUILDS[job]
        listed = json.loads(gh('api', f'repos/{self.repo}/actions/runs/{self.run}/artifacts?name={artifact}&per_page=100'))['artifacts']
        listed = [a for a in listed if not a['expired']]
        if not listed:
            raise RuntimeError(f'{job} left no {artifact}')
        newest = max(listed, key=lambda a: a['created_at'])
        archive = os.path.join(self.work, f'{artifact}.zip')
        with open(archive, 'wb') as f:
            gh('api', f"repos/{self.repo}/actions/artifacts/{newest['id']}/zip", out=f)
        made = []
        with zipfile.ZipFile(archive) as z:
            for built, name, platform in files:
                path = os.path.join(self.work, name)
                with z.open(built) as src, open(path, 'wb') as dst:
                    shutil.copyfileobj(src, dst)
                if not os.path.getsize(path):
                    raise RuntimeError(f'{job}: {built} is empty')
                made.append((platform, path, name))
        os.remove(archive)
        return made

    def write_list(self, made, pending):
        out = os.path.join(self.work, 'list')
        base = f'https://github.com/{self.repo}/releases/download/{self.tag}'
        command = [sys.executable, os.path.join(HERE, 'make_update.py'), self.version, '--notes-file', self.notes_file,
                   '--page', f'https://github.com/{self.repo}/releases/tag/{self.tag}', '--out', out]
        if self.manifest:
            command += ['--add-to', self.manifest]
        for platform, path, name in made:
            command += ['--file', platform, path, f'{base}/{name}']
        for platform in pending:
            command += ['--pending', platform]
        key = os.path.join(self.work, 'update-signing-key.pem')
        try:
            with open(os.open(key, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), 'w') as f:
                f.write(self.signing_key.strip() + '\n')
            subprocess.run([*command, '--key', key], check=True)
        finally:
            if os.path.exists(key):
                os.remove(key)
        return [os.path.join(out, 'latest.json'), os.path.join(out, 'latest.json.sig')]

    def add(self, job):
        """Puts what [job] built on the release."""
        made = self.fetch(job)
        have = self.published() | {job}
        lists = self.write_list(made, [k for other in BUILDS if other not in have for k in keys(other)])
        if not self.exists:
            gh('release', 'create', self.tag, '-R', self.repo, '--verify-tag', '--prerelease',
               '--title', f'Bijou {self.version}', '--notes-file', self.notes_file)
            self.exists = True
        # the files before the list that names them
        gh('release', 'upload', self.tag, *[path for _, path, _ in made], '-R', self.repo, '--clobber')
        gh('release', 'upload', self.tag, *lists, '-R', self.repo, '--clobber')
        self.manifest = shutil.copy(lists[0], os.path.join(self.work, 'latest.json'))
        for _, path, _ in made:
            os.remove(path)
        print(f'On the release: {job}', flush=True)

    def promote(self):
        """Makes it the Latest release, once: unless a newer version is out already."""
        if not self.prerelease or not all(job in self.published() for job in LATEST_NEEDS):
            return
        others = [r['tag_name'] for r in json.loads(gh('api', f'repos/{self.repo}/releases?per_page=100'))
                  if not r['prerelease'] and not r['draft'] and r['tag_name'].startswith('v')]
        newest = all(number(self.version) > number(t[1:]) for t in others if t[1:].replace('.', '').isdigit())
        gh('release', 'edit', self.tag, '-R', self.repo, '--prerelease=false', f'--latest={str(newest).lower()}')
        self.prerelease = False
        print('It is the Latest release now' if newest else 'Released; a newer version stays the Latest', flush=True)


def finished(repo, run, attempt):
    """How each platform's job ended; the ones still going are left out. An attempt that builds only
    what failed lists the jobs that were fine before it too."""
    jobs = json.loads(gh('api', f'repos/{repo}/actions/runs/{run}/attempts/{attempt}/jobs?per_page=100'))['jobs']
    return {j['name']: j['conclusion'] for j in jobs if j['name'] in BUILDS and j['status'] == 'completed'}


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('--notes-file', required=True)
    ap.add_argument('--every', type=float, default=30, help='seconds between looks (default: %(default)s)')
    a = ap.parse_args()
    key = os.environ.get('UPDATE_SIGNING_KEY', '')
    if not key.strip():
        sys.exit('::error::No UPDATE_SIGNING_KEY secret: installed copies would not believe the update list.')
    repo, run = os.environ['GITHUB_REPOSITORY'], os.environ['GITHUB_RUN_ID']

    with tempfile.TemporaryDirectory() as work:
        release = Release(repo, run, os.environ['GITHUB_REF_NAME'], a.notes_file, key, work)
        broken = {}
        while True:
            try:
                ended = finished(repo, run, os.environ['GITHUB_RUN_ATTEMPT'])
            except RuntimeError as e:
                # (the job's own time limit ends this if GitHub stays away)
                print(f'::warning::{e}', flush=True)
                time.sleep(a.every)
                continue
            for job in BUILDS:
                if ended.get(job) == 'success' and job not in release.published() and job not in broken:
                    try:
                        release.add(job)
                        release.promote()
                    except (RuntimeError, KeyError, zipfile.BadZipFile, subprocess.CalledProcessError) as e:
                        # (only this one: the others still go out)
                        broken[job] = str(e)
                        print(f'::error::{job} could not be published: {e}', flush=True)
                        release.find()
            if len(ended) == len(BUILDS):
                break
            time.sleep(a.every)
        release.promote()

        missing = [job for job in BUILDS if job not in release.published()]
        for job in missing:
            if job not in broken:
                print(f'::error::{job} is not on the release: its build ended as "{ended[job]}".')
        if missing:
            sys.exit('Not everything is released. "Re-run failed jobs" builds what is missing and adds it.')
        print(f'Bijou {release.version} is complete.')


if __name__ == '__main__':
    main()
