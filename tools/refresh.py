#!/usr/bin/env python3
"""Refresh SaneRecipeTracker/Data.lua from the newest game build and QuestieDB, with a review step.

    py -I -B tools/refresh.py --check            is there anything newer? (quick, downloads almost nothing)
    py -I -B tools/refresh.py                    build a preview and show what would change
    py -I -B tools/refresh.py --apply            install the preview into the repo, after a backup
    py -I -B tools/refresh.py --apply --deploy   the same, then run deploy.ps1
    py -I -B tools/refresh.py --restore          put the last backup back

The preview never touches the repo. --apply installs exactly the file that was previewed, and refuses
if Data.lua has changed since, or if many recipes would disappear (--allow-removals overrides that).
Downloads, the preview and backups are kept in %LOCALAPPDATA%\\RecipeTrackerData.

Not refreshed: tools/camp_overrides.json (trade-camp prices, see tools/README.md) and the hand-kept
tables in build_data.py (RAID_VENDORS, EVENT_TITLES, ...). The preview lists what may need adding.
"""

import argparse
import datetime
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys

TOOLS = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, TOOLS)  # -I leaves the script's folder off the path
import build_data as bd  # noqa: E402

MAX_REMOVED = 25     # --apply refuses to lose more recipes than this
KEEP_BACKUPS = 5
LIST_MAX = 40        # names per section before "... and N more"
NO_PRICE_MIN = 5     # a vendor with this many unpriced recipes may be a raid vendor


def default_cache():
    return os.path.join(os.environ.get("LOCALAPPDATA") or os.path.expanduser("~"), "RecipeTrackerData")


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def read_data(path):
    """(parsed ns.Data, game build, QuestieDB commit) of a Data.lua file."""
    text = bd.read_text(path)
    start = re.search(r"^ns\.Data = ", text, re.M)
    commit = re.search(r"QuestieDB ([0-9a-f]{40})", text)
    if not start or not commit:
        sys.exit(f"{path} doesn't look like a generated Data.lua")
    data = bd.LuaParser(text, start.end()).parse_table()
    return data, data["meta"]["build"], commit.group(1)


# --------------------------------------------------------------------------------------
# Comparing
# --------------------------------------------------------------------------------------

def npc_name(data, npc_id):
    npc = data["npcs"].get(npc_id)
    return npc["name"] if npc else f"NPC {npc_id}"


def describe_change(old, new, key, old_data, new_data):
    """One short phrase for a changed recipe field."""
    if key in ("vendors", "drops"):
        before, after = set(bd.lua_array(old.get(key))), set(bd.lua_array(new.get(key)))
        parts = [f"+{npc_name(new_data, n)}" for n in sorted(after - before)]
        parts += [f"-{npc_name(old_data, n)}" for n in sorted(before - after)]
        return f"{key} {', '.join(parts)}" if parts else f"{key} order"
    if key in ("skill", "classes", "spell", "skillLine", "name", "confirmed", "worldDrop"):
        return f"{key} {old.get(key)} -> {new.get(key)}"
    return key + (" added" if key not in old else " removed" if key not in new else " changed")


def compare(old, new):
    """{section: [lines]} for everything that differs, apart from meta."""
    out = {}
    old_recipes, new_recipes = old["recipes"], new["recipes"]

    def label(data, recipe):
        return f"{recipe['name']} ({data['professions'].get(recipe['skillLine'], '?')} {recipe['skill']})"

    out["Recipes removed"] = [label(old, old_recipes[i]) for i in sorted(set(old_recipes) - set(new_recipes))]
    out["Recipes added"] = [label(new, new_recipes[i]) for i in sorted(set(new_recipes) - set(old_recipes))]
    changed = []
    for i in sorted(set(old_recipes) & set(new_recipes)):
        a, b = old_recipes[i], new_recipes[i]
        keys = [k for k in sorted(set(a) | set(b)) if a.get(k) != b.get(k)]
        if keys:
            changed.append(f"{b['name']}: " + "; ".join(describe_change(a, b, k, old, new) for k in keys))
    out["Recipes changed"] = changed

    for table, title in (("npcs", "Vendors, quest givers and monsters"), ("quests", "Quests")):
        a, b = old[table], new[table]
        out[f"{title} removed"] = [a[i]["name"] for i in sorted(set(a) - set(b))]
        out[f"{title} added"] = [b[i]["name"] for i in sorted(set(b) - set(a))]
        out[f"{title} changed"] = [
            f"{b[i]['name']}: " + ", ".join(k for k in sorted(set(a[i]) | set(b[i])) if a[i].get(k) != b[i].get(k))
            for i in sorted(set(a) & set(b)) if a[i] != b[i]]
    for table in ("professions", "factions", "raids"):
        a, b = old[table], new[table]
        if a != b:
            out[f"Table '{table}'"] = [f"+{b[k]}" if b[k] is not True else f"+{k}" for k in b if k not in a] + [
                f"-{a[k]}" if a[k] is not True else f"-{k}" for k in a if k not in b] or ["names changed"]
    return {title: lines for title, lines in out.items() if lines}


