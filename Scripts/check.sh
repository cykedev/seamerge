#!/bin/bash
#
# Checks the repository: the format of every Swift file and string catalog,
# then build and tests of each package under Packages/, a second run of the
# tests of the engine and the core modules under the sanitizers, and build and
# tests of the Xcode project under App/.
#
# Usage: Scripts/check.sh [--quick]
#
#   --quick  Check format and build only; skip the tests and the sanitizers.
#
# Prints one line per step and the errors of failed steps. The full output of
# every step is in .build/check.log. Exits with 0 when every step passed and
# with 1 otherwise. A full check of a commit without other changes is recorded
# when it passes, and Scripts/release-ready.sh does not repeat it.
#
# Checks take turns: one in a checkout holds it until it ends, and the steps
# that run tests on one machine wait for each other. A check that has to wait
# says so in a line of its own.

set -u

usage() {
  echo "usage: Scripts/check.sh [--quick]" >&2
  exit 2
}

quick=false
case $# in
  0) ;;
  1) [ "$1" = --quick ] && quick=true || usage ;;
  *) usage ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 1

log_dir=.build
log=$log_dir/check.log
mkdir -p "$log_dir"

# Two checks take turns through two locks, which flock(2) holds on a descriptor
# of this shell, so that they are let go however the check ends. A check holds
# its checkout from the first build to the last test, so that a second check
# there does not build anew under the tests of the first; --quick holds it as
# well, for its build. Each step that runs tests also holds the machine, since
# the find pasteboard is shared by the whole system and the tests of a second
# check would slow those of the first past their time limits. The checkout is
# always taken first and the machine only for one step at a time, so that two
# checks never wait for each other. The commands of the steps do not inherit
# the descriptors, so that nothing they leave running holds a lock.
checkout_lock=$log_dir/check.lock
machine_lock=${TMPDIR:-/tmp}/seamerge-check.lock

# Takes the lock on the file open as descriptor $1, waiting for the check that
# holds it, if any; $2 says where that check runs.
take_lock() {
  lockf -s -t 0 "$1" && return 0
  echo "waiting for another check $2"
  lockf -s "$1"
}

exec 8>> "$checkout_lock" || exit 1
take_lock 8 "in this checkout" || exit 1

# The commit this check is about, if the working tree has no other changes.
. Scripts/Support/check-record.sh
tree=""
$quick || tree=$(checked_tree) || tree=""

# Each run writes into a directory of its own and replaces the log only when it
# ends, so that two runs at the same time neither delete nor mix their files.
work=$(mktemp -d "$log_dir/check.XXXXXX") || exit 1
trap 'mv -f "$work/check.log" "$log"; rm -rf "$work"' EXIT
run_log=$work/check.log
step_log=$work/step.log
raw_log=$work/raw.log
: > "$run_log"

failed=0
total=0
max_error_lines=20

# Compiler and linter diagnostics, SwiftPM errors, failed Swift tests and the
# findings of the sanitizers. Left out: the compiler's summary of a failed
# command, which repeats the diagnostics above it, and the warnings of the
# vendored Perforce code, which a build from scratch always prints and which
# are accepted. Errors there are still shown.
diagnostic_pattern='^[^[:space:]].*:[0-9]+:[0-9]+: (error|warning):|^error: '
diagnostic_pattern+='|recorded an issue (with [0-9]+ arguments? .*)?at '
diagnostic_pattern+='|^==[0-9]+==ERROR: [A-Za-z]+Sanitizer: |: runtime error: |^SUMMARY: [A-Za-z]+Sanitizer: '
noise_pattern='failed with a nonzero exit code|^error: Build failed|/Vendor/.*: warning:'

# What Swift Testing starts each line below an issue with: the comment of the
# expectation, with the numbers that say how far it was missed.
detail_mark='􀄵'

