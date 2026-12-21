#!/bin/bash
#
# Creates a Git repository in a prepared state, for trying `git mergetool` and
# `git difftool` by hand and for the tests of GitSupport.
#
# Usage: Scripts/make-test-repo.sh <directory> <scenario>
#
# The directory must not exist or must be empty. Scenarios:
#
#   merge        a merge that stops with a conflict
#   rebase       a rebase of three commits that stops at the second
#   cherry-pick  a cherry-pick that stops with a conflict
#   revert       a revert that stops with a conflict
#   stash        a stash pop that stops with a conflict
#   add-add      a merge of a file that both branches added
#   diff3        a merge that stops with a conflict, its markers written in the
#                diff3 style of Git, with the lines of the base
#   zdiff3       the same merge with its markers in the zdiff3 style, which
#                leaves the line both branches changed alike out of them
#   whitespace   a conflict between lines that differ only in whitespace
#   crlf         a conflict in a file with CRLF line endings
#   utf16        a conflict in a file stored as UTF-16 in the working tree
#   many         a merge with twelve conflicted files, one with a name beyond ASCII
#   big          a merge of a file of 50,000 lines with 40 conflicts
#   merge-move   a merge that stops with a conflict: one branch moves a
#                function, the other changes a line of it at its old place
#   merge-image  a merge that stops with a conflict in a PNG image, to which
#                each branch added something else
#   diff         three files changed in the working tree
#   diff-commits two commits to compare: git difftool HEAD~1 HEAD
#   diff-new     a file added and a file deleted in the working tree
#   diff-many    a commit of 40 files in ten folders, among them 2 added and 2
#                deleted: git difftool HEAD~1 HEAD
#   diff-move    a commit that moves a function and moves another with one of
#                its lines changed: git difftool HEAD~1 HEAD
#   diff-rename  a commit that moves a file with one line changed, moves one
#                unchanged, renames one in its folder and moves two files of
#                the same bytes: git difftool --dir-diff HEAD~1 HEAD; and a
#                rename in the index: git difftool --cached
#
# Neither the Git configuration of the user nor that of the system is read, so
# every run creates the same commits. The repository gets a configuration of
# its own with a name and an address for further commits.

set -euo pipefail

scenarios=(merge rebase cherry-pick revert stash add-add diff3 zdiff3 whitespace crlf utf16 many
  big merge-move merge-image diff diff-commits diff-new diff-many diff-move diff-rename)

usage() {
  echo "usage: Scripts/make-test-repo.sh <directory> <scenario>" >&2
  echo "scenarios: ${scenarios[*]}" >&2
  exit 2
}

