#!/bin/sh
set -eu

repo=https://github.com/alesha-pro/llm.asm
rev=80a76a9ee98e80dba5aaa426b2b756d37f1a7ec5
dest=${1:-third_party/llm.asm/upstream}

if [ ! -d "$dest/.git" ]; then
    mkdir -p "$(dirname "$dest")"
    git clone --no-checkout "$repo" "$dest"
fi

git -C "$dest" fetch --depth 1 origin "$rev"
git -C "$dest" checkout --detach "$rev"

echo "llm.asm pinned at $(git -C "$dest" rev-parse HEAD)"