# Runs one step, records its output in the log and prints its outcome. The
# remaining arguments are the command; it runs from the repository root. A step
# whose log has a warning of the Swift compiler fails. With --tests first, the
# step runs tests and passes only if every test run it started ended with a
# summary that counts at least one test: a run that ends early can still exit
# with 0. With --tests or --alone first, the step holds the machine.
run_step() {
  local runs_tests=false alone=false
  case $1 in
    --tests) runs_tests=true alone=true ;;
    --alone) alone=true ;;
  esac
  $alone && shift
  local name=$1 status=0 missing="" warnings="" started
  shift
  total=$((total + 1))
  if $alone; then
    exec 9>> "$machine_lock" && take_lock 9 "on this machine" || status=$?
  fi
  started=$(date +%T)
  if [ "$status" -eq 0 ]; then
    "$@" > "$raw_log" 2>&1 8>&- 9>&- || status=$?
  else
    echo "could not take the lock $machine_lock" > "$raw_log"
  fi
  $alone && exec 9>&-
  strip_escapes < "$raw_log" > "$step_log"
  printf '\n==> %s (%s to %s)\n$ %s\n' "$name" "$started" "$(date +%T)" "$*" >> "$run_log"
  cat "$step_log" >> "$run_log"
  if [ "$status" -eq 0 ] && $runs_tests; then
    missing=$(missing_test_summary)
  fi
  if [ "$status" -eq 0 ] && [ -z "$missing" ]; then
    warnings=$(compiler_warnings)
  fi
  if [ "$status" -eq 0 ] && [ -z "$missing" ] && [ -z "$warnings" ]; then
    printf '%-34s ok%s\n' "$name" "$(test_summary)"
    return 0
  fi
  failed=$((failed + 1))
  printf '%-34s failed\n' "$name"
  if [ -n "$missing" ]; then
    echo "  $missing" | tee -a "$run_log"
  else
    print_errors
  fi
  return 1
}

# The warnings of the Swift compiler in the log of the step. Warnings in Swift
# code fail the build, yet the compiler keeps a few of them as warnings: those
# it lowers from errors itself, such as a closure that is not Sendable passed on
# to a framework that expects one. It prints them only when it compiles the
# file, so the run that compiles the file fails, and a later run with nothing to
# compile does not.
compiler_warnings() {
  grep -E '^[^[:space:]].*\.swift:[0-9]+:[0-9]+: warning:' "$step_log"
}

# Removes the colour and hyperlink escapes the compiler writes even into files.
strip_escapes() {
  LC_ALL=C sed -E $'s/\x1b\\[[0-9;]*m//g; s/\x1b\\]8;;[^\x1b]*\x1b\\\\//g'
}

skip_step() {
  total=$((total + 1))
  printf '%-34s skipped (%s)\n' "$1" "$2"
}

# The number of tests Swift Testing ran, summed over the test targets, if the
# step ran tests.
test_summary() {
  awk '/Test run with [0-9]+ tests? / {
      for (i = 1; i < NF; i++) if ($i == "with") { sum += $(i + 1); found = 1 }
    }
    END { if (found) printf " (%d tests)", sum }' "$step_log"
}

# Says what is missing from the summaries of Swift Testing in the log of a step
# that ran tests, or nothing if every run that started ended with one and they
# count at least one test.
missing_test_summary() {
  awk '/Test run started\./ { started++ }
    /Test run with [0-9]+ tests? / {
      ended++
      for (i = 1; i < NF; i++) if ($i == "with") sum += $(i + 1)
    }
    END {
      if (ended == 0) print "The log has no summary of a test run."
      else if (started > ended) printf "%d of %d test runs ended without a summary.\n", started - ended, started
      else if (sum == 0) print "The test runs counted no tests."
    }' "$step_log"
}

