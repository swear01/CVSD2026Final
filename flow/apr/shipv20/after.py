from pathlib import Path
from watch import await_event
import sys
p=Path(sys.argv[1])
def good():return (p/'done').is_file() and (p/'done').read_text().strip()=='ROUTED'
await_event(lambda:good() or (p/'exit').is_file(),lambda:p if p.exists() else p.parent,43200)
assert good(), 'route did not finish'
