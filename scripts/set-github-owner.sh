#!/bin/sh
# Fill in your GitHub username everywhere this repository names its own
# address (github.com/OWNER/dawo-fleet). Run once from the repository root:
#   sh scripts/set-github-owner.sh <your-github-username>
set -eu
user="${1:?usage: sh scripts/set-github-owner.sh <github-username>}"
case "$user" in *[!A-Za-z0-9-]*) echo "not a GitHub username: $user" >&2; exit 1;; esac
for f in README.md INSTALL-MACBOOK.md hosts/common.nix infra/README.md infra/cdk/cdk.json infra/site.example.json; do
  [ -f "$f" ] || continue
  sed -i.bak "s#github.com/OWNER/dawo-fleet#github.com/$user/dawo-fleet#g" "$f" && rm -f "$f.bak"
done
echo "Done. Check with: git diff"