# Prints the diagnostics of the failed step, each once and with the details of
# a failed test below it, without paths into the repository; the log has the
# rest.
print_errors() {
  local errors count
  errors=$(diagnostic=$diagnostic_pattern noise=$noise_pattern detail=$detail_mark awk '
    index($0, ENVIRON["detail"]) == 1 { if (in_issue) print; next }
    { in_issue = 0 }
    $0 !~ ENVIRON["diagnostic"] || $0 ~ ENVIRON["noise"] || seen[$0]++ { next }
    { print; in_issue = / recorded an issue / }' "$step_log" | sed "s|$root/||g")
  if [ -z "$errors" ]; then
    errors=$(tail -n 5 "$step_log")
  fi
  count=$(printf '%s\n' "$errors" | wc -l | tr -d ' ')
  printf '%s\n' "$errors" | head -n "$max_error_lines" | sed 's/^/  /'
  if [ "$count" -gt "$max_error_lines" ]; then
    echo "  ... $((count - max_error_lines)) more in $log"
  fi
}

# Every Swift file Git tracks or would track, so that build products and
# ignored files are never linted.
lint_format() {
  local files=() file
  while IFS= read -r -d '' file; do
    [ -f "$file" ] && files+=("$file")
  done < <(git ls-files -z --cached --others --exclude-standard -- '*.swift')
  [ ${#files[@]} -eq 0 ] && return 0
  swift format lint --strict --parallel -- "${files[@]}"
}

# Starts a copy of the built app as a person does and passes if it listens for
# the helper within 30 seconds and still runs 3 seconds later, so that a crash
# at launch, such as a framework dyld refuses or a failure building the welcome
# window, fails the check. A busy machine may take long to launch a copy that
# the system has not seen before, so the time counts from when it listens. The
# copy has a bundle identifier of its own and no services, so that it touches
# neither the settings nor the Services menu of an installed Seamerge, and it
# is unregistered and its settings removed afterwards.
#
# Nobody at the screen notices the copy: as an agent app it has no Dock icon,
# and it is launched hidden and in the background, so it neither comes to the
# front nor shows its window. It listens on a socket in its own folder, which
# every run makes anew, so that it leaves the socket of a running Seamerge and
# of another check alone; the path takes 93 of the 104 bytes a socket path may
# have.
launch_app() {
  local built=$1 identifier=app.eiden.seamerge.check folder copy pid
  local launched=false alive=false listens=false
  [ -d "$built" ] || { echo "no app at $built"; return 1; }
  # The resolved path, as the process of the copy has it, finds the process.
  folder=$(mktemp -d "${TMPDIR:-/tmp}/seamerge-launch.XXXXXX") || return 1
  folder=$(realpath "$folder") || return 1
  copy=$folder/Seamerge.app
  if ditto "$built" "$copy" &&
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $identifier" \
      -c "Delete :NSServices" -c "Add :LSUIElement bool true" "$copy/Contents/Info.plist" &&
    codesign --force --deep --sign - --preserve-metadata=entitlements "$copy" &&
    open -g -j -n "$copy" --args -SessionSocketDirectory "$folder" \
      -SUEnableAutomaticChecks NO -SUHasLaunchedBefore YES; then
    launched=true
    for _ in {1..300}; do
      [ -S "$folder/seamerge.sock" ] && listens=true && break
      sleep 0.1
    done
    $listens && sleep 3
    pid=$(pgrep -f "^$copy/Contents/MacOS/Seamerge")
    [ -n "$pid" ] && alive=true
    if $alive; then
      kill "$pid"
      for _ in {1..20}; do
        kill -0 "$pid" 2> /dev/null || break
        sleep 0.1
      done
    fi
  else
    echo "the copy of the app could not be prepared or launched"
  fi
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -u "$copy" 2> /dev/null
  defaults delete "$identifier" 2> /dev/null
  rm -f "$HOME/Library/Preferences/$identifier.plist"
  rm -rf "$folder"
  $launched || return 1
  $listens || { echo "Seamerge did not listen on a socket in $folder within 30 seconds"; return 1; }
  $alive || { echo "Seamerge quit within 3 seconds of listening"; return 1; }
}

# Runs tests of a package once more, built with sanitizers into a folder of
# their own so that the build above stays as it is. With --part and a name
# first, the step is named after that part of the tests. The next argument is
# address, for the address sanitizer together with the one for undefined
# behaviour, which looks at the C and C++ code of the engine, or thread, for
# the thread sanitizer, which cannot be combined with the address sanitizer.
# Undefined behaviour stops the run, as the other two do on their own.
run_sanitized() {
  local part=""
  if [ "$1" = --part ]; then
    part=" $2"
    shift 2
  fi
  local kind=$1 name=$2 sanitizers
  shift 2
  case $kind in
    address) sanitizers=(--sanitize=address --sanitize=undefined) ;;
    thread) sanitizers=(--sanitize=thread) ;;
  esac
  run_step --tests "sanitize $name $kind$part" env UBSAN_OPTIONS=halt_on_error=1:print_stacktrace=1 \
    swift test --package-path "Packages/$name" --scratch-path "$log_dir/sanitize/$kind/$name" \
    "${sanitizers[@]}" "$@"
}

# The sanitizers look at the code that handles memory by hand or works across
# threads: the engine with its bridge to C++, the modules of text, syntax and
# model with their unsafe buffers, the comparison of bytes, which has such
# buffers and works off the main actor, the search of the panes, which works off
# the main actor, the comparison of folders, which reads and watches them off the
# main actor, the storage of sessions, which writes and watches files off the
# main actor, the modules that run processes and talk over sockets, and the
# service of the sessions, which answers the command across threads while its
# windows open and close; its tests show windows and run one at a time. Of the
# windows themselves, only what works off the main actor is looked at: loading
# a session, comparing the bytes of files that are not text, exporting a patch,
# saving, and the search across files. Other tests that show windows stay out;
# under the sanitizers they would only cost time.
# So do the tests that hold the lexers to a time limit, which the slower code
# of the address sanitizer cannot keep. Under the thread sanitizer, the search
# of the panes runs one test at a time, as the tests of the panes do above.
sanitize() {
  case $1 in
    MergeEngine)
      run_sanitized address "$1"
      ;;
    SeamergeKit)
      run_sanitized address "$1" \
        --filter '^(ByteCompareTests|ImageCompareTests|MergeModelTests|SyntaxKitTests|TextBasicsTests|TextIOTests)\.' \
        --filter '^PaneKitTests\.PaneSearch' --skip '^SyntaxKitTests\.RobustnessTests'
      run_sanitized thread "$1" \
        --filter '^(ByteCompareTests|FolderCompareTests|GitSupportTests|ImageCompareTests|IntegrationTests|SeamergeCLITests|SessionIPCTests|SessionStorageTests)\.'
      run_sanitized --part panes thread "$1" --filter '^PaneKitTests\.PaneSearch' --no-parallel
      run_sanitized --part sessions thread "$1" --filter '^SessionServiceTests\.' --no-parallel
      run_sanitized --part windows thread "$1" --no-parallel \
        --filter '^SeamergeUITests\.(ChangedKind|CollectionSearch|HexProgress|HexSides|HexWindow|PatchExport|SaveSequence|SessionLoading)Tests'
      ;;
  esac
}

