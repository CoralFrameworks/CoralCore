#!/usr/bin/env sh
# ==================================================================================================
# CoralCore dependency bootstrap
# ==================================================================================================
# Clone or update every repository declared in .gitmodules.
#
# CoralCore declares two: `libs/minilog`, the logging library the framework compiles into
# `coral-core`, and `third_party/libgtest`, which carries `update = none`. That attribute is on
# purpose: a parent project supplies the one GoogleTest target in its tree, so a recursive update must
# not download a second copy. This tool therefore fetches Minilog and leaves an `update = none`
# checkout exactly as it is -- which also means a GoogleTest copy placed there by hand (or by the
# application's own bootstrap) is never touched.
#
# A standalone checkout that builds the tests (`-DCORAL_BUILD_TESTS=ON`) needs GoogleTest. Either pass
# --all to fetch it through this tool, run the command .gitmodules documents:
#
#   git -c submodule.third_party/libgtest.update=checkout submodule update --init third_party/libgtest
#
# or point `CORAL_GTEST_DIR` at a checkout. As a subproject the application's own GoogleTest is used.
#
# The repositories are idempotent: rerunning the tool updates what is already there and stops instead
# of discarding local changes.
#
# Usage:
#   ./scripts/bootstrap.sh          # Minilog only; `update = none` checkouts are left alone
#   ./scripts/bootstrap.sh --all    # also fetch the `update = none` checkouts (GoogleTest)
# ==================================================================================================

set -eu

ROOT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
GITMODULES="$ROOT_DIR/.gitmodules"
INCLUDE_SKIPPED=0

for arg in "$@"; do
  case "$arg" in
    --all) INCLUDE_SKIPPED=1 ;;
    -h|--help)
      printf '%s\n' "usage: $0 [--all]  (--all also fetches checkouts marked 'update = none')"
      exit 0
      ;;
    *)
      printf 'error: unknown argument: %s\n' "$arg" >&2
      exit 2
      ;;
  esac
done

say() { printf '%s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

[ -f "$GITMODULES" ] || die "no .gitmodules in $ROOT_DIR"
command -v git >/dev/null 2>&1 || die "git is required"

cd "$ROOT_DIR"

# A checked-out submodule stores .git as a file rather than a directory, so test for any entry.
is_git_checkout() {
  [ -e "$1/.git" ]
}

clone_repo() {
  path=$1
  url=$2
  say "Cloning $url"
  say "     -> $path"
  mkdir -p "$(dirname -- "$path")"
  # A failed clone (or an interrupted one) must not be mistaken for a usable checkout on the next
  # run, so the partial directory is removed instead of being left behind.
  if ! git clone "$url" "$path"; then
    rm -rf "$path"
    die "cloning $url failed; check the network and rerun"
  fi
}

update_repo() {
  path=$1
  url=$2

  if is_git_checkout "$path"; then
    say "Updating $path"
    git -C "$path" fetch --prune origin

    branch=$(git -C "$path" symbolic-ref --quiet --short HEAD 2>/dev/null || true)
    if [ -z "$branch" ]; then
      # A plain `git submodule update` leaves the submodule on a detached commit. Follow the remote
      # default branch instead, which is what this tool is for.
      git -C "$path" remote set-head origin --auto >/dev/null 2>&1 || true
      default_ref=$(git -C "$path" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
      [ -n "$default_ref" ] || die "cannot determine the default branch of $url for $path"
      branch=${default_ref#origin/}
      say "  detached HEAD; switching to the remote default branch $branch"
      git -C "$path" checkout "$branch"
    fi

    git -C "$path" pull --ff-only origin "$branch"
  elif [ -d "$path" ] && [ -z "$(ls -A "$path" 2>/dev/null || true)" ]; then
    # An interrupted checkout can leave the directory behind but empty; cloning into it is safe.
    clone_repo "$path" "$url"
  elif [ -e "$path" ]; then
    die "$path exists but is not a Git checkout; move it away and rerun"
  else
    clone_repo "$path" "$url"
  fi

  # Nested repositories (Minilog carries none today, but a dependency may declare its own).
  git -C "$path" submodule update --init --recursive
}

submodules=$(git config -f "$GITMODULES" --get-regexp '^submodule\..*\.path$') ||
  die "no submodules are declared in $GITMODULES"

printf '%s\n' "$submodules" | while IFS=' ' read -r key path; do
  [ -n "$key" ] || continue

  # key is `submodule.<name>.path`; the matching URL and `update` use the same name.
  name=${key#submodule.}
  name=${name%.path}
  url=$(git config -f "$GITMODULES" --get "submodule.$name.url") ||
    die "no URL for submodule $name"

  update=$(git config -f "$GITMODULES" --get "submodule.$name.update" 2>/dev/null || true)
  if [ "$update" = "none" ] && [ "$INCLUDE_SKIPPED" -eq 0 ]; then
    say "Skipping $path (update = none; pass --all to fetch it)"
    continue
  fi

  update_repo "$path" "$url"
done

say ""
say "Dependencies are ready."
say "  cmake -S . -B build -DCMAKE_BUILD_TYPE=Release"
say "  cmake --build build"
say "  ctest --test-dir build --output-on-failure"
