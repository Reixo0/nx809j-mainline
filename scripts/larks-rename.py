#!/usr/bin/env python3
"""Rename Denial and its sister projects to Larks in a git checkout.

Denial -> Larks, Droidloom -> LarksDroid, Phonewave -> LarksPhone and
gpui-touch -> larks-gpui, case preserved (deniald -> larksd, DenialWindow ->
LarksWindow, DENIAL_X -> LARKS_X), in file contents and in tracked paths.

Left alone:
  * licence files and copyright lines: the original authors' notices stay,
    as their licences require;
  * URLs of upstream resources that have no copy under Reixo0 (skia, teto,
    denial-plugins, release downloads, package repositories, caches, badges):
    they are dependencies, not our names. Links to the repos we own move to
    their new Reixo0 names.

Usage: larks-rename.py [--apply] DIR...   (default: a dry run with a report)
"""
import os
import re
import subprocess
import sys
from collections import Counter

OWNED = {  # upstream repo name -> our renamed repo
    "denial": "larks",
    "denial-apps": "larks-apps",
    "phonewave": "larks-phone",
    "droidloom": "larks-droid",
    "gpui-touch": "larks-gpui",
    "flutter": "larks-flutter",
    "denial-keyboard-languages": "larks-keyboard-languages",
}

# Upstream URLs that must keep working: protected from every rewrite.
PROTECT = re.compile(
    r"""https?://(?:
        [A-Za-z0-9.-]*denialwm\.(?:org|github\.io)[^\s"'<>)\]`]*
      | [A-Za-z0-9.-]*\.cachix\.org[^\s"'<>)\]`]*
      | img\.shields\.io[^\s"'<>)\]`]*
      | github\.com/denialwm/(?!(?:%s)(?:\.git)?(?:[\s"'<>)\]`]|$))[^\s"'<>)\]`]*
      | github\.com/(?:denialwm|Reixo0)/[A-Za-z0-9_.-]+/(?:releases|tree|blob|commit|actions|tags|raw)[^\s"'<>)\]`]*
    )""" % "|".join(re.escape(k) for k in OWNED),
    re.X,
)
OWNED_URL = re.compile(
    r"github\.com/(?:denialwm|Reixo0)/(%s)(\.git)?(?=[\s\"'<>)\]`#/]|$)"
    % "|".join(sorted((re.escape(k) for k in OWNED), key=len, reverse=True))
)

# Brand words, longest first; each maps to (Camel, lower, UPPER).
WORDS = [
    ("gpui-touch", None),  # repo name only
    ("denialwm", ("Larks", "larks", "LARKS")),
    ("droidloom", ("LarksDroid", "larksdroid", "LARKSDROID")),
    ("phonewave", ("LarksPhone", "larksphone", "LARKSPHONE")),
    ("denial", ("Larks", "larks", "LARKS")),
]
BRAND = re.compile(r"gpui-touch|denialwm|droidloom|phonewave|denial", re.I)


def replace_word(m):
    w = m.group(0)
    key = w.lower()
    if key == "gpui-touch":
        return "larks-gpui"
    camel, lower, upper = dict(WORDS)[key]
    if w.isupper() and len(w) > 1:
        return upper
    if w[0].isupper():
        return camel
    return lower