def review_hints(old, new, build_log):
    """Things the hand-kept tables may need, as lines of text."""
    hints = [line for line in build_log.splitlines() if line.startswith("warning: ")]

    unpriced, total = {}, {}
    for recipe in new["recipes"].values():
        for npc_id in bd.lua_array(recipe.get("vendors")):
            total[npc_id] = total.get(npc_id, 0) + 1
            if "cost" not in recipe:
                unpriced[npc_id] = unpriced.get(npc_id, 0) + 1
    for npc_id, count in sorted(unpriced.items()):
        npc = new["npcs"][npc_id]
        if count >= NO_PRICE_MIN and "raid" not in npc and npc.get("instance") not in new["raids"]:
            hints.append(f"{npc['name']} ({npc_id}) sells {count} recipes without a known price. "
                         "If they are raid recipes, add the vendor to RAID_VENDORS in build_data.py.")

    def instances(data):
        names = {n["instance"] for n in data["npcs"].values() if "instance" in n}
        for recipe in data["recipes"].values():
            names |= {p[4] for p in bd.lua_array(recipe.get("zoneDrop")) if 4 in p}
        return names
    for name in sorted(instances(new) - instances(old)):
        hints.append(f"New instance: {name} ({'raid' if name in new['raids'] else 'dungeon'}).")
    return hints


def print_section(title, lines):
    print(f"\n{title}: {len(lines)}")
    for line in lines[:LIST_MAX]:
        print(f"  {line}")
    if len(lines) > LIST_MAX:
        print(f"  ... and {len(lines) - LIST_MAX} more")


# --------------------------------------------------------------------------------------
# Commands
# --------------------------------------------------------------------------------------

class Paths:
    def __init__(self, cache, data):
        self.cache = cache
        self.data = data
        self.downloads = os.path.join(cache, "downloads")
        self.preview = os.path.join(cache, "preview", "Data.lua")
        self.info = os.path.join(cache, "preview", "info.json")
        self.backups = os.path.join(cache, "backups")


def find_newest(paths):
    os.makedirs(paths.downloads, exist_ok=True)
    return bd.resolve_build(paths.downloads, None, True), bd.resolve_questiedb(paths.downloads, "master", True)


def print_versions(old_build, old_commit, build, commit):
    print(f"Game build:  {old_build}" + (f" -> {build}" if build != old_build else " (newest)"))
    print(f"QuestieDB:   {old_commit[:10]}" + (f" -> {commit[:10]}" if commit != old_commit else " (newest)"))


def drop_old_downloads(paths, build, commit):
    """Delete cached downloads of other versions; each is about 25 MB."""
    for folder, keep in (("wago", build), ("questiedb", commit)):
        root = os.path.join(paths.downloads, folder)
        for entry in os.listdir(root) if os.path.isdir(root) else []:
            path = os.path.join(root, entry)
            if entry != keep and os.path.isdir(path):
                shutil.rmtree(path)


def discard_preview(paths):
    for path in (paths.info, paths.preview):
        if os.path.exists(path):
            os.remove(path)


def preview(paths, force):
    old, old_build, old_commit = read_data(paths.data)
    build, commit = find_newest(paths)
    print_versions(old_build, old_commit, build, commit)
    discard_preview(paths)
    if (build, commit) == (old_build, old_commit) and not force:
        print("\nAlready up to date. (--force rebuilds anyway, for example after editing build_data.py.)")
        return

    print("\nBuilding...", flush=True)
    os.makedirs(os.path.dirname(paths.preview), exist_ok=True)
    drop_old_downloads(paths, build, commit)
    run = subprocess.run(
        [sys.executable, "-I", "-B", os.path.join(TOOLS, "build_data.py"), paths.downloads,
         "--build", build, "--questiedb-ref", commit, "--out", paths.preview],
        stderr=subprocess.PIPE, text=True, encoding="utf-8", errors="replace")
    if run.returncode != 0:
        discard_preview(paths)
        sys.exit("The build failed, so nothing was changed:\n\n" + run.stderr[-3000:])

    new, _, _ = read_data(paths.preview)
    changes = compare(old, new)
    for title, lines in changes.items():
        print_section(title, lines)
    hints = review_hints(old, new, run.stderr)
    if hints:
        print_section("Check by hand", hints)

    removed = len(changes.get("Recipes removed", []))
    with open(paths.info, "w", encoding="utf-8") as f:
        json.dump({"based_on": sha256(paths.data), "preview": sha256(paths.preview), "removed": removed}, f)
    print(f"\nRecipes: {len(old['recipes'])} -> {len(new['recipes'])}. Nothing in the repo has changed yet.")
    if not changes:
        print("The recipe data is the same; only the version numbers differ.")
    if removed > MAX_REMOVED:
        print(f"WARNING: {removed} recipes would disappear. --apply needs --allow-removals for that.")
    print("To install it: py -I -B tools/refresh.py --apply   (add --deploy to copy it into the game too)")


