#!/usr/bin/env bash
#
# Unit tests for msh
# Tests the core functions: hash_dir, copy_into, state storage/retrieval.
#
set -euo pipefail

PASS=0
FAIL=0
TEST_TMPDIR=""

# --- helpers -----------------------------------------------------------

setup() {
  TEST_TMPDIR=$(mktemp -d)
}

teardown() {
  rm -rf "$TEST_TMPDIR"
}

assert_eq() {
  local label="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    PASS=$((PASS + 1))
    echo "  PASS: $label"
  else
    FAIL=$((FAIL + 1))
    echo "  FAIL: $label"
    echo "    expected: $expected"
    echo "    actual:   $actual"
  fi
}

assert_ne() {
  local label="$1" val1="$2" val2="$3"
  if [[ "$val1" != "$val2" ]]; then
    PASS=$((PASS + 1))
    echo "  PASS: $label"
  else
    FAIL=$((FAIL + 1))
    echo "  FAIL: $label (values should differ)"
    echo "    both: $val1"
  fi
}

assert_true() {
  local label="$1"
  shift
  if "$@"; then
    PASS=$((PASS + 1))
    echo "  PASS: $label"
  else
    FAIL=$((FAIL + 1))
    echo "  FAIL: $label"
  fi
}

assert_false() {
  local label="$1"
  shift
  if ! "$@"; then
    PASS=$((PASS + 1))
    echo "  PASS: $label"
  else
    FAIL=$((FAIL + 1))
    echo "  FAIL: $label (expected failure)"
  fi
}

# --- functions under test (extracted from flake.nix) -------------------

hash_dir() {
  (
    cd "$1" || exit

    if command -v sha256sum >/dev/null 2>&1; then
      sha_cmd=( sha256sum )
    else
      sha_cmd=( shasum -a 256 )
    fi

    if stat -c '%a' . >/dev/null 2>&1; then
      stat_args=( -c '%a' )
    else
      stat_args=( -f '%Lp' )
    fi

    list=$(mktemp)

    find . \
      -mindepth 1 \
      -not -path "./.git/*" \
      -not -path "./.msh/*" \
      -type f -print0 \
    | sort -z > "$list"

    {
      if [ -s "$list" ]; then
        paste -d ' ' \
          <(xargs -0 -a "$list" stat "${stat_args[@]}" 2>/dev/null) \
          <(xargs -0 -a "$list" "${sha_cmd[@]}" 2>/dev/null)
      fi
    } | "${sha_cmd[@]}" | cut -c1-64

    rm -f "$list"
  )
}

copy_into() {
  src="$1"
  dst="$2"
  mkdir -p "$dst"
  cp -a "$src"/. "$dst"/ 2>/dev/null || true
  rm -rf "$dst/.msh"
}

# --- test suites -------------------------------------------------------

test_hash_dir_deterministic() {
  echo "== hash_dir: deterministic for identical content =="
  setup
  local d="$TEST_TMPDIR/det"
  mkdir -p "$d"
  echo "hello" > "$d/a.txt"
  echo "world" > "$d/b.txt"

  local h1 h2
  h1=$(hash_dir "$d")
  h2=$(hash_dir "$d")
  assert_eq "same dir hashes identically" "$h1" "$h2"
  teardown
}

test_hash_dir_length() {
  echo "== hash_dir: output is exactly 64 characters =="
  setup
  local d="$TEST_TMPDIR/len"
  mkdir -p "$d"
  echo "data" > "$d/file"

  local h
  h=$(hash_dir "$d")
  assert_eq "hash length is 64" "64" "${#h}"
  teardown
}

test_hash_dir_different_content() {
  echo "== hash_dir: different content produces different hash =="
  setup
  local d1="$TEST_TMPDIR/d1" d2="$TEST_TMPDIR/d2"
  mkdir -p "$d1" "$d2"
  echo "aaa" > "$d1/f"
  echo "bbb" > "$d2/f"

  local h1 h2
  h1=$(hash_dir "$d1")
  h2=$(hash_dir "$d2")
  assert_ne "different content -> different hash" "$h1" "$h2"
  teardown
}

