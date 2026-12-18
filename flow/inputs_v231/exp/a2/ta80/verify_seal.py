"""Read-only audit of the def201 / 2.620 ns fallback tar. No extraction."""
import argparse
from decimal import Decimal
import gzip
from hashlib import sha256
from pathlib import Path
import re
import tarfile

BASE = Path("/var/tmp/a2ta80.FT2OhK8M")
V20 = Path.home()/".local/state/eco1550b/pkg/cvsd_hw_team055_final_eco1550b_f1g_1560.tar.gz"
V20_SHA = "b75922fa813b29d026af731b35af6069371ad3bfb79b567940d811bea8eb5516"
SDF_SHA = "96d91db7258db2fa455805b7a8a80e93bc0b6d2f6f1a81395da00196f3d7a560"
APR = "04_APR/"
DB = APR + "final.dat/"
RPT = APR + "Report/"
SDC = DB + "mmmc/modes/func_mode/func_mode.sdc"
SPEC = "reports/design.spec"
ROOT = "team055_final"
CYCLES = 42894 + 48261
PERIOD = Decimal("2.620")
AREA = Decimal("2684906.582")


def require(ok, msg):
    if not ok:
        raise SystemExit("FAIL " + str(msg))


def digest(data):
    return sha256(data).hexdigest()


def read_tar(archive, reference=None):
    """Only read regular files, rejecting duplicate, unexpected or nonportable names."""
    files, dirs, sample = {}, set(), {}
    with tarfile.open(archive, "r|gz") as tar:
        for m in tar:
            root, sep, name = m.name.partition("/")
            require(root == ROOT and (sep or m.isdir()), m.name)
            require(not sep or not {"", ".", ".."}.intersection(name.split("/")), m.name)
            require(name not in files and name not in dirs, "duplicate " + name)
            require(m.isdir() or m.type in (tarfile.REGTYPE, tarfile.AREGTYPE), "nonregular " + name)
            if reference:
                before, folders = reference
                require(name in (folders if m.isdir() else before), "extra " + name)
                mode = 0o555 if m.isdir() else 0o444
                require((m.mode & mode) == mode, "permissions " + name)
            if m.isdir():
                dirs.add(name)
                continue
            data = tar.extractfile(m).read()
            require(len(data) == m.size, "truncated " + name)
            files[name] = digest(data)
            if name in (SPEC, SDC, DB + "SCE.mode") or name.startswith(RPT) or name.startswith("02_SYN/SCE_syn.timing"):
                sample[name] = data.decode()
    return files, dirs, sample


def normalized_sdc(text):
    return sorted(" ".join(line.split()) for line in text.splitlines()
                  if line.strip() and not line.lstrip().startswith("#"))


