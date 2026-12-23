#!/usr/bin/env python3
"""pg_check.py <SCE.conn.rpt>: one line for the supply nets from the final database's verifyConnectivity report. PASS only if the report covers all nets
(-type all or no -type, which includes special nets; no -net / -selected / -no... limits) and says that nothing was found."""
import re, sys
try: t = open(sys.argv[1]).read()
except OSError as e: print("FAIL special nets VDD / VSS: no connectivity report (%s)" % e); sys.exit(1)
c = (re.search(r"Command:\s*(verifyConnectivity.*)", t) or [None, ""])[1]
k = re.search(r"-type\s+\{?([\w ]+)", c); lim = re.search(r"-(net|selected|noOpen|noUnroutedNet|noUnConnPin|noSoftPGConnect|noWeakConnect)\b", c)
n = {s: len(re.findall(r"^.*\b%s\b.*$" % s, t.split("Command:", 1)[-1].split("\n", 1)[-1], re.M)) for s in ("VDD", "VSS")}
ok = c and (not k or k[1].strip() == "all") and not lim and "Found no problems or warnings" in t and not any(n.values())
print("PASS special nets VDD / VSS: 0 opens (verifyConnectivity -type all, no problems or warnings)" if ok else
      "FAIL special nets VDD / VSS: report lines naming VDD %d, VSS %d; %s; command: %s" % (n["VDD"], n["VSS"], " ".join(re.findall(r"^\s*(?:Found.*|\d+ .*)$", t, re.M))[:200] or "no result line", c[:100] or "none"))
sys.exit(0 if ok else 1)