[ $# -eq 2 ] || usage
directory=$1
scenario=$2
known=false
for name in "${scenarios[@]}"; do
  [ "$name" = "$scenario" ] && known=true
done
$known || usage

if [ -e "$directory" ] && [ -n "$(ls -A -- "$directory")" ]; then
  echo "make-test-repo: $directory is not empty" >&2
  exit 1
fi

# Variables such as GIT_DIR, set when this runs inside a Git hook, would point
# every command at another repository.
while IFS= read -r name; do
  unset "$name"
done < <(compgen -e | grep '^GIT_' || true)

export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME="Ada Example" GIT_AUTHOR_EMAIL=ada@example.com
export GIT_COMMITTER_NAME="Ada Example" GIT_COMMITTER_EMAIL=ada@example.com
# Commits that Git writes itself, in a rebase or a stash, get this date as well.
export GIT_AUTHOR_DATE=2026-01-01T13:00:00+0000 GIT_COMMITTER_DATE=2026-01-01T13:00:00+0000

mkdir -p -- "$directory"
cd -- "$directory"
git init --quiet --initial-branch=main
git config user.name "Ada Example"
git config user.email ada@example.com

commit_count=0

# Commits everything in the working tree. Each commit is a minute after the
# previous one, so that the hashes are the same on every run.
commit() {
  commit_count=$((commit_count + 1))
  local date
  date=$(printf '2026-01-01T12:%02d:00+0000' "$commit_count")
  git add --all
  GIT_AUTHOR_DATE=$date GIT_COMMITTER_DATE=$date git commit --quiet --message "$1"
}

# Writes the lines "line 1" to "line <count>" into a file, or to the standard
# output when the file is "-".
write_lines() {
  if [ "$1" = - ]; then
    awk -v count="$2" 'BEGIN { for (i = 1; i <= count; i++) print "line " i }'
  else
    write_lines - "$2" > "$1"
  fi
}

# Replaces line <number> of a file with the given text. A file in UTF-16 stays
# in UTF-16.
replace_line() {
  if [ "$(head -c 2 "$1" | od -An -tx1 | tr -d ' ')" = fffe ]; then
    tail -c +3 "$1" | iconv -f UTF-16LE -t UTF-8 | replace_line_in_stream "$2" "$3" |
      to_utf16 "$1.new"
  else
    replace_line_in_stream "$2" "$3" < "$1" > "$1.new"
  fi
  mv "$1.new" "$1"
}

replace_line_in_stream() {
  awk -v number="$1" -v text="$2" 'NR == number { print text; next } { print }'
}

# Writes the standard input into a file in UTF-16 little endian with a byte
# order mark.
to_utf16() {
  { printf '\xff\xfe'; iconv -f UTF-8 -t UTF-16LE; } > "$1"
}

# Runs a Git command that is expected to stop with a conflict, and fails unless
# it did.
expect_conflict() {
  if "$@" > /dev/null 2>&1; then
    echo "make-test-repo: '$*' did not stop with a conflict" >&2
    exit 1
  fi
  if [ -z "$(git diff --name-only --diff-filter=U)" ]; then
    echo "make-test-repo: '$*' failed without a conflict" >&2
    exit 1
  fi
}

# Changes line 5 of each file differently on a branch named feature and on
# main, then merges feature into main.
merge_conflicting_lines() {
  local file
  for file in "$@"; do write_lines "$file" 10; done
  commit "Add ${*}"
  git switch --quiet --create feature
  for file in "$@"; do replace_line "$file" 5 "line 5 from feature"; done
  commit "Change line 5 on feature"
  git switch --quiet main
  for file in "$@"; do replace_line "$file" 5 "line 5 from main"; done
  commit "Change line 5 on main"
  expect_conflict git merge feature
}

# Writes functions on rectangles, in the given order and a blank line apart,
# into a file. Each has enough letters and digits to count as a move. The names
# area-rounded and describe-times stand for area and describe with the line
# that returns changed.
write_functions() {
  local file=$1 name separator=''
  shift
  for name in "$@"; do
    printf '%s' "$separator"
    separator=$'\n'
    case $name in
      area | area-rounded)
        printf 'func area(of rectangle: Rectangle) -> Double {\n'
        printf '  let product = rectangle.width * rectangle.height\n'
        if [ "$name" = area ]; then
          printf '  return product\n'
        else
          printf '  return product.rounded()\n'
        fi
        ;;
      perimeter)
        printf 'func perimeter(of rectangle: Rectangle) -> Double {\n'
        printf '  let sum = rectangle.width + rectangle.height\n'
        printf '  return 2 * sum\n'
        ;;
      diagonal)
        printf 'func diagonal(of rectangle: Rectangle) -> Double {\n'
        printf '  let squares = rectangle.width * rectangle.width\n'
        printf '    + rectangle.height * rectangle.height\n'
        printf '  return squares.squareRoot()\n'
        ;;
      describe | describe-times)
        printf 'func describe(_ rectangle: Rectangle) -> String {\n'
        printf '  let width = String(rectangle.width)\n'
        printf '  let height = String(rectangle.height)\n'
        if [ "$name" = describe ]; then
          printf '  return width + " by " + height\n'
        else
          printf '  return width + " times " + height\n'
        fi
        ;;
      scale)
        printf 'func scale(_ rectangle: Rectangle, by factor: Double) -> Rectangle {\n'
        printf '  let width = rectangle.width * factor\n'
        printf '  return Rectangle(width: width, height: rectangle.height * factor)\n'
        ;;
      center)
        printf 'func center(of rectangle: Rectangle) -> Point {\n'
        printf '  Point(x: rectangle.width / 2, y: rectangle.height / 2)\n'
        ;;
    esac
    printf '}\n'
  done > "$file"
}

