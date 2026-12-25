#!/usr/bin/env bash
set -euo pipefail
for file in ForeverPaulraphDE/*.lua; do
    luac5.1 -p "$file"
done
while IFS= read -r file; do
    test -f "ForeverPaulraphDE/$file"
done < <(tr -d '\r' < ForeverPaulraphDE/ForeverPaulraphDE.toc | grep '\.lua$')
lua5.1 tests/run.lua
