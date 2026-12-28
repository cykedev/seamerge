# The record of the last full check that passed, for Scripts/check.sh, which
# writes it, and Scripts/release-ready.sh, which then need not repeat the check.
# Source this file from the root of the repository.
#
# The record names the content that was checked, as the hash of its Git tree,
# and the Xcode and macOS it was checked with: another commit with the same
# files is as good, the same commit under another compiler is not. It lies in
# .build and holds one check only, so that deleting .build forgets it.

check_record=.build/check.passed

# Prints the versions of Xcode and macOS that a check depends on.
check_toolchain() {
  local xcode
  xcode=$(xcodebuild -version) || return 1
  echo "${xcode//$'\n'/, }, macOS $(sw_vers -buildVersion)"
}

# Prints the tree of the current commit if the working tree has exactly its
# files. Fails otherwise, and in an export, which has no repository of its own.
checked_tree() {
  local top changes
  top=$(git rev-parse --show-toplevel 2> /dev/null) || return 1
  [ "$top" = "$(pwd -P)" ] || return 1
  changes=$(git status --porcelain) || return 1
  [ -z "$changes" ] || return 1
  git rev-parse 'HEAD^{tree}'
}

# Records that the full check passed for the tree $1.
record_check() {
  local toolchain
  toolchain=$(check_toolchain) || return 1
  mkdir -p "${check_record%/*}"
  printf '%s\n%s\n%s\n' "$1" "$toolchain" "$(date '+%F %H:%M')" > "$check_record"
}

# Forgets the record if it is about the tree $1, whose check has now failed.
forget_check() {
  [ -f "$check_record" ] && [ "$(sed -n 1p "$check_record")" = "$1" ] || return 0
  rm -f "$check_record"
}

# Prints when the full check passed for the tree $1 with the Xcode and macOS of
# now; fails if the record says nothing about that.
check_passed_at() {
  [ -f "$check_record" ] || return 1
  [ "$(sed -n 1p "$check_record")" = "$1" ] || return 1
  [ "$(sed -n 2p "$check_record")" = "$(check_toolchain)" ] || return 1
  sed -n 3p "$check_record"
}