test_hash_dir_different_filenames() {
  echo "== hash_dir: different filenames produce different hash =="
  setup
  local d1="$TEST_TMPDIR/d1" d2="$TEST_TMPDIR/d2"
  mkdir -p "$d1" "$d2"
  echo "same" > "$d1/alpha.txt"
  echo "same" > "$d2/beta.txt"

  local h1 h2
  h1=$(hash_dir "$d1")
  h2=$(hash_dir "$d2")
  assert_ne "different filenames -> different hash" "$h1" "$h2"
  teardown
}

test_hash_dir_ignores_git() {
  echo "== hash_dir: ignores .git directory =="
  setup
  local d="$TEST_TMPDIR/gitignore"
  mkdir -p "$d/.git/objects" "$d/.git/refs"
  echo "content" > "$d/real.txt"
  echo "gitdata" > "$d/.git/HEAD"

  local h1 h2
  h1=$(hash_dir "$d")
  # change .git contents — hash should stay the same
  echo "changed" > "$d/.git/HEAD"
  echo "more" > "$d/.git/objects/pack"
  h2=$(hash_dir "$d")
  assert_eq ".git changes do not affect hash" "$h1" "$h2"
  teardown
}

test_hash_dir_ignores_msh() {
  echo "== hash_dir: ignores .msh directory =="
  setup
  local d="$TEST_TMPDIR/mshignore"
  mkdir -p "$d/.msh/data"
  echo "content" > "$d/real.txt"
  echo "mshdata" > "$d/.msh/state"

  local h1 h2
  h1=$(hash_dir "$d")
  echo "changed" > "$d/.msh/state"
  mkdir -p "$d/.msh/data/extra"
  echo "extra" > "$d/.msh/data/extra/file"
  h2=$(hash_dir "$d")
  assert_eq ".msh changes do not affect hash" "$h1" "$h2"
  teardown
}

test_hash_dir_empty() {
  echo "== hash_dir: empty directory produces a hash =="
  setup
  local d="$TEST_TMPDIR/empty"
  mkdir -p "$d"

  local h
  h=$(hash_dir "$d")
  assert_eq "empty dir hash length is 64" "64" "${#h}"
  teardown
}

test_hash_dir_empty_deterministic() {
  echo "== hash_dir: empty directories hash identically =="
  setup
  local d1="$TEST_TMPDIR/empty1" d2="$TEST_TMPDIR/empty2"
  mkdir -p "$d1" "$d2"

  local h1 h2
  h1=$(hash_dir "$d1")
  h2=$(hash_dir "$d2")
  assert_eq "two empty dirs hash the same" "$h1" "$h2"
  teardown
}

test_hash_dir_subdirectories() {
  echo "== hash_dir: includes files in subdirectories =="
  setup
  local d1="$TEST_TMPDIR/sub1" d2="$TEST_TMPDIR/sub2"
  mkdir -p "$d1/a/b" "$d2/a/b"
  echo "same" > "$d1/a/b/c.txt"
  echo "same" > "$d2/a/b/c.txt"

  local h1 h2
  h1=$(hash_dir "$d1")
  h2=$(hash_dir "$d2")
  assert_eq "matching nested files hash identically" "$h1" "$h2"

  echo "different" > "$d2/a/b/c.txt"
  h2=$(hash_dir "$d2")
  assert_ne "changed nested file changes hash" "$h1" "$h2"
  teardown
}

test_hash_dir_only_files() {
  echo "== hash_dir: empty subdirectories do not affect hash =="
  setup
  local d1="$TEST_TMPDIR/f1" d2="$TEST_TMPDIR/f2"
  mkdir -p "$d1" "$d2" "$d2/emptydir"
  echo "data" > "$d1/file"
  echo "data" > "$d2/file"

  local h1 h2
  h1=$(hash_dir "$d1")
  h2=$(hash_dir "$d2")
  assert_eq "empty subdir does not affect hash" "$h1" "$h2"
  teardown
}

test_copy_into_basic() {
  echo "== copy_into: copies files correctly =="
  setup
  local src="$TEST_TMPDIR/src" dst="$TEST_TMPDIR/dst"
  mkdir -p "$src/sub"
  echo "hello" > "$src/a.txt"
  echo "nested" > "$src/sub/b.txt"

  copy_into "$src" "$dst"

  assert_true "a.txt exists in dst" [ -f "$dst/a.txt" ]
  assert_true "sub/b.txt exists in dst" [ -f "$dst/sub/b.txt" ]
  assert_eq "a.txt content matches" "hello" "$(cat "$dst/a.txt")"
  assert_eq "sub/b.txt content matches" "nested" "$(cat "$dst/sub/b.txt")"
  teardown
}

