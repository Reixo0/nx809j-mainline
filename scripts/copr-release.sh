#!/usr/bin/env bash
# Build a release of the NX809J's packages and submit it to COPR, from
# committed and pushed sources only: never the working trees, which carry
# debug edits (the kernel tree) and unfinished work (the forks).
#
#   1. checks that this repo's HEAD, the kernel's branch and the forks'
#      main are pushed, and stops if not;
#   2. builds from clean worktrees under $REL: this repo at HEAD, the kernel
#      at $KERNEL_BRANCH, Larks, LarksPhone, larks-apps and larks-gpui at their
#      pushed main;
#   3. packs the RPM tree (scripts/fedora-pkgs.sh) and copies it with fedora/
#      to the phone, which makes the source RPMs and submits them
#      (fedora/copr-build.sh: needs copr-cli's token in ~/.config/copr there).
#
# Versions come from git (commit counts, dates), so every release upgrades
# the last one with a plain `dnf upgrade`.
#
# Usage: scripts/copr-release.sh [build|submit|all]   (default: all)
#   REL      work directory (default out/release)
#   PHONE    ssh target that submits (default alarm@172.16.42.1, the USB link)
#   SYSROOT  Fedora sysroot for the cross builds
#            (default $LARKS_DEV/sysroot-fedora)
#   PROJECT  COPR project (default nx809j)
#   KERNEL_DIR     kernel git checkout (default $ROOT/linux-next1215)
#   KERNEL_BRANCH  kernel branch (default nx809j-next1215)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEV=$(realpath "${LARKS_DEV:-$HOME/larks-build}")  # checkouts of larks, larks-phone, larks-apps, larks-gpui
REL=$(realpath -m "${REL:-$ROOT/out/release}")
PHONE=${PHONE:-alarm@172.16.42.1}
SYSROOT=$(realpath "${SYSROOT:-$DEV/sysroot-fedora}")
PROJECT=${PROJECT:-nx809j}
KERNEL_DIR=$(realpath "${KERNEL_DIR:-$ROOT/linux-next1215}")
KERNEL_BRANCH=${KERNEL_BRANCH:-nx809j-next1215}
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=8
  -o UserKnownHostsFile="$HOME/.ssh/known_hosts.nx809j-arch" -o HostKeyAlias=172.16.42.1)

die() { echo "copr-release: $*" >&2; exit 1; }

# pushed REPO LOCAL REMOTE: LOCAL is on REMOTE (fetched first)
pushed() {
  git -C "$1" fetch -q "${3%%/*}"
  git -C "$1" merge-base --is-ancestor "$2" "$3" ||
    die "$1: $2 is not pushed to $3"
}

# worktree REPO DIR REF: a clean, detached checkout of REF in DIR
worktree() {
  # Resolve REF in REPO: inside an existing worktree "HEAD" is its own.
  local rev; rev=$(git -C "$1" rev-parse --verify "$3^{commit}")
  if [[ -e $2/.git ]]; then
    git -C "$2" checkout -q --detach --force "$rev"
    git -C "$2" clean -qfdx -e /out/ -e /linux/ -e /tools
  else
    git -C "$1" worktree prune
    git -C "$1" worktree add -q --detach "$2" "$rev"
  fi
}

build() {
  pushed "$ROOT" HEAD origin/master
  pushed "$KERNEL_DIR" "$KERNEL_BRANCH" "github/$KERNEL_BRANCH"
  for f in larks larks-phone larks-apps larks-gpui; do pushed "$DEV/$f" reixo/main reixo/main; done

  mkdir -p "$REL"
  worktree "$ROOT" "$REL/repo" HEAD
  worktree "$KERNEL_DIR" "$REL/repo/linux" "$KERNEL_BRANCH"
  # Third-party downloads (busybox, topology library): not in git
  ln -sfn "$ROOT/tools" "$REL/repo/tools"
  # larks-gpui: the touch fork of gpui the apps build against
  for f in larks larks-phone larks-apps larks-gpui; do
    worktree "$DEV/$f" "$REL/larks-build/$f" reixo/main
  done
  echo "release sources: repo $(git -C "$REL/repo" rev-parse --short HEAD)," \
    "kernel $(git -C "$REL/repo/linux" rev-parse --short HEAD)," \
    "$(for f in larks larks-phone larks-apps larks-gpui; do
         printf '%s %s ' "$f" "$(git -C "$REL/larks-build/$f" rev-parse --short HEAD)"; done)"

  # Each release's kernel has a name of its own (the count of our commits, as
  # in the package's version): kernel packages install side by side, and two
  # with one name own the same module folder, which stops every update.
  local base
  base=$(git -C "$REL/repo/linux" describe --tags --abbrev=0 --match 'next-*')
  export LOCALVERSION=-r$(git -C "$REL/repo/linux" rev-list --count "$base..HEAD")
  # Refresh .config in case the kernel branch or configs/nx809j.config changed
  rm -f "$REL/repo/out/kernel/.config"
  "$REL/repo/scripts/build.sh" all
  # Mesa's source is a download, kept outside the clean worktrees
  MESA_TARBALL=${MESA_TARBALL:-$DEV/work/mesa-26.2.8-dl/mesa-26.2.8.tar.xz} \
  SYSROOT=$SYSROOT LARKS_BUILD=$REL/larks-build STAGE=$REL/larks-build/stage-fedora \
    "$REL/repo/scripts/build-larks.sh"
  LARKS_BUILD=$REL/larks-build STAGE=$REL/larks-build/stage-fedora \
    "$REL/repo/scripts/fedora-pkgs.sh"
  ls "$REL/repo/out/fedora/rpmbuild/SPECS"
}

submit() {
  T=$REL/repo/out/fedora/rpmbuild
  [[ -d $T/SPECS ]] || die "no RPM tree in $T: run the build step first"
  "${SSH[@]}" "$PHONE" 'copr-cli whoami >/dev/null' ||
    die "copr-cli on $PHONE has no token: put the API token from https://copr.fedorainfracloud.org/api/ in ~/.config/copr there"
  "${SSH[@]}" "$PHONE" 'rm -rf /var/tmp/nx809j-release && mkdir -p /var/tmp/nx809j-release'
  tar -C "$REL/repo" -cf - fedora out/fedora/rpmbuild |
    "${SSH[@]}" "$PHONE" 'tar -xf - -C /var/tmp/nx809j-release'
  "${SSH[@]}" "$PHONE" "cd /var/tmp/nx809j-release && fedora/copr-build.sh out/fedora/rpmbuild $PROJECT"
}

case ${1:-all} in
  build) build ;;
  submit) submit ;;
  all) build; submit ;;
  *) echo "usage: $0 [build|submit|all]" >&2; exit 1 ;;
esac
