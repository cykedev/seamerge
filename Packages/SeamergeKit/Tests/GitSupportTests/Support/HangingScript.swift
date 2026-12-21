/// A script for a `git` that hangs past the time limit of a suite, after `prologue`.
///
/// A test ends it sooner by stopping it. Should that fail, the script still ends of itself once
/// the process that started it is gone, or a little after the time limit of the suite, so that
/// it never stays behind on the machine.
func hangingScript(after prologue: String = "") -> String {
  """
  \(prologue)
  parent=$PPID
  count=0
  while [ "$count" -lt 70 ] && kill -0 "$parent" 2>/dev/null; do
    /bin/sleep 1
    count=$((count + 1))
  done
  """
}
