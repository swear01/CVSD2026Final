#!/usr/bin/env python3
"""Create an independent Design Compiler input for each authored SCE partition."""
import argparse
import re
from pathlib import Path

ORDER = (
    "g4_trace.sv", "g4_lookahead.sv", "compact63.sv", "wb_epoch.sv",
    "cap128_cone.sv", "banks.sv", "raw_full_scan.sv", "SCE.sv",
)

PARTS = {
    "top": ("SCE", ""),
    "banks": ("sce255_banks", "TAG_W=10"),
    "raw": ("sce255_raw_full_scan", ""),
    "history": ("sce280_wb_epoch", ""),
    "map_write": ("sce255_compact63_write", "LANES=24"),
    "map_read": ("sce255_compact63_query", "CHAIN=1"),
    "cap": ("sce255_cap128_cone", "CONTEXTS=4,WINDOW=4,SHARE_CK=1,SHARE_COLLAR=1"),
    "g4": ("sce255_g4_trace", "SHARE_COLLAR=1"),
}

# Bind stubs to the actual production instances and preserve their ANSI declarations.
BOUNDARIES = {
    "top": {"u_banks": "banks", "u_scan": "raw"},
    "raw": {p: p for p in ("history", "map_write", "map_read", "cap", "g4")},
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("rtl", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("module", choices=tuple(PARTS), nargs="+")
    args = parser.parse_args()

    packages = []
    modules = {}
    for name in ORDER:
        source = (args.rtl / name).read_text()
        packages.extend(re.findall(r"(?ms)^package\b.*?^endpackage\b[^\n]*", source))
        for module in re.finditer(r"(?ms)^module\s+(\w+)\b.*?^endmodule\b[^\n]*", source):
            assert module[1] not in modules, module[1]
            modules[module[1]] = module[0]
    assert set(modules) == {m[0] for m in PARTS.values()} | {"sce255_g4_lookahead"}
    assert len(packages) == 3

    for part in args.module:
        name, params = PARTS[part]
        logical_dir = args.out / part
        logical_dir.mkdir(parents=True, exist_ok=True)
        root = modules[name]
        text = ["`define SYNTHESIS", *packages]
        edges = BOUNDARIES.get(part, {})
        for instance, child in edges.items():
            ref = PARTS[child][0]
            assert re.search(rf"(?m)^\s*{ref}\s+(?:#.*?\)\s+)?{instance}\s*\(", root), (part, ref, instance)
            signature = re.search(r"(?ms)\A.*?^\);[ \t]*$", modules[ref])
            assert signature is not None, ref
            text.append(signature[0] + "\nendmodule")
        if part == "g4":
            text.append(modules["sce255_g4_lookahead"])
            assert re.search(r"for \(genvar u=0;u<2;u\+\+\) begin : UNIT", root)
        text.append(root)
        (logical_dir / "design.sv").write_text("\n\n".join(text) + "\n")
        for header in args.rtl.glob("*.svh"):
            (logical_dir / header.name).symlink_to(header.resolve())
        refs = " ".join(f"{{{instance} {PARTS[child][0]}}}" for instance, child in edges.items())
        (logical_dir / "part.tcl").write_text(
            f"set expected_part {{{part}}}\n"
            f"set root_module {{{name}}}\n"
            f"set root_parameters {{{params}}}\n"
            f"set boundary_instances {{{refs}}}\n"
        )


if __name__ == "__main__":
    main()