def install(paths, source):
    """Put source in place of Data.lua in one step, so a failure can't leave half a file."""
    tmp = paths.data + ".part"
    shutil.copyfile(source, tmp)
    os.replace(tmp, paths.data)


def list_backups(paths):
    if not os.path.isdir(paths.backups):
        return []
    return sorted(os.path.join(paths.backups, n) for n in os.listdir(paths.backups) if n.endswith(".lua"))


def apply(paths, allow_removals):
    if not (os.path.isfile(paths.info) and os.path.isfile(paths.preview)):
        sys.exit("There is no preview to apply. Run tools/refresh.py first.")
    with open(paths.info, encoding="utf-8") as f:
        info = json.load(f)
    if sha256(paths.preview) != info["preview"]:
        sys.exit("The preview file was changed after it was built. Run tools/refresh.py again.")
    if sha256(paths.data) != info["based_on"]:
        sys.exit("Data.lua has changed since the preview. Run tools/refresh.py again.")
    if info["removed"] > MAX_REMOVED and not allow_removals:
        sys.exit(f"{info['removed']} recipes would disappear. If that's right, add --allow-removals.")

    os.makedirs(paths.backups, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S-%f")
    backup = os.path.join(paths.backups, f"Data-{stamp}.lua")
    shutil.copyfile(paths.data, backup)
    install(paths, paths.preview)
    discard_preview(paths)
    for path in list_backups(paths)[:-KEEP_BACKUPS]:
        os.remove(path)
    print(f"Installed the new Data.lua in the repo. Backup: {backup}")


def restore(paths):
    backups = list_backups(paths)
    if not backups:
        sys.exit("There is no backup to restore.")
    install(paths, backups[-1])
    os.remove(backups[-1])  # so restoring again goes one step further back
    discard_preview(paths)
    _, build, commit = read_data(paths.data)
    print(f"Restored {os.path.basename(backups[-1])}: game build {build}, QuestieDB {commit[:10]}.")


def deploy():
    print(flush=True)
    run = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
                          "-File", os.path.join(TOOLS, "deploy.ps1")])
    if run.returncode != 0:
        sys.exit("The repo is updated, but the deploy failed. Run tools/deploy.ps1 again.")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = ap.add_mutually_exclusive_group()
    mode.add_argument("--check", action="store_true", help="only say whether newer data exists")
    mode.add_argument("--apply", action="store_true", help="install the last preview")
    mode.add_argument("--restore", action="store_true", help="put the last backup back")
    ap.add_argument("--deploy", action="store_true", help="with --apply or --restore: then run deploy.ps1")
    ap.add_argument("--force", action="store_true", help="build a preview even if the versions are the newest")
    ap.add_argument("--allow-removals", action="store_true", help=f"let --apply remove more than {MAX_REMOVED} recipes")
    ap.add_argument("--cache", default=default_cache(), help="folder for downloads, preview and backups")
    ap.add_argument("--data", default=bd.DEFAULT_OUT, help="the Data.lua to refresh (default: the repo's)")
    args = ap.parse_args(argv)
    if args.deploy and not (args.apply or args.restore):
        ap.error("--deploy needs --apply or --restore")
    if args.deploy and os.path.abspath(args.data) != os.path.abspath(bd.DEFAULT_OUT):
        ap.error("--deploy only works with the repo's Data.lua")
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    paths = Paths(os.path.abspath(args.cache), os.path.abspath(args.data))

    if args.check:
        _, old_build, old_commit = read_data(paths.data)
        build, commit = find_newest(paths)
        print_versions(old_build, old_commit, build, commit)
        newer = (build, commit) != (old_build, old_commit)
        print("Newer data is available. Run tools/refresh.py to preview it." if newer else "Already up to date.")
    elif args.apply:
        apply(paths, args.allow_removals)
    elif args.restore:
        restore(paths)
    else:
        preview(paths, args.force)
    if args.deploy:
        deploy()


if __name__ == "__main__":
    main()
