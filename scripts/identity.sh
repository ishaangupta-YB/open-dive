#!/bin/bash
# identity.sh: every commit from this clone is the user's. Run once per clone.
# A session's container may sign as somebody else, so signing goes off; a hook takes out lines that tools add.
cd "$(dirname "$0")/.." || exit 2
git config user.name ishaangupta-YB
git config user.email 52467684+ishaangupta-YB@users.noreply.github.com
git config commit.gpgsign false
git config core.hooksPath scripts/hooks
echo "commits as $(git config user.name) <$(git config user.email)>"
