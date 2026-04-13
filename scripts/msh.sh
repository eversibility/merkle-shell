#!/usr/bin/env bash
set -e

PATH=@runtimePath@:$PATH

SELF="$(readlink -f "$0" 2>/dev/null || realpath "$0")"
SELF_DIR="$(dirname "$SELF")"

MSH_DIR="$PWD/.msh"
REPO_DIR="$MSH_DIR/data/repo.git"

if [ ! -d "$REPO_DIR" ]; then
  git init --bare "$REPO_DIR" >/dev/null 2>&1
fi

hash_dir() {
  (
    cd "$1" || exit

    find . \
      -mindepth 1 \
      -not -path "./.git/*" \
      -not -path "./.msh/*" \
      -type f -print0 \
    | sort -z \
    | xargs -0 sha256sum 2>/dev/null \
    | sha256sum \
    | cut -c1-64
  )
}

copy_into() {
  src="$1"
  dst="$2"
  mkdir -p "$dst"
  cp -a "$src"/. "$dst"/ 2>/dev/null || true
  rm -rf "$dst/.msh"
}

STATE="${1:-}"

TMPDIR=/tmp SIM_DIR=$(mktemp -d)

cleanup() {
  rm -rf "$SIM_DIR"
}
trap cleanup EXIT

resolve_state() {
  local prefix="$1"
  local matches
  matches=$(GIT_DIR="$REPO_DIR" git for-each-ref --format='%(refname:short)' "refs/states/$prefix*" 2>/dev/null \
    | sed 's|^states/||')
  local count
  count=$(echo "$matches" | grep -c . 2>/dev/null || echo 0)
  if [ "$count" -eq 0 ]; then
    echo "msh: state $prefix not found" >&2
    exit 1
  elif [ "$count" -gt 1 ]; then
    echo "msh: ambiguous state prefix $prefix" >&2
    echo "$matches" | sed 's/^/  /' >&2
    exit 1
  fi
  echo "$matches"
}

if [ -n "$STATE" ]; then
  FULL_STATE=$(resolve_state "$STATE")
  mkdir -p "$SIM_DIR"
  GIT_DIR="$REPO_DIR" GIT_WORK_TREE="$SIM_DIR" git checkout "refs/states/$FULL_STATE" -- .
else
  copy_into "$PWD" "$SIM_DIR"
fi

@bwrap@ \
  --die-with-parent \
  --unshare-net \
  --tmpfs / \
  --dir /tmp \
  --dir /var \
  --tmpfs /tmp \
  --tmpfs /var/tmp \
  --ro-bind /nix/store /nix/store \
  --bind /nix/var/nix /nix/var/nix \
  --bind "$SIM_DIR" /home/msh \
  --bind "$REPO_DIR" /msh-repo \
  --ro-bind @nixBin@ /bin \
  --ro-bind "$SELF_DIR" /msh-bin \
  --ro-bind @initScript@ /msh-init \
  --proc /proc \
  --dev /dev \
  --dir /home \
  --chdir /home/msh \
  @bashBin@ --init-file /msh-init

FINAL=$(hash_dir "$SIM_DIR")

if ! GIT_DIR="$REPO_DIR" git rev-parse --verify "refs/states/$FINAL" >/dev/null 2>&1; then
  export GIT_AUTHOR_NAME=msh
  export GIT_AUTHOR_EMAIL=msh@localhost
  export GIT_COMMITTER_NAME=msh
  export GIT_COMMITTER_EMAIL=msh@localhost
  GIT_DIR="$REPO_DIR" GIT_WORK_TREE="$SIM_DIR" git add -A
  TREE=$(GIT_DIR="$REPO_DIR" GIT_WORK_TREE="$SIM_DIR" git write-tree)
  COMMIT=$(GIT_DIR="$REPO_DIR" git commit-tree "$TREE" -m "state $FINAL")
  GIT_DIR="$REPO_DIR" git update-ref "refs/states/$FINAL" "$COMMIT"
fi
