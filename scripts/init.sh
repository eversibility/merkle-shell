set +e

_hash() {
(
  cd /home/msh || exit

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

_post() {
  H=$(_hash)

  if ! GIT_DIR=/msh-repo git rev-parse --verify "refs/states/$H" >/dev/null 2>&1; then
    GIT_DIR=/msh-repo GIT_WORK_TREE=/home/msh git add -A >/dev/null 2>&1
    TREE=$(GIT_DIR=/msh-repo GIT_WORK_TREE=/home/msh git write-tree 2>/dev/null)
    COMMIT=$(GIT_DIR=/msh-repo git commit-tree "$TREE" -m "state $H" 2>/dev/null)
    GIT_DIR=/msh-repo git update-ref "refs/states/$H" "$COMMIT" 2>/dev/null
  fi

  if [[ $PWD == /home/msh* ]]; then
    REL=$(echo "$PWD" | sed 's|^/home/msh|~|')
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
export PATH=/msh-bin:/bin:$PATH
export GIT_AUTHOR_NAME=msh
export GIT_AUTHOR_EMAIL=msh@localhost
export GIT_COMMITTER_NAME=msh
export GIT_COMMITTER_EMAIL=msh@localhost
PROMPT_COMMAND=_post