test_copy_into_removes_msh() {
  echo "== copy_into: removes .msh from destination =="
  setup
  local src="$TEST_TMPDIR/src" dst="$TEST_TMPDIR/dst"
  mkdir -p "$src/.msh/data"
  echo "file" > "$src/real.txt"
  echo "state" > "$src/.msh/data/state"

  copy_into "$src" "$dst"

  assert_true "real.txt exists" [ -f "$dst/real.txt" ]
  assert_false ".msh dir removed" [ -d "$dst/.msh" ]
  teardown
}

test_copy_into_creates_dst() {
  echo "== copy_into: creates destination if it does not exist =="
  setup
  local src="$TEST_TMPDIR/src" dst="$TEST_TMPDIR/nonexistent/deep/dst"
  mkdir -p "$src"
  echo "data" > "$src/f.txt"

  copy_into "$src" "$dst"

  assert_true "dst was created" [ -d "$dst" ]
  assert_true "file was copied" [ -f "$dst/f.txt" ]
  teardown
}

test_copy_into_preserves_permissions() {
  echo "== copy_into: preserves file permissions =="
  setup
  local src="$TEST_TMPDIR/src" dst="$TEST_TMPDIR/dst"
  mkdir -p "$src"
  echo "#!/bin/bash" > "$src/script.sh"
  chmod 755 "$src/script.sh"

  copy_into "$src" "$dst"

  assert_true "script.sh is executable" [ -x "$dst/script.sh" ]
  teardown
}

test_copy_into_does_not_remove_existing_dst_files() {
  echo "== copy_into: overlays onto existing destination =="
  setup
  local src="$TEST_TMPDIR/src" dst="$TEST_TMPDIR/dst"
  mkdir -p "$src" "$dst"
  echo "new" > "$src/new.txt"
  echo "existing" > "$dst/existing.txt"

  copy_into "$src" "$dst"

  assert_true "new.txt copied" [ -f "$dst/new.txt" ]
  assert_true "existing.txt still there" [ -f "$dst/existing.txt" ]
  teardown
}

test_state_storage_and_retrieval() {
  echo "== state: store and retrieve filesystem state via git refs =="
  setup
  local work_dir="$TEST_TMPDIR/work"
  local repo_dir="$TEST_TMPDIR/repo.git"
  mkdir -p "$work_dir"
  git init --bare "$repo_dir" >/dev/null 2>&1

  echo "version1" > "$work_dir/file.txt"
  local h
  h=$(hash_dir "$work_dir")

  # store state (mirrors the logic in flake.nix post-exit)
  export GIT_AUTHOR_NAME=msh GIT_AUTHOR_EMAIL=msh@localhost
  export GIT_COMMITTER_NAME=msh GIT_COMMITTER_EMAIL=msh@localhost
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git add -A >/dev/null 2>&1
  TREE=$(GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git write-tree 2>/dev/null)
  COMMIT=$(GIT_DIR="$repo_dir" git commit-tree "$TREE" -m "state $h" 2>/dev/null)
  GIT_DIR="$repo_dir" git update-ref "refs/states/$h" "$COMMIT" 2>/dev/null

  # verify ref exists
  if GIT_DIR="$repo_dir" git rev-parse --verify "refs/states/$h" >/dev/null 2>&1; then
    PASS=$((PASS + 1)); echo "  PASS: ref exists"
  else
    FAIL=$((FAIL + 1)); echo "  FAIL: ref exists"
  fi

  # restore into new directory
  local restore_dir="$TEST_TMPDIR/restored"
  mkdir -p "$restore_dir"
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$restore_dir" git checkout "refs/states/$h" -- .

  assert_true "file.txt restored" [ -f "$restore_dir/file.txt" ]
  assert_eq "content matches" "version1" "$(cat "$restore_dir/file.txt")"

  # restored directory should hash the same
  local h_restored
  h_restored=$(hash_dir "$restore_dir")
  assert_eq "restored hash matches original" "$h" "$h_restored"
  teardown
}