run_step "format" lint_format
run_step "string catalogs" Scripts/format-strings.sh --check

for manifest in Packages/*/Package.swift; do
  package=$(dirname "$manifest")
  name=$(basename "$package")
  if run_step "build $name" swift build --package-path "$package" --build-tests \
    --explicit-target-dependency-import-check error; then
    if $quick; then
      :
    elif [ "$name" = SeamergeKit ]; then
      # The tests of the panes and of the windows share the main actor. One at
      # a time, each of them waits for its own work only, so that its time
      # limit stops a test that hangs rather than one that waits for its turn,
      # and the other tests no longer queue behind them for the main actor.
      run_step --tests "test $name" swift test --package-path "$package" \
        --skip-build --skip '^(PaneKitTests|SeamergeUITests|SessionServiceTests)\.'
      run_step --tests "test $name panes" swift test --package-path "$package" \
        --skip-build --filter '^PaneKitTests\.' --no-parallel
      run_step --tests "test $name windows" swift test --package-path "$package" \
        --skip-build --filter '^(SeamergeUITests|SessionServiceTests)\.' \
        --skip '^SeamergeUITests\.WindowMemoryTests' --no-parallel
      # What a closed window leaves is measured in a process of its own: after all other tests,
      # which leave more than a gigabyte in use, the same windows seem to keep more.
      run_step --tests "test $name memory" swift test --package-path "$package" \
        --skip-build --filter '^SeamergeUITests\.WindowMemoryTests' --no-parallel
    else
      run_step --tests "test $name" swift test --package-path "$package" --skip-build
    fi
    $quick || sanitize "$name"
  elif ! $quick; then
    skip_step "test $name" "build failed"
  fi
done

if [ -d App ]; then
  # Packages come from a cache of the repository, and the keychain is never
  # asked for credentials of GitHub, so that no dialog stops the check.
  xcode=(xcodebuild -project App/Seamerge.xcodeproj -scheme Seamerge
    -destination platform=macOS -derivedDataPath "$log_dir/xcode"
    -packageCachePath "$root/$log_dir/package-cache" -packageAuthorizationProvider netrc
    -onlyUsePackageVersionsFromResolvedFile)
  if $quick; then
    run_step "xcodebuild build" "${xcode[@]}" -quiet build
  else
    # Without -quiet, so that the log has the summary of Swift Testing to count the tests.
    run_step --tests "xcodebuild test" "${xcode[@]}" test
  fi
  # Launching the app holds the machine like a step with tests, except after
  # --quick, which should not wait for the tests of another check.
  launch=(launch_app "$log_dir/xcode/Build/Products/Debug/Seamerge.app")
  if $quick; then
    run_step "app launches" "${launch[@]}"
  else
    run_step --alone "app launches" "${launch[@]}"
  fi
fi

if [ "$failed" -eq 0 ]; then
  # Files may have changed while the check ran; then it says nothing about the commit.
  [ -n "$tree" ] && [ "$(checked_tree)" = "$tree" ] && record_check "$tree"
  echo "check passed: $total steps (log: $log)"
  exit 0
fi
[ -n "$tree" ] && forget_check "$tree"
echo "check failed: $failed of $total steps (log: $log)"
exit 1
