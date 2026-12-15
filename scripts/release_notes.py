#!/usr/bin/env python3
"""Release notes for a tag, from what was merged into mine since the release before it.

    python3 scripts/release_notes.py v1.0.2 [--intro "What the tag's message says"]

Each merged pull request is one line, its title without the conventional-commit type, grouped
by that type: New (feat), Fixes (fix), Faster (perf), and Behind the scenes (everything else).
A version bump ("chore: bump version to …") is left out. Commits pushed to mine directly, not
through a pull request, are listed the same way by their subject.

The notes are plain text: the app's update box shows them as they are (update_dialog.dart), and
the GitHub release shows the same. An intro (the tag's own message, when it says more than
"Bijou <version>") goes above the list. With nothing merged and no intro, the notes are just
"Bijou <version>", as before.

Run where the repository's history and tags are fetched (actions/checkout with fetch-depth 0).
"""

import argparse
import re
import subprocess
import sys

SECTIONS = [
    ('feat', 'New'),
    ('fix', 'Fixes'),
    ('perf', 'Faster'),
    (None, 'Behind the scenes'),
]
CONVENTIONAL = re.compile(r'^(?P<type>[a-z]+)(?:\([^)]*\))?!?:\s*(?P<title>.+)$')
MERGE = re.compile(r'^Merge pull request #(?P<number>\d+) from ')
BUMP = re.compile(r'^chore(?:\([^)]*\))?:\s*bump (?:the )?version\b', re.IGNORECASE)


def git(*args):
    return subprocess.run(['git', *args], check=True, capture_output=True, text=True).stdout


def previous_tag(tag):
    """The release tag before [tag] on its history, or None for the first release."""
    try:
        return git('describe', '--tags', '--abbrev=0', '--match', 'v[0-9]*', f'{tag}^').strip() or None
    except subprocess.CalledProcessError:
        return None


def changes(since, tag):
    """(title as written, pull request number or None) for each change on mine's own line."""
    span = f'{since}..{tag}' if since else tag
    out = git('log', '--first-parent', '--reverse', '--format=%s%x1f%b%x1e', span)  # oldest first
    for record in out.split('\x1e'):
        record = record.strip('\n')
        if not record:
            continue
        subject, _, body = record.partition('\x1f')
        merge = MERGE.match(subject)
        if merge:
            # A merged pull request: GitHub puts its title on the first line of the body.
            title = next((line.strip() for line in body.splitlines() if line.strip()), subject)
            yield title, int(merge.group('number'))
        elif not subject.startswith('Merge '):
            yield subject, None


def notes(tag, intro=''):
    version = tag[1:] if tag.startswith('v') else tag
    grouped = {name: [] for _, name in SECTIONS}
    since = previous_tag(tag)
    for written, number in changes(since, tag):
        if BUMP.match(written):
            continue
        m = CONVENTIONAL.match(written)
        kind, title = (m.group('type'), m.group('title')) if m else (None, written)
        title = title[:1].upper() + title[1:]
        if number:
            title += f' (#{number})'
        name = next((n for t, n in SECTIONS if t == kind), SECTIONS[-1][1])
        grouped[name].append(title)

    parts = []
    intro = intro.strip()
    if intro and intro != f'Bijou {version}':
        parts.append(intro)
    for _, name in SECTIONS:
        if grouped[name]:
            parts.append(name + '\n' + '\n'.join(f'- {t}' for t in grouped[name]))
    return '\n\n'.join(parts) if parts else f'Bijou {version}'


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('tag', help='the release tag, e.g. v1.0.2')
    ap.add_argument('--intro', default='', help="the tag's own message, put above the list")
    a = ap.parse_args()
    sys.stdout.write(notes(a.tag, a.intro) + '\n')


if __name__ == '__main__':
    main()