test_state_not_found() {
  echo "== state: nonexistent state ref is detected =="
  setup
  local repo_dir="$TEST_TMPDIR/repo.git"
  git init --bare "$repo_dir" >/dev/null 2>&1

  if ! GIT_DIR="$repo_dir" git rev-parse --verify "refs/states/doesnotexist" >/dev/null 2>&1; then
    PASS=$((PASS + 1)); echo "  PASS: bogus ref does not exist"
  else
    FAIL=$((FAIL + 1)); echo "  FAIL: bogus ref does not exist"
  fi
  teardown
}

test_multiple_states() {
  echo "== state: multiple states stored independently =="
  setup
  local work_dir="$TEST_TMPDIR/work"
  local repo_dir="$TEST_TMPDIR/repo.git"
  mkdir -p "$work_dir"
  git init --bare "$repo_dir" >/dev/null 2>&1

  export GIT_AUTHOR_NAME=msh GIT_AUTHOR_EMAIL=msh@localhost
  export GIT_COMMITTER_NAME=msh GIT_COMMITTER_EMAIL=msh@localhost

  # state 1
  echo "v1" > "$work_dir/file.txt"
  local h1
  h1=$(hash_dir "$work_dir")
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git add -A >/dev/null 2>&1
  TREE=$(GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git write-tree 2>/dev/null)
  COMMIT=$(GIT_DIR="$repo_dir" git commit-tree "$TREE" -m "state $h1" 2>/dev/null)
  GIT_DIR="$repo_dir" git update-ref "refs/states/$h1" "$COMMIT" 2>/dev/null

  # state 2
  echo "v2" > "$work_dir/file.txt"
  local h2
  h2=$(hash_dir "$work_dir")
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git add -A >/dev/null 2>&1
  TREE=$(GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git write-tree 2>/dev/null)
  COMMIT=$(GIT_DIR="$repo_dir" git commit-tree "$TREE" -m "state $h2" 2>/dev/null)
  GIT_DIR="$repo_dir" git update-ref "refs/states/$h2" "$COMMIT" 2>/dev/null

  assert_ne "two states have different hashes" "$h1" "$h2"

  # restore state 1 and verify
  local r1="$TEST_TMPDIR/r1"
  mkdir -p "$r1"
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$r1" git checkout "refs/states/$h1" -- .
  assert_eq "state 1 content" "v1" "$(cat "$r1/file.txt")"

  # restore state 2 and verify
  local r2="$TEST_TMPDIR/r2"
  mkdir -p "$r2"
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$r2" git checkout "refs/states/$h2" -- .
  assert_eq "state 2 content" "v2" "$(cat "$r2/file.txt")"
  teardown
}

test_state_idempotent_store() {
  echo "== state: storing same state twice is idempotent =="
  setup
  local work_dir="$TEST_TMPDIR/work"
  local repo_dir="$TEST_TMPDIR/repo.git"
  mkdir -p "$work_dir"
  git init --bare "$repo_dir" >/dev/null 2>&1

  export GIT_AUTHOR_NAME=msh GIT_AUTHOR_EMAIL=msh@localhost
  export GIT_COMMITTER_NAME=msh GIT_COMMITTER_EMAIL=msh@localhost

  echo "data" > "$work_dir/file.txt"
  local h
  h=$(hash_dir "$work_dir")

  # store once
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git add -A >/dev/null 2>&1
  TREE=$(GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git write-tree 2>/dev/null)
  COMMIT=$(GIT_DIR="$repo_dir" git commit-tree "$TREE" -m "state $h" 2>/dev/null)
  GIT_DIR="$repo_dir" git update-ref "refs/states/$h" "$COMMIT" 2>/dev/null

  local ref1
  ref1=$(GIT_DIR="$repo_dir" git rev-parse "refs/states/$h")

  # the conditional guard: if ref already exists, skip
  if ! GIT_DIR="$repo_dir" git rev-parse --verify "refs/states/$h" >/dev/null 2>&1; then
    GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git add -A >/dev/null 2>&1
    TREE=$(GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git write-tree 2>/dev/null)
    COMMIT=$(GIT_DIR="$repo_dir" git commit-tree "$TREE" -m "state $h" 2>/dev/null)
    GIT_DIR="$repo_dir" git update-ref "refs/states/$h" "$COMMIT" 2>/dev/null
  fi

  local ref2
  ref2=$(GIT_DIR="$repo_dir" git rev-parse "refs/states/$h")
  assert_eq "ref unchanged after idempotent store" "$ref1" "$ref2"
  teardown
}