def verify(archive, pkg):
    require(digest(V20.read_bytes()) == V20_SHA, "v20 source")
    old, dirs, oldtext = read_tar(V20)
    keep = old.keys() - {DB + "mmmc/pathgroup.sdc"}
    new, folders, text = read_tar(archive, (keep, dirs))
    require(folders == dirs and new.keys() == keep, (dirs ^ folders, new.keys() ^ keep))
    print("Tar SHA256", digest(archive.read_bytes()), "files", len(new), "directories", len(dirs))
    print("Layout matches v20 except removed mmmc/pathgroup.sdc, no links or duplicate paths")
    same = [p for p in old if p.startswith(("01_RTL/", "02_SYN/", "03_GATE/", DB+"libs/"))
            or p in ("05_POST/post_sim.f", DB+"viewDefinition.tcl")]
    require(all(new[p] == old[p] for p in same), [p for p in same if new[p] != old[p]])
    for view in ("max", "min"):
        report = text["02_SYN/SCE_syn.timing_" + view]
        require(report.count("slack (MET)") == 10 and "VIOLATED" not in report, "DC " + view)
    require(re.search(r"clock i_clk \(rise edge\)\s+1\.90\s+1\.90", text["02_SYN/SCE_syn.timing_max"]), "DC CYCLE")
    print("Unchanged RTL, DC 1.90 max/min 10/10 MET, gate, post_sim.f, libraries, viewDefinition.tcl")
    for p, sha in new.items():
        if p.startswith(APR+"final"):
            data = (pkg / p.removeprefix(APR)).read_bytes()
        elif p.startswith(RPT) and p.endswith(".summary"):
            data = gzip.decompress((pkg / "rpt/timingReports" / (Path(p).name+".gz")).read_bytes())
        elif p.startswith(RPT) and p != RPT + "Q25_nooverlap.rpt":
            data = (pkg / "rpt" / Path(p).name).read_bytes()
        elif p in (APR+"SCE.gds", "05_POST/SCE_pr.v", "05_POST/SCE_pr.sdf"):
            data = (pkg / "chk" / Path(p).name).read_bytes()
        else:
            continue
        require(sha == digest(data), "def201 mismatch " + p)
    require(new["05_POST/SCE_pr.sdf"] == SDF_SHA, "SDF")
    mode = text[DB + "SCE.mode"]
    require(re.findall(r"-SIAware\s+(\w+)", mode) == ["true"], "SI")
    require("setSIMode" not in mode and not re.search(r"-coupled\s+false", mode), "SI overrides")
    options = [line.split() for line in mode.splitlines() if "setPathGroupOptions" in line]
    require(options and all(line[3] == "tdgp_reg2reg_default" for line in options), options)
    sdc = text[SDC]
    require(normalized_sdc(sdc) == normalized_sdc(oldtext[SDC]), "SDC changed")
    require("-period 2.900000 " in sdc and "set_propagated_clock" in sdc, "APR CYCLE")
    require(not re.search(r"\b(group_path|set_clock_latency|set_io_latency|set_false_path|set_multicycle_path|set_ideal_network)\b",
                          sdc + "\n" + mode), "forbidden SDC or mode command")
    for view in ("av_min", "av_max"):
        require(new[DB + "mmmc/views/" + view + "/latency.sdc"] == digest(b""), "latency " + view)
    print("Packaged DB, reports, GDS, netlist and SDF match def201. Static modes SI on/default, only tdgp_reg2reg_default.")
    print("Unchanged APR SDC 2.900 propagated, no manual clock/IO latency, both latency.sdc files empty")
    expected = oldtext[SPEC].replace("POST-SIM clock period (ns): 1.560", f"POST-SIM clock period (ns): {PERIOD}").replace(
        "POST-SIM total simulation time (ns): 142201.80", f"POST-SIM total simulation time (ns): {CYCLES*PERIOD:.2f}")
    require(text[SPEC] == expected and f"APR area (um^2): {AREA}" in expected, "design.spec")
    for name, token in (("summaryReport.rpt", f"Total area of Chip: {AREA} um^2"),
                        ("SCE.geom.rpt", "No DRC violations were found"),
                        ("SCE.antenna.rpt", "No Violations Found"),
                        ("SCE.conn.rpt", "Found no problems or warnings.")):
        require(token in text[RPT+name], name)
    q = text[RPT+"Q25_nooverlap.rpt"]
    require({"n_inst: 28", "n_overlap_pairs: 0", "n_leaf_into_macro: 0", "NOOVERLAP: PASS"} <= set(q.splitlines()), "Q25")
    for suffix in ("", "_hold"):
        report = text[RPT+"SCE_postRoute"+suffix+".summary"]
        wns, tns = [Decimal(re.search(key+r" \(ns\):\|\s*([-\d.]+)", report)[1]) for key in ("WNS", "TNS")]
        require(wns >= 0 and tns == 0, "APR timing " + suffix)
        print("APR", suffix or "setup", "WNS", wns, "TNS", tns)
    print(f"PASS static archive audit. {CYCLES} cycles × {PERIOD} = {CYCLES*PERIOD:.2f} ns, area {AREA}, AT {CYCLES*PERIOD*AREA:.6f}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, nargs="?", default=BASE/"seal/team055_final_v20.1.tar.gz")
    parser.add_argument("--pkg", type=Path, default=BASE/"def201/pkg")
    args = parser.parse_args()
    verify(args.archive, args.pkg)