def rename_text(text):
    """Returns the renamed text; protected URLs and copyright lines kept."""
    out = []
    for line in text.splitlines(keepends=True):
        if re.search(r"copyright|SPDX-FileCopyrightText", line, re.I):
            out.append(line)
            continue
        keep = []

        def stash(m):
            keep.append(m.group(0))
            return "\0%d\0" % (len(keep) - 1)

        line = PROTECT.sub(stash, line)
        line = re.sub(r"denial[- ]of[- ]service|permission denial|\bdenials\b|denial of the", stash, line, flags=re.I)
        line = re.sub(r"github\.com/denialwm(?=['\"]|$)", stash, line)
        # Names on upstream infrastructure: the skia fork's release branches
        # and the Nix binary cache (host name and signing key name).
        line = re.sub(r"denial/\d+\.\d+\.\d+-r\d+", stash, line)
        line = re.sub(r"denial(?:\\\\|\\)?\.cachix(?:\\\\|\\)?\.org", stash, line)
        line = OWNED_URL.sub(
            lambda m: "github.com/Reixo0/%s%s" % (OWNED[m.group(1)], m.group(2) or ""), line
        )
        # The repo URLs just written must not be renamed again.
        line = re.sub(r"github\.com/Reixo0/larks[A-Za-z0-9_.-]*", stash, line)
        line = BRAND.sub(replace_word, line)
        line = re.sub(r"\0(\d+)\0", lambda m: keep[int(m.group(1))], line)
        out.append(line)
    return "".join(out)


def is_licence(path):
    # Licence texts only (LICENSE, LICENSE.md, NOTICE.txt, ...), not code
    # such as licenses.rs.
    base = os.path.basename(path).upper()
    stem, ext = os.path.splitext(base)
    return (
        stem in ("LICENSE", "LICENCE", "COPYING", "NOTICE")
        and ext in ("", ".MD", ".TXT", ".RST")
    ) or "/LICENSES/" in "/" + path.upper()


def tracked(repo):
    out = subprocess.run(
        ["git", "-C", repo, "ls-files", "-z"], check=True, capture_output=True
    ).stdout
    return [p for p in out.decode().split("\0") if p]


def main():
    apply = "--apply" in sys.argv
    skip = tuple(a.split("=", 1)[1] for a in sys.argv[1:] if a.startswith("--skip="))
    repos = [a for a in sys.argv[1:] if not a.startswith("--")]
    if not repos:
        sys.exit(__doc__)
    for repo in repos:
        # --skip=PREFIX leaves a subtree alone (e.g. exported kernel patches).
        files = [p for p in tracked(repo) if not (skip and p.startswith(skip))]
        changed, tokens, moved = 0, Counter(), []
        for path in files:
            full = os.path.join(repo, path)
            if os.path.islink(full) or not os.path.isfile(full) or is_licence(path):
                continue
            data = open(full, "rb").read()
            if b"\0" in data[:8192]:
                continue
            try:
                text = data.decode("utf-8")
            except UnicodeDecodeError:
                continue
            new = rename_text(text)
            if new != text:
                changed += 1
                for m in BRAND.finditer(text):
                    tokens[m.group(0)] += 1
                if apply:
                    mode = os.stat(full).st_mode
                    os.chmod(full, mode | 0o200)
                    with open(full, "w", encoding="utf-8", newline="") as f:
                        f.write(new)
                    os.chmod(full, mode)
        for path in files:
            if is_licence(path):
                # The notice stays word for word; the file moves with its
                # directory.
                d = os.path.dirname(path)
                if BRAND.search(d):
                    moved.append((path, os.path.join(BRAND.sub(replace_word, d), os.path.basename(path))))
            elif BRAND.search(path):
                moved.append((path, BRAND.sub(replace_word, path)))
        print(f"{repo}: {changed} files changed, {len(moved)} paths renamed")
        print("  words:", ", ".join(f"{k} {v}" for k, v in tokens.most_common(12)))
        if apply:
            # Deepest first, so a directory moves after the files in it.
            for old, new in sorted(moved, key=lambda p: -p[0].count("/")):
                os.makedirs(os.path.join(repo, os.path.dirname(new)), exist_ok=True)
                subprocess.run(["git", "-C", repo, "mv", "-k", old, new], check=True)
            for d, _, _ in sorted(os.walk(repo), key=lambda w: -w[0].count("/")):
                if "/.git" not in d and d != repo and not os.listdir(d):
                    os.rmdir(d)
        else:
            for old, new in moved[:8]:
                print(f"  {old} -> {new}")


if __name__ == "__main__":
    main()
