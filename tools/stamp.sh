#!/bin/zsh
# The release gate's stamp: what tools/check.sh --release checked, so ./build.sh installs only a tree that passed.
# Usage: tools/stamp.sh hash          print the tree's hash (check.sh takes it before its build)
#        tools/stamp.sh write <hash>  after a green check.sh --release (it calls this with the hash it took)
#        tools/stamp.sh verify        exit 0 when the stamp matches the tree as it is now
set -u
here=${0:A:h:h}
# STAMP_FILE: another stamp, for a proof by hand that leaves the real one alone.
stamp=${STAMP_FILE:-$HOME/Library/Developer/HQ/release-stamp}
cd $here
# Everything that goes into the app: its code, resources and plugin, hashed in one shasum.
files=(${(0)"$(git ls-files -z -co --exclude-standard -- Sources HQKit/Sources HQKit/Package.swift Package.swift Info.plist.in Resources Vendor plugin .claude-plugin Icon build.sh)"})
present=()
for file in ${(o)files}; do [[ -f $file ]] && present+=($file); done
hash=$(shasum -a 256 -- $present | shasum -a 256 | cut -d' ' -f1)
case ${1:-verify} in
  hash) print $hash ;;
  write)
    [[ -n ${2:-} ]] || { echo "usage: tools/stamp.sh write <hash>: the hash taken before the build"; exit 1 }
    print "$2 $(date '+%Y-%m-%d %H:%M')" >| $stamp ;;
  verify)
    [[ -f $stamp ]] || { echo "no release stamp: run tools/check.sh --release"; exit 1 }
    read -r stamped when < $stamp
    [[ $stamped == $hash ]] || { echo "the release stamp ($when) is for another tree: run tools/check.sh --release"; exit 1 } ;;
esac
