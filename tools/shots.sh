#!/bin/zsh
# Runs tools/shots.swift, the snapshots' layout and order checks, compiled once per version of it.
# Usage: tools/shots.sh layout /tmp/HQ-shots/*-layout.json
#        tools/shots.sh order <one pass> <six passes>
set -euo pipefail
src=${0:A:h}/shots.swift
bin=$HOME/Library/Developer/HQ/shots-$(shasum "$src" | cut -c1-12)
if [[ ! -x $bin ]]; then
  mkdir -p ${bin:h}
  swiftc -O "$src" -o $bin.$$
  mv -f $bin.$$ $bin
fi
exec $bin "$@"
