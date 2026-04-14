set +e

_hash() {
(
  cd "$MSH_WORK_DIR" || exit

  find . \
    -mindepth 1 \
    -not -path "./.git/*" \
    -not -path "./.msh/*" \
    -type f -print0 \
  | sort -z \
  | xargs -0 -I{} sh -c '
      if stat -c "%a" "$1" >/dev/null 2>&1; then
        printf "%s " "$(stat -c "%a" "$1")"
      else
        printf "%s " "$(stat -f "%Lp" "$1")"
      fi
      if command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$1"
      else
        shasum -a 256 "$1"
      fi
    ' _ {} \
  2>/dev/null \
  | if command -v sha256sum >/dev/null 2>&1; then sha256sum; else shasum -a 256; fi \
  | cut -c1-64
)
}

_post() {
  H=$(_hash)

  if ! GIT_DIR="$MSH_REPO_DIR" git rev-parse --verify "refs/states/$H" >/dev/null 2>&1; then
    local PARENT_ARGS=()
    if [ -n "${_MSH_PREV_REF:-}" ]; then
      PARENT_ARGS=(-p "$_MSH_PREV_REF")
    fi
    GIT_DIR="$MSH_REPO_DIR" GIT_WORK_TREE="$MSH_WORK_DIR" git add -A >/dev/null 2>&1
    TREE=$(GIT_DIR="$MSH_REPO_DIR" GIT_WORK_TREE="$MSH_WORK_DIR" git write-tree 2>/dev/null)
    COMMIT=$(GIT_DIR="$MSH_REPO_DIR" git commit-tree "$TREE" "${PARENT_ARGS[@]}" -m "state $H" 2>/dev/null)
    GIT_DIR="$MSH_REPO_DIR" git update-ref "refs/states/$H" "$COMMIT" 2>/dev/null
    _MSH_PREV_REF="$COMMIT"
  else
    _MSH_PREV_REF=$(GIT_DIR="$MSH_REPO_DIR" git rev-parse "refs/states/$H" 2>/dev/null)
  fi

  if [[ $PWD == "$MSH_WORK_DIR"* ]]; then
    REL=$(echo "$PWD" | sed "s|^${MSH_WORK_DIR}|~|")
    [ "$REL" = "~" ] && REL="~/"
  else
    REL="$PWD"
  fi

  local SHORT="${H:0:12}"
  PS1="$SHORT $REL\$ "
}

export HISTFILE=/dev/null
export HISTSIZE=0
export HISTFILESIZE=0
export GIT_AUTHOR_NAME=msh
export GIT_AUTHOR_EMAIL=msh@localhost
export GIT_COMMITTER_NAME=msh
export GIT_COMMITTER_EMAIL=msh@localhost
PROMPT_COMMAND=_post