# Writes a 64 × 64 icon as a PNG: a blue square with a white cross; "dot" adds a red dot at the
# top right, "bar" a yellow bar at the bottom.
write_icon() {
  local file=$1 variant=$2
  LC_ALL=C awk -v variant="$variant" '
    function le(value, bytes,   i) {
      for (i = 0; i < bytes; i++) { printf "%c", value % 256; value = int(value / 256) }
    }
    BEGIN {
      size = 64
      printf "BM"; le(54 + size * size * 3, 4); le(0, 4); le(54, 4)
      le(40, 4); le(size, 4); le(size, 4); le(1, 2); le(24, 2); le(0, 4)
      le(size * size * 3, 4); le(2835, 4); le(2835, 4); le(0, 4); le(0, 4)
      for (row = 0; row < size; row++) {
        y = size - 1 - row
        for (x = 0; x < size; x++) {
          r = 255; g = 255; b = 255
          if (x >= 4 && x < 60 && y >= 4 && y < 60) { r = 40; g = 90; b = 210 }
          if ((x >= 28 && x < 36 && y >= 14 && y < 50) || (y >= 28 && y < 36 && x >= 14 && x < 50)) {
            r = 240; g = 240; b = 250
          }
          if (variant == "dot" && (x - 47) ^ 2 + (y - 16) ^ 2 <= 49) { r = 230; g = 64; b = 50 }
          if (variant == "bar" && y >= 51 && y < 56 && x >= 12 && x < 52) { r = 250; g = 200; b = 50 }
          printf "%c%c%c", b, g, r
        }
      }
    }' > "$file.bmp"
  sips -s format png "$file.bmp" --out "$file" > /dev/null
  rm "$file.bmp"
}

