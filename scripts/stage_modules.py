#!/usr/bin/env python3
"""Stage kernel modules and generate filtered modules.dep / metadata for
vendor_boot ramdisk and vendor_dlkm."""

import argparse
import os
import shutil
import sys


def index_modules(mod_dir):
    ko_map = {}
    for root, _, files in os.walk(mod_dir):
        for fname in files:
            if fname.endswith(".ko"):
                ko_map[fname] = os.path.join(root, fname)
    return ko_map


def load_deps(mod_dir):
    deps_map = {}
    dep_path = os.path.join(mod_dir, "modules.dep")
    with open(dep_path, "r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line or ":" not in line:
                continue
            left, right = line.split(":", 1)
            key = os.path.basename(left.strip())
            deps_map[key] = [os.path.basename(x) for x in right.strip().split() if x]
    return deps_map


def read_module_list(path):
    items = []
    with open(path, "r", encoding="utf-8") as fh:
        for line in fh:
            entry = line.strip()
            if entry and not entry.startswith("#"):
                items.append(os.path.basename(entry))
    return items


def resolve_closure(wanted, ko_map, deps_map, label):
    selected = set()
    stack = list(wanted)
    while stack:
        mod = stack.pop()
        if mod in selected:
            continue
        if mod not in ko_map:
            print(f"WARN: missing {label} module {mod}", file=sys.stderr)
            continue
        selected.add(mod)
        for dep in deps_map.get(mod, []):
            if dep not in selected:
                stack.append(dep)
    return selected


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--mod-dir", required=True, help="depmod output directory")
    parser.add_argument("--out-dir", required=True, help="Destination lib/modules directory")
    parser.add_argument("--dep-prefix", required=True, help="Prefix for modules.dep entries")
    parser.add_argument("--list-file", action="append", default=[], help="Module list file")
    parser.add_argument("--extra", nargs="*", default=[], help="Extra module filenames")
    parser.add_argument("--copy-builtin", action="store_true", help="Copy modules.builtin*")
    parser.add_argument("--label", default="staged", help="Log label")
    args = parser.parse_args()

    os.makedirs(args.out_dir, exist_ok=True)
    ko_map = index_modules(args.mod_dir)
    deps_map = load_deps(args.mod_dir)

    wanted = []
    for lf in args.list_file:
        wanted.extend(read_module_list(lf))
    wanted.extend(args.extra)

    selected = resolve_closure(wanted, ko_map, deps_map, args.label)
    for mod in sorted(selected):
        shutil.copy2(ko_map[mod], os.path.join(args.out_dir, mod))

    meta_files = ["modules.alias", "modules.softdep"]
    if args.copy_builtin:
        meta_files.extend(["modules.builtin", "modules.builtin.modinfo"])
    for meta in meta_files:
        src = os.path.join(args.mod_dir, meta)
        if os.path.exists(src):
            shutil.copy2(src, os.path.join(args.out_dir, meta))

    dep_out = os.path.join(args.out_dir, "modules.dep")
    with open(dep_out, "w", encoding="utf-8") as fh:
        for mod in sorted(selected):
            dlist = " ".join(
                f"{args.dep_prefix}/{d}" for d in deps_map.get(mod, []) if d in selected
            )
            fh.write(f"{args.dep_prefix}/{mod}:{' ' + dlist if dlist else ''}\n")

    print(f"Staged {len(selected)} {args.label} modules")


if __name__ == "__main__":
    main()