test_hash_dir_permissions_affect_hash() {
  echo "== hash_dir: different permissions produce different hash =="
  setup
  local d1="$TEST_TMPDIR/p1" d2="$TEST_TMPDIR/p2"
  mkdir -p "$d1" "$d2"
  echo "same" > "$d1/file"
  echo "same" > "$d2/file"
  chmod 644 "$d1/file"
  chmod 755 "$d2/file"

  local h1 h2
  h1=$(hash_dir "$d1")
  h2=$(hash_dir "$d2")
  assert_ne "different permissions -> different hash" "$h1" "$h2"
  teardown
}

test_hash_content_addressed() {
  echo "== hash_dir: identical content in different directories produces same hash =="
  setup
  local d1="$TEST_TMPDIR/loc1" d2="$TEST_TMPDIR/loc2"
  mkdir -p "$d1/sub" "$d2/sub"
  echo "hello" > "$d1/a.txt"
  echo "world" > "$d1/sub/b.txt"
  echo "hello" > "$d2/a.txt"
  echo "world" > "$d2/sub/b.txt"

  local h1 h2
  h1=$(hash_dir "$d1")
  h2=$(hash_dir "$d2")
  assert_eq "same content in different paths -> same hash" "$h1" "$h2"
  teardown
}

test_hash_hex_chars_only() {
  echo "== hash_dir: output contains only hex characters =="
  setup
  local d="$TEST_TMPDIR/hex"
  mkdir -p "$d"
  echo "test" > "$d/f"

  local h
  h=$(hash_dir "$d")
  if echo "$h" | grep -qE '^[0-9a-f]{64}$'; then
    PASS=$((PASS + 1))
    echo "  PASS: hash is hex only"
  else
    FAIL=$((FAIL + 1))
    echo "  FAIL: hash is hex only (got: $h)"
  fi
  teardown
}

test_state_parent_references() {
  echo "== state: commits reference previous state as parent =="
  setup
  local work_dir="$TEST_TMPDIR/work"
  local repo_dir="$TEST_TMPDIR/repo.git"
  mkdir -p "$work_dir"
  git init --bare "$repo_dir" >/dev/null 2>&1

  export GIT_AUTHOR_NAME=msh GIT_AUTHOR_EMAIL=msh@localhost
  export GIT_COMMITTER_NAME=msh GIT_COMMITTER_EMAIL=msh@localhost

  # state 1 (no parent)
  echo "v1" > "$work_dir/file.txt"
  local h1
  h1=$(hash_dir "$work_dir")
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git add -A >/dev/null 2>&1
  TREE=$(GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git write-tree 2>/dev/null)
  COMMIT1=$(GIT_DIR="$repo_dir" git commit-tree "$TREE" -m "state $h1" 2>/dev/null)
  GIT_DIR="$repo_dir" git update-ref "refs/states/$h1" "$COMMIT1" 2>/dev/null

  # state 2 with parent
  echo "v2" > "$work_dir/file.txt"
  local h2
  h2=$(hash_dir "$work_dir")
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git add -A >/dev/null 2>&1
  TREE=$(GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git write-tree 2>/dev/null)
  COMMIT2=$(GIT_DIR="$repo_dir" git commit-tree "$TREE" -p "$COMMIT1" -m "state $h2" 2>/dev/null)
  GIT_DIR="$repo_dir" git update-ref "refs/states/$h2" "$COMMIT2" 2>/dev/null

  # verify parent of commit2 is commit1
  local parent
  parent=$(GIT_DIR="$repo_dir" git rev-parse "$COMMIT2^" 2>/dev/null)
  assert_eq "commit2 parent is commit1" "$COMMIT1" "$parent"

  # verify commit1 has no parent
  if ! GIT_DIR="$repo_dir" git rev-parse "$COMMIT1^" >/dev/null 2>&1; then
    PASS=$((PASS + 1)); echo "  PASS: first commit has no parent"
  else
    FAIL=$((FAIL + 1)); echo "  FAIL: first commit has no parent"
  fi
  teardown
}