case $scenario in
  merge)
    merge_conflicting_lines story.txt
    ;;

  rebase)
    write_lines notes.txt 10
    commit "Add notes"
    git switch --quiet --create feature
    replace_line notes.txt 2 "line 2 from feature"
    commit "Change line 2"
    replace_line notes.txt 5 "line 5 from feature"
    commit "Change line 5"
    replace_line notes.txt 8 "line 8 from feature"
    commit "Change line 8"
    git switch --quiet main
    replace_line notes.txt 5 "line 5 from main"
    commit "Change line 5 on main"
    git switch --quiet feature
    expect_conflict git rebase main
    ;;

  cherry-pick)
    write_lines story.txt 10
    commit "Add story"
    git switch --quiet --create feature
    replace_line story.txt 5 "line 5 from feature"
    commit "Change line 5 on feature"
    git switch --quiet main
    replace_line story.txt 5 "line 5 from main"
    commit "Change line 5 on main"
    expect_conflict git cherry-pick feature
    ;;

  revert)
    write_lines story.txt 10
    commit "Add story"
    replace_line story.txt 5 "line 5, first version"
    commit "Change line 5"
    replace_line story.txt 5 "line 5, second version"
    commit "Change line 5 again"
    expect_conflict git revert --no-edit HEAD~1
    ;;

  stash)
    write_lines story.txt 10
    commit "Add story"
    replace_line story.txt 5 "line 5 from the stash"
    git stash push --quiet
    replace_line story.txt 5 "line 5 from main"
    commit "Change line 5 on main"
    expect_conflict git stash pop
    ;;

  add-add)
    write_lines readme.txt 3
    commit "Add readme"
    git switch --quiet --create feature
    printf 'Added on feature\nwith two lines\n' > added.txt
    commit "Add a file on feature"
    git switch --quiet main
    printf 'Added on main\nwith other lines\n' > added.txt
    commit "Add a file on main"
    expect_conflict git merge feature
    ;;

  diff3 | zdiff3)
    git config merge.conflictStyle "$scenario"
    write_lines story.txt 10
    commit "Add story"
    git switch --quiet --create feature
    replace_line story.txt 4 "line 4, changed alike"
    replace_line story.txt 5 "line 5 from feature"
    commit "Change lines 4 and 5 on feature"
    git switch --quiet main
    replace_line story.txt 4 "line 4, changed alike"
    replace_line story.txt 5 "line 5 from main"
    commit "Change lines 4 and 5 on main"
    expect_conflict git merge feature
    ;;

  whitespace)
    printf 'func run() {\n    let a = 1\n    let b = 2\n    return a + b\n}\n' > code.txt
    commit "Add code"
    git switch --quiet --create feature
    printf 'func run() {\n\tlet a = 1\n\tlet b = 2\n    return a + b\n}\n' > code.txt
    commit "Indent with tabs"
    git switch --quiet main
    printf 'func run() {\n  let a = 1  \n  let b = 2\n    return a + b\n}\n' > code.txt
    commit "Indent with two spaces"
    expect_conflict git merge feature
    ;;

  crlf)
    printf '* -text\n' > .gitattributes
    write_lines story.txt 10
    sed -i '' $'s/$/\r/' story.txt
    commit "Add a story with CRLF line endings"
    git switch --quiet --create feature
    replace_line story.txt 5 $'line 5 from feature\r'
    commit "Change line 5 on feature"
    git switch --quiet main
    replace_line story.txt 5 $'line 5 from main\r'
    commit "Change line 5 on main"
    expect_conflict git merge feature
    ;;

  utf16)
    # Git keeps the file as UTF-8 and converts it to UTF-16 with a byte order
    # mark in the working tree, so that it merges the lines as text.
    printf '*.txt text working-tree-encoding=UTF-16LE-BOM eol=lf\n' > .gitattributes
    write_lines - 10 | to_utf16 greeting.txt
    commit "Add a greeting in UTF-16"
    git switch --quiet --create feature
    replace_line greeting.txt 5 "Grüße from feature"
    commit "Change line 5 on feature"
    git switch --quiet main
    replace_line greeting.txt 5 "Grüße from main"
    commit "Change line 5 on main"
    expect_conflict git merge feature
    ;;

  many)
    files=()
    for number in $(seq -w 1 11); do files+=("file-$number.txt"); done
    # A name beyond ASCII, which the file system and Git may normalize differently.
    files+=("Grüße.txt")
    merge_conflicting_lines "${files[@]}"
    ;;

  big)
    write_lines big.txt 50000
    commit "Add a big file"
    git switch --quiet --create feature
    awk 'NR % 1250 == 0 { print $0 " from feature"; next } { print }' big.txt > big.new
    mv big.new big.txt
    commit "Change every 1250th line on feature"
    git switch --quiet main
    awk 'NR % 1250 == 0 { print $0 " from main"; next } { print }' big.txt > big.new
    mv big.new big.txt
    commit "Change every 1250th line on main"
    expect_conflict git merge feature
    ;;

  merge-move)
    write_functions shapes.swift area perimeter diagonal describe
    commit "Add shapes"
    git switch --quiet --create feature
    write_functions shapes.swift perimeter diagonal area describe
    commit "Move area below diagonal on feature"
    git switch --quiet main
    write_functions shapes.swift area-rounded perimeter diagonal describe
    commit "Round the area on main"
    expect_conflict git merge feature
    ;;

  merge-image)
    write_icon logo.png plain
    commit "Add a logo"
    git switch --quiet --create feature
    write_icon logo.png dot
    commit "Add a dot to the logo on feature"
    git switch --quiet main
    write_icon logo.png bar
    commit "Add a bar to the logo on main"
    expect_conflict git merge feature
    ;;

  diff)
    for file in one.txt two.txt three.txt; do write_lines "$file" 10; done
    commit "Add three files"
    replace_line one.txt 2 "line 2, changed"
    replace_line two.txt 5 "line 5, changed"
    replace_line three.txt 9 "line 9, changed"
    ;;

  diff-commits)
    write_lines story.txt 10
    write_lines notes.txt 10
    commit "Add story and notes"
    replace_line story.txt 3 "line 3, changed"
    replace_line notes.txt 7 "line 7, changed"
    commit "Change story and notes"
    ;;

  diff-many)
    for number in $(seq 1 38); do
      mkdir -p "module$((number % 10))"
      write_lines "module$((number % 10))/file$number.txt" 20
    done
    commit "Add 38 files"
    for number in $(seq 1 36); do
      replace_line "module$((number % 10))/file$number.txt" $((number % 20 + 1)) "changed"
    done
    rm module7/file37.txt module8/file38.txt
    write_lines module1/added1.txt 5
    write_lines module2/added2.txt 5
    commit "Change 36 files, add two and delete two"
    ;;

  diff-move)
    write_functions shapes.swift area perimeter diagonal describe scale center
    commit "Add shapes"
    write_functions shapes.swift perimeter diagonal area scale center describe-times
    commit "Move area and describe, and change the word in describe"
    ;;

  diff-rename)
    mkdir -p Sources/Orders docs twins
    write_lines Sources/Orders/OrderService.swift 20
    write_lines pure.txt 8
    write_lines docs/old-name.md 12
    write_lines README.md 6
    write_lines notes.txt 4
    printf 'the same bytes\n' > twins/first.txt
    printf 'the same bytes\n' > twins/second.txt
    commit "Add files to move"
    mkdir -p Sources/Checkout/Orders sub pair
    git mv Sources/Orders/OrderService.swift Sources/Checkout/Orders/OrderService.swift
    replace_line Sources/Checkout/Orders/OrderService.swift 7 "changed"
    git mv pure.txt sub/pure.txt
    git mv docs/old-name.md docs/new-name.md
    git mv twins/first.txt pair/first.txt
    git mv twins/second.txt pair/second.txt
    replace_line README.md 2 "changed"
    commit "Move and rename files"
    mkdir -p notes
    git mv notes.txt notes/renamed.txt
    ;;

  diff-new)
    write_lines kept.txt 10
    write_lines removed.txt 10
    commit "Add two files"
    rm removed.txt
    write_lines added.txt 5
    git add --intent-to-add added.txt
    ;;
esac
