#!/bin/sh
# Makes the branch `all-patches` anew: `patch-notes` and every `patch/` branch, merged in turn.
#
# Run it in a clean checkout. Branches are taken from the remote `origin`. It stops at a conflict.
# Nothing is pushed:  git push --force-with-lease origin all-patches
# The push starts the tests on GitHub. With SKIP_TESTS=1 it does not, for a change to the notes only.
set -eu
cd "$(git rev-parse --show-toplevel)"
[ -z "$(git status --porcelain --untracked-files=no)" ] || { echo "The checkout has changes"; exit 1; }
git fetch origin '+refs/heads/*:refs/remotes/origin/*'
git checkout --no-track -B all-patches origin/patch-notes
for b in $(git for-each-ref --format='%(refname:short)' 'refs/remotes/origin/patch/'); do
  git merge --no-ff --no-edit -m "Merge ${b#origin/}" "$b"
done
if [ -n "${SKIP_TESTS:-}" ]; then git commit -q --amend -m "Merge all patches [skip ci]"; fi
git log --oneline --first-parent origin/patch-notes..all-patches
