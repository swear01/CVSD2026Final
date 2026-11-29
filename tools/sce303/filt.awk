# VCS log filter for postsim.sh (awk -v lim=<reset-window end, global precision units> -f filt.awk)
# Keeps TB / VCS result lines and Error-[..] blocks in full; Warning/Note/Lint blocks are counted per id (first 2 kept);
# timing violations are counted, the first 200 kept, and counted again when they fall after the reset window.
function keyline(l) {
  return l ~ /^(Error|Warning|Note|Lint)-\[/ || l ~ /Timing violation in/ ||
    l ~ /^(Chronologic|Compiler version|Doing SDF|SDF Info|Total Time|Sim\. Cycle|Error!|\[ ERROR\]|  Expect|  Yours|\$finish|Time: |CPU Time|           V C S)/ ||
    l ~ /^ *(\*\*\*|-----|PAT[0-9]|Test Image|Number of seams|Mismatched)/
}
{ if (skip && !keyline($0)) { if (keep && $0 !~ /^[ \t]*$/) print; next } skip = 0 }
/Timing violation in/ {
  n++; hdr = $0; if ((getline d) <= 0) d = ""
  t = -1; if (match(d, /:[0-9]+,/)) t = substr(d, RSTART + 1, RLENGTH - 2) + 0   # reference-event time
  if (t < 0 || t > lim) late++
  if (n <= 200) { print hdr; print d }
  next
}
/^(Warning|Note|Lint)-\[/ { id = $1; w[id]++; skip = 1; keep = (w[id] <= 2); if (keep) print; next }
/^Error-\[/ { skip = 1; keep = 1; print; next }
/^[ \t]*$/ { next }
{ print }
END {
  for (k in w) print "SCE303_MSG", w[k], k
  print "SCE303_TIMING_VIOLATIONS", n + 0
  print "SCE303_VIOLATIONS_AFTER_RESET_WINDOW", late + 0
}