test_prompt_formatting() {
  echo "== prompt: PS1 is formatted correctly =="
  setup
  # simulate _post's prompt logic (full hash internally, short in prompt)
  local PWD="/home/msh"
  local H="abc123def456abc123def456abc123def456abc123def456abc123def45678"
  local SHORT="${H:0:12}"

  if [[ $PWD == /home/msh* ]]; then
    REL=$(echo "$PWD" | sed 's|^/home/msh|~|')
    [ "$REL" = "~" ] && REL="~/"
  else
    REL="$PWD"
  fi
  local PS1="$SHORT $REL\$ "

  assert_eq "prompt at home" 'abc123def456 ~/$ ' "$PS1"

  # subdirectory
  PWD="/home/msh/projects/foo"
  if [[ $PWD == /home/msh* ]]; then
    REL=$(echo "$PWD" | sed 's|^/home/msh|~|')
    [ "$REL" = "~" ] && REL="~/"
  else
    REL="$PWD"
  fi
  PS1="$SHORT $REL\$ "
  assert_eq "prompt in subdir" 'abc123def456 ~/projects/foo$ ' "$PS1"

  # outside home
  PWD="/tmp/other"
  if [[ $PWD == /home/msh* ]]; then
    REL=$(echo "$PWD" | sed 's|^/home/msh|~|')
    [ "$REL" = "~" ] && REL="~/"
  else
    REL="$PWD"
  fi
  PS1="$SHORT $REL\$ "
  assert_eq "prompt outside home" 'abc123def456 /tmp/other$ ' "$PS1"

  # Note: teardown not needed (no TEST_TMPDIR used) but call for consistency
  teardown
}

test_state_with_file_additions_and_deletions() {
  echo "== state: adding/removing files changes hash and stores correctly =="
  setup
  local work_dir="$TEST_TMPDIR/work"
  local repo_dir="$TEST_TMPDIR/repo.git"
  mkdir -p "$work_dir"
  git init --bare "$repo_dir" >/dev/null 2>&1

  export GIT_AUTHOR_NAME=msh GIT_AUTHOR_EMAIL=msh@localhost
  export GIT_COMMITTER_NAME=msh GIT_COMMITTER_EMAIL=msh@localhost

  # state with one file
  echo "one" > "$work_dir/a.txt"
  local h1
  h1=$(hash_dir "$work_dir")

  # add a second file
  echo "two" > "$work_dir/b.txt"
  local h2
  h2=$(hash_dir "$work_dir")
  assert_ne "adding file changes hash" "$h1" "$h2"

  # store state 2
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git add -A >/dev/null 2>&1
  TREE=$(GIT_DIR="$repo_dir" GIT_WORK_TREE="$work_dir" git write-tree 2>/dev/null)
  COMMIT=$(GIT_DIR="$repo_dir" git commit-tree "$TREE" -m "state $h2" 2>/dev/null)
  GIT_DIR="$repo_dir" git update-ref "refs/states/$h2" "$COMMIT" 2>/dev/null

  # remove a file
  rm "$work_dir/a.txt"
  local h3
  h3=$(hash_dir "$work_dir")
  assert_ne "removing file changes hash" "$h2" "$h3"

  # restore state 2 — should have both files
  local restored="$TEST_TMPDIR/restored"
  mkdir -p "$restored"
  GIT_DIR="$repo_dir" GIT_WORK_TREE="$restored" git checkout "refs/states/$h2" -- .
  assert_true "a.txt present in restored state" [ -f "$restored/a.txt" ]
  assert_true "b.txt present in restored state" [ -f "$restored/b.txt" ]
  teardown
}

# --- run all tests -----------------------------------------------------

echo "msh unit tests"
echo "======================="
echo

test_hash_dir_deterministic
test_hash_dir_length
test_hash_dir_different_content
test_hash_dir_different_filenames
test_hash_dir_ignores_git
test_hash_dir_ignores_msh
test_hash_dir_empty
test_hash_dir_empty_deterministic
test_hash_dir_subdirectories
test_hash_dir_only_files
test_hash_dir_permissions_affect_hash
test_hash_content_addressed
test_hash_hex_chars_only
test_copy_into_basic
test_copy_into_removes_msh
test_copy_into_creates_dst
test_copy_into_preserves_permissions
test_copy_into_does_not_remove_existing_dst_files
test_state_storage_and_retrieval
test_state_not_found
test_multiple_states
test_state_idempotent_store
test_state_with_file_additions_and_deletions
test_state_parent_references
test_prompt_formatting

echo
echo "======================="
echo "Results: $PASS passed, $FAIL failed"
echo

if [[ "$FAIL" -gt 0 ]]; then
  exit 1
fi
