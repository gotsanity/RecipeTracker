#!/usr/bin/env python3
"""Build SaneRecipeTracker/Data.lua from client data, QuestieDB and trade-camp data from Wowhead.

Usage (from anywhere; standard library only):

    py -I -B tools/build_data.py <workdir> [--build 1.60.1.71139] [--questiedb-ref <sha>]
    py -I -B tools/build_data.py --import-wowhead <dir with wh-npc-<id>.json files>

<workdir> is an existing directory OUTSIDE the repo. Every download is cached there:
    <workdir>/wago/<build>/<Table>.csv
    <workdir>/questiedb/<commit sha>/<repo path>
Cached files are reused; pass --refresh to download them again. Nothing downloaded is
executed: QuestieDB's Lua files are read with the small table-literal parser below.

Sources
  * wago.tools DB2 CSVs for the WoW: Forever (product "wowf") build: recipe item ->
    craft spell (ItemEffect TriggerType 6), profession, required skill, item-level
    reputation, base buy price, profession/faction names, the list of real UiMaps, and which
    instances are raids.
  * QuestieDB (GitHub): raw Forever item/NPC data (Classic Era converted to Forever maps),
    then its static correction layers in QuestieDB's order: legacy Classic fixes, the
    Wowhead-Forever-derived delta (src/corrections/Forever/generated/), in-game traces and
    authored Forever fixes. Only vendor, npcDrops and questRewards lists, NPC name/title/faction/
    spawns/zoneID and the quest fields in QUEST_FIX_FIELDS are read. Instance NPCs are placed at their dungeon's entrance(s) from
    support/Forever/Zones/dungeons.lua.
  * tools/camp_overrides.json: Merchant's Favor costs, vendor reputation gates and
    spawns of the trade-camp vendors, read from Wowhead Forever NPC pages by an agent with a browser.

See tools/README.md and docs/addon-design.md ("Data contract").
"""

import argparse
import collections
import csv
import datetime
import json
import os
import re
import sys
import urllib.error
import urllib.request

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_OUT = os.path.join(REPO, "SaneRecipeTracker", "Data.lua")
DEFAULT_OVERRIDES = os.path.join(REPO, "tools", "camp_overrides.json")

USER_AGENT = "RecipeTracker-data-builder/1.0 (python-urllib)"

WAGO_BUILDS_URL = "https://wago.tools/api/builds"
WAGO_CSV_URL = "https://wago.tools/db2/{table}/csv?build={build}"
WAGO_PRODUCT = "wowf"
WAGO_TABLES = ["Item", "ItemSparse", "ItemXItemEffect", "ItemEffect", "SkillLine", "Faction", "UiMap", "AreaTable", "Map", "SpellEffect"]

QDB_COMMIT_URL = "https://api.github.com/repos/Questie/QuestieDB/commits/{ref}"
QDB_RAW_URL = "https://raw.githubusercontent.com/Questie/QuestieDB/{sha}/{path}"
QDB_ITEM_DB = "data/Forever/foreverItemDB.lua"
QDB_NPC_DB = "data/Forever/foreverNpcDB.lua"
QDB_QUEST_DB = "data/Forever/foreverQuestDB.lua"
QDB_FACTION_ENUM = "src/corrections/enum/factions.lua"
QDB_PROFESSION_ENUM = "src/corrections/enum/professions.lua"
QDB_QUEST_ENUM = "src/corrections/enum/quests.lua"
QDB_ZONE_ENUM = "src/corrections/enum/zones.lua"
QDB_AREA_TO_UIMAP = "support/Forever/Zones/areaIdToUiMapId.lua"
QDB_DUNGEONS = "support/Forever/Zones/dungeons.lua"
# Static correction layers, in QuestieDB's documented order (docs/forever-delta-base.md):
# raw -> inherited legacy (Classic) -> generated delta-base (Wowhead Forever) -> traces
# (aggregated in-game sessions) -> authored Forever corrections. Only static Load() tables are
# read; faction/character-dependent (dynamic) corrections are not.
ITEM_LAYERS = [
    ("legacy", "src/corrections/Forever/legacy/classicItemFixes.lua"),
    ("delta", "src/corrections/Forever/generated/foreverBaseItem.lua"),
    ("traces", "src/corrections/Forever/traces/foreverItemTraces.lua"),
    ("authored", "src/corrections/Forever/foreverItemFixes.lua"),
]
NPC_LAYERS = [
    ("legacy", "src/corrections/Forever/legacy/classicNPCFixes.lua"),
    ("delta", "src/corrections/Forever/generated/foreverBaseNpc.lua"),
    ("traces", "src/corrections/Forever/traces/foreverNpcTraces.lua"),
    ("authored", "src/corrections/Forever/foreverNPCFixes.lua"),
]
QUEST_LAYERS = [
    ("legacy", "src/corrections/Forever/legacy/classicQuestFixes.lua"),
    ("delta", "src/corrections/Forever/generated/foreverBaseQuest.lua"),
    ("traces", "src/corrections/Forever/traces/foreverQuestTraces.lua"),
    ("traces", "src/corrections/Forever/traces/foreverQuestRelationTraces.lua"),
    ("authored", "src/corrections/Forever/foreverQuestFixes.lua"),
]
QDB_SUBZONES = "support/Forever/Zones/subZoneToParentZone.lua"
ITEM_FIX_FIELDS = ("vendors", "vendors_add", "vendors_remove", "npcDrops", "npcDrops_add", "npcDrops_remove",
                   "questRewards", "questRewards_add", "questRewards_remove",
                   "itemDrops", "itemDrops_add", "itemDrops_remove")
NPC_FIX_FIELDS = ("name", "subName", "friendlyToFaction", "spawns", "spawns_add", "spawns_remove", "zoneID")
# Quest field -> raw index (src/meta/questMeta.lua)
QUEST_FIELDS = {
    "name": 1, "startedBy": 2, "finishedBy": 3, "requiredLevel": 4, "requiredRaces": 6, "requiredClasses": 7,
    "preQuestGroup": 12, "preQuestSingle": 13, "exclusiveTo": 16, "zoneOrSort": 17, "requiredSkill": 18,
    "requiredMinRep": 19, "specialFlags": 24, "requiredSpecialization": 31,
}
QUEST_FIX_FIELDS = tuple(f + op for f in QUEST_FIELDS for op in ("", "_add", "_remove"))
QDB_FILES = ([QDB_ITEM_DB, QDB_NPC_DB, QDB_QUEST_DB, QDB_ZONE_ENUM, QDB_FACTION_ENUM, QDB_PROFESSION_ENUM,
              QDB_QUEST_ENUM, QDB_AREA_TO_UIMAP, QDB_DUNGEONS, QDB_SUBZONES]
             + [p for _, p in ITEM_LAYERS] + [p for _, p in NPC_LAYERS] + [p for _, p in QUEST_LAYERS])

# Forever race bits (src/corrections/enum/expansions.lua). The two Skyborne bits are 2^32 and 2^33.
RACE_BITS = {"NONE": 0, "HUMAN": 1, "ORC": 2, "DWARF": 4, "NIGHT_ELF": 8, "UNDEAD": 16, "TAUREN": 32, "GNOME": 64,
             "TROLL": 128, "GOBLIN": 256, "SKYBORNE_ALLIANCE": 2 ** 32, "SKYBORNE_HORDE": 2 ** 33}
RACES_A = 1 + 4 + 8 + 64 + 2 ** 32
RACES_H = 2 + 16 + 32 + 128 + 2 ** 33
RACE_BITS.update(ALL_ALLIANCE=RACES_A, ALL_HORDE=RACES_H)
CLASS_BITS = {"NONE": 0, "WARRIOR": 1, "PALADIN": 2, "HUNTER": 4, "ROGUE": 8, "PRIEST": 16, "SHAMAN": 64,
              "MAGE": 128, "WARLOCK": 256, "DRUID": 1024}
CLASSES_ALL = 1503
CLASSES_SIDE = {479, 1494, 1503}  # everyone, or everyone on one side in Classic: no real restriction
ITEM_CLASS_WEAPON, ITEM_CLASS_ARMOR = 2, 4
INVENTORY_CLOAK = 16


def class_mask(*names):
    return sum(CLASS_BITS[n] for n in names)


# Which classes a raid recipe's item suits, by Item.SubclassID. Armor goes by the type a class
# wears at level 60, not everything it can put on. Weapons go by Classic proficiencies.
ARMOR_CLASSES = {
    1: class_mask("PRIEST", "MAGE", "WARLOCK"),
    2: class_mask("ROGUE", "DRUID"),
    3: class_mask("HUNTER", "SHAMAN"),
    4: class_mask("WARRIOR", "PALADIN"),
    6: class_mask("WARRIOR", "PALADIN", "SHAMAN"),  # shields
}
WEAPON_CLASSES = {
    0: class_mask("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"),                    # one-handed axes
    1: class_mask("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"),                    # two-handed axes
    3: class_mask("WARRIOR", "HUNTER", "ROGUE"),                                # guns
    4: class_mask("WARRIOR", "PALADIN", "ROGUE", "PRIEST", "SHAMAN", "DRUID"),  # one-handed maces
    5: class_mask("WARRIOR", "PALADIN", "SHAMAN", "DRUID"),                     # two-handed maces
    7: class_mask("WARRIOR", "PALADIN", "HUNTER", "ROGUE", "MAGE", "WARLOCK"),  # one-handed swords
    8: class_mask("WARRIOR", "PALADIN", "HUNTER"),                              # two-handed swords
    19: class_mask("PRIEST", "MAGE", "WARLOCK"),                                # wands
}
# The Tier 1 sets the raid vendors teach are for one class each. Most of the items aren't in the
# client's ItemSparse, so the class comes from the set's name in the recipe name.
RAID_SET_CLASSES = {
    "Grovekeeper": "DRUID", "Wildstalker": "HUNTER", "Manaflare": "MAGE", "Justice": "PALADIN",
    "of Conviction": "PRIEST", "Grimstitch": "ROGUE", "Spiritcaller": "SHAMAN", "Demonheart": "WARLOCK",
    "of Glory": "WARRIOR",
}
QUEST_REPEATABLE = 1              # specialFlags bit
MAP_TYPE_RAID = 2                 # Map.InstanceType
# Outdoor vendors whose recipes are raid recipes. Nothing in the client data says so.
RAID_VENDORS = {264797}  # Aisarra Nightmeadow, Mount Hyjal: the Tier 1 class sets
# NPC titles that only appear during a holiday.
EVENT_TITLES = {"Smokywood Pastures": "Winter Veil"}
# Holiday parcels: quest rewards that hold recipes. A recipe inside one counts as a reward of the
# parcel's quests. Other containers aren't sources.
HOLIDAY_PARCELS = {
    17726: "Winter Veil",         # Smokywood Pastures Special Gift
    21740: "the Lunar Festival",  # Small Rocket Recipes
    21741: "the Lunar Festival",  # Cluster Rocket Recipes
    21742: "the Lunar Festival",  # Large Rocket Recipes
    21743: "the Lunar Festival",  # Large Cluster Rocket Recipes
}
# Quest zoneOrSort categories that mean the quest only exists during a holiday.
EVENT_SORTS = {-404: "Winter Veil", -402: "the Harvest Festival", -378: "Children's Week",
               -376: "Love is in the Air", -374: "Noblegarden", -369: "Midsummer", -366: "the Lunar Festival",
               -364: "the Darkmoon Faire", -21: "Hallow's End"}

# Drop classification (v2). A recipe's droppers are the NPCs in its effective npcDrops list
# that have a location (outdoor spawn or instance entrance).
DROPS_MAX = 8            # up to this many located droppers: list them (`drops`)
ZONE_DROP_MAX_ZONES = 3  # more droppers: `zoneDrop` if the main zones are at most this many...
ZONE_SHARE_MIN = 0.15    # ...where a "main zone" holds at least this share of the droppers...
ZONE_COVER_MIN = 0.8     # ...and the main zones together hold at least this share; else `worldDrop`
DUNGEON_DROP_MAX_INSTANCES = 8  # all droppers inside at most this many instances: `zoneDrop` with
                                # one point per entrance, named after its instance (checked first)

RECIPE_ITEM_CLASS = 9          # Item.ClassID for recipes
LEARN_TRIGGER_TYPE = 6         # ItemEffect.TriggerType of the craft spell a recipe teaches
OUTDOOR_UIMAP_TYPES = {3, 6}   # UiMap.Type: 3 zone, 6 orphan (Darkspear Islands, battlegrounds)

# Base (top-level) profession skill lines. Child lines such as 2942 "First Aid" (parent 129)
# are folded into these through SkillLine.ParentSkillLineID.
PROFESSION_SKILL_LINES = [129, 164, 165, 171, 182, 185, 186, 197, 202, 333, 356, 393]


def log(msg):
    print(msg, file=sys.stderr)


# --------------------------------------------------------------------------------------
# Downloads (cached in the work directory)
# --------------------------------------------------------------------------------------

def http_get(url):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=300) as resp:
        return resp.read()


def fetch_cached(url, dest, refresh):
    if not refresh and os.path.isfile(dest) and os.path.getsize(dest) > 0:
        return dest
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    log(f"download {url}")
    data = http_get(url)
    tmp = dest + ".part"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, dest)
    return dest


def resolve_build(workdir, build, refresh):
    if build:
        return build
    path = fetch_cached(WAGO_BUILDS_URL, os.path.join(workdir, "wago", "builds.json"), refresh)
    with open(path, encoding="utf-8") as f:
        builds = json.load(f).get(WAGO_PRODUCT) or []
    if not builds:
        sys.exit(f"no '{WAGO_PRODUCT}' builds listed at {WAGO_BUILDS_URL}")
    latest = max(builds, key=lambda b: b["created_at"])
    return latest["version"]


def resolve_questiedb(workdir, ref, refresh):
    if re.fullmatch(r"[0-9a-f]{40}", ref or ""):
        return ref
    path = fetch_cached(QDB_COMMIT_URL.format(ref=ref), os.path.join(workdir, "questiedb", f"ref-{ref}.json"), refresh)
    with open(path, encoding="utf-8") as f:
        return json.load(f)["sha"]


# --------------------------------------------------------------------------------------
# Lua table-literal parser (the subset QuestieDB's data files use)
# --------------------------------------------------------------------------------------

class Ref(str):
    """A bare (possibly dotted) identifier such as itemKeys.vendors_add or zoneIDs.THE_BARRENS."""


class Sum(tuple):
    """A `+` expression, such as raceIDs.ORC + raceIDs.TROLL: its terms."""


_TOKEN_RE = re.compile(r"""
    (?P<ws>\s+)
  | (?P<bcomment>--\[(?P<beq>=*)\[.*?\](?P=beq)\])
  | (?P<lcomment>--[^\n]*)
  | (?P<lstring>\[(?P<leq>=*)\[.*?\](?P=leq)\])
  | (?P<string>'(?:[^'\\\n]|\\.|\\\n)*'|"(?:[^"\\\n]|\\.|\\\n)*")
  | (?P<number>0[xX][0-9a-fA-F]+|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)
  | (?P<name>[A-Za-z_][A-Za-z0-9_]*(?:\.[A-Za-z_][A-Za-z0-9_]*)*)
  | (?P<punct>[{}\[\]=,;+-])
""", re.S | re.X)

_ASSIGN_RE = re.compile(r"\s*=(?!=)")

_ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "a": "\a", "b": "\b", "f": "\f", "v": "\v",
            "\\": "\\", "'": "'", '"': '"', "\n": "\n"}


def _unescape(body):
    out = []
    i = 0
    while i < len(body):
        c = body[i]
        if c != "\\":
            out.append(c)
            i += 1
            continue
        nxt = body[i + 1]
        if nxt.isdigit():
            m = re.match(r"\d{1,3}", body[i + 1:])
            out.append(chr(int(m.group(0))))
            i += 1 + len(m.group(0))
        elif nxt in _ESCAPES:
            out.append(_ESCAPES[nxt])
            i += 2
        else:
            raise ValueError(f"unsupported Lua escape \\{nxt}")
    return "".join(out)


class LuaParser:
    def __init__(self, text, pos=0):
        self.text = text
        self.pos = pos
        self.tok = None
        self.advance()

    def advance(self):
        text = self.text
        while True:
            if self.pos >= len(text):
                self.tok = ("eof", None, self.pos)
                return
            m = _TOKEN_RE.match(text, self.pos)
            if not m:
                raise ValueError(f"Lua parse error near offset {self.pos}: {text[self.pos:self.pos + 40]!r}")
            kind = m.lastgroup
            start = self.pos
            self.pos = m.end()
            if kind in ("ws", "bcomment", "lcomment"):
                continue
            value = m.group(kind)
            if kind == "number":
                value = int(value, 16) if value[:2] in ("0x", "0X") else (
                    float(value) if any(ch in value for ch in ".eE") else int(value))
            elif kind == "string":
                value = _unescape(value[1:-1])
            elif kind == "lstring":
                body = value[len(m.group("leq")) + 2:-(len(m.group("leq")) + 2)]
                value = body[1:] if body.startswith("\n") else body
                kind = "string"
            elif kind == "beq" or kind == "leq":
                raise AssertionError
            self.tok = (kind, value, start)
            return

    def expect(self, kind, value=None):
        k, v, at = self.tok
        if k != kind or (value is not None and v != value):
            raise ValueError(f"expected {value or kind} at offset {at}, got {k} {v!r}")
        self.advance()
        return v

    def parse_value(self):
        terms = [self.parse_term()]
        while self.tok[:2] == ("punct", "+"):
            self.advance()
            terms.append(self.parse_term())
        return terms[0] if len(terms) == 1 else Sum(terms)

    def parse_term(self):
        k, v, at = self.tok
        if k == "punct" and v == "{":
            return self.parse_table()
        if k == "punct" and v == "-":
            self.advance()
            num = self.expect("number")
            return -num
        if k in ("number", "string"):
            self.advance()
            return v
        if k == "name":
            self.advance()
            if v == "nil":
                return None
            if v == "true":
                return True
            if v == "false":
                return False
            return Ref(v)
        raise ValueError(f"unexpected token {k} {v!r} at offset {at}")

    def parse_table(self):
        """Returns a dict. Positional items get keys 1, 2, ... like Lua."""
        self.expect("punct", "{")
        table = {}
        n = 0
        while not (self.tok[0] == "punct" and self.tok[1] == "}"):
            k, v, _ = self.tok
            if k == "punct" and v == "[":
                self.advance()
                key = self.parse_value()
                self.expect("punct", "]")
                self.expect("punct", "=")
                table[key] = self.parse_value()
            elif k == "name" and self._peek_is_assign():
                self.advance()
                self.expect("punct", "=")
                table[v] = self.parse_value()
            else:
                n += 1
                table[n] = self.parse_value()
            if self.tok[0] == "punct" and self.tok[1] in (",", ";"):
                self.advance()
            elif not (self.tok[0] == "punct" and self.tok[1] == "}"):
                raise ValueError(f"expected , or }} at offset {self.tok[2]}")
        self.advance()
        return table

    def _peek_is_assign(self):
        return _ASSIGN_RE.match(self.text, self.pos) is not None


def lua_array(t):
    """Positional values of a parsed Lua table, in order (stops at the first hole)."""
    if not isinstance(t, dict):
        return []
    out = []
    i = 1
    while i in t:
        out.append(t[i])
        i += 1
    return out


def parse_long_string_assignment(text, lhs):
    """Parse `<lhs> = [[return {...}]]` and return the table."""
    m = re.search(re.escape(lhs) + r"\s*=\s*\[(=*)\[", text)
    if not m:
        raise ValueError(f"{lhs} not found")
    close = "]" + m.group(1) + "]"
    end = text.index(close, m.end())
    p = LuaParser(text[m.end():end])
    p.expect("name", "return")
    return p.parse_table()


def read_text(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


# --------------------------------------------------------------------------------------
# Source loaders
# --------------------------------------------------------------------------------------

def load_csv(path):
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))


def load_client_data(wago_dir):
    t = {name: load_csv(os.path.join(wago_dir, name + ".csv")) for name in WAGO_TABLES}
    item_class = {int(r["ID"]): int(r["ClassID"]) for r in t["Item"]}
    sparse = {int(r["ID"]): r for r in t["ItemSparse"]}
    effects = {int(r["ID"]): r for r in t["ItemEffect"]}
    item_effects = collections.defaultdict(list)
    for r in t["ItemXItemEffect"]:
        item_effects[int(r["ItemID"])].append(int(r["ItemEffectID"]))
    skill_lines = {int(r["ID"]): r for r in t["SkillLine"]}
    factions = {int(r["ID"]): r["Name_lang"] for r in t["Faction"]}
    uimaps = {int(r["ID"]): r for r in t["UiMap"]}
    return item_class, sparse, effects, item_effects, skill_lines, factions, uimaps


def load_raid_names(wago_dir, dungeons, warnings):
    """Names of the dungeons.lua entries that are raids: area -> AreaTable.ContinentID -> Map.InstanceType.

    Some areas (Onyxia's Lair) belong to the outdoor map their entrance is on. Those fall back to
    the map of the same name."""
    area_map = {int(r["ID"]): int(r["ContinentID"]) for r in load_csv(os.path.join(wago_dir, "AreaTable.csv"))}
    maps = load_csv(os.path.join(wago_dir, "Map.csv"))
    map_type = {int(r["ID"]): int(r["InstanceType"]) for r in maps}
    type_by_name = {r["MapName_lang"]: int(r["InstanceType"]) for r in maps if int(r["InstanceType"])}
    types = collections.defaultdict(set)
    for area, d in dungeons.items():
        types[d["name"]].add(map_type.get(area_map.get(area)) or type_by_name.get(d["name"]))
    for name, found in sorted(types.items(), key=lambda kv: kv[0]):
        if MAP_TYPE_RAID in found and len(found) > 1:
            warnings.append(f"instance {name} is a raid on some maps only {sorted(map(str, found))}; treated as a raid")
    return {name for name, found in types.items() if MAP_TYPE_RAID in found}, types


def load_crafted_items(wago_dir):
    """{craft spellID: itemID it makes}, from SpellEffect.EffectItemType."""
    crafted = {}
    for r in load_csv(os.path.join(wago_dir, "SpellEffect.csv")):
        if int(r["EffectItemType"] or 0):
            crafted.setdefault(int(r["SpellID"]), int(r["EffectItemType"]))
    return crafted


def suited_classes(item_id, items, sparse, warnings):
    """Class bitmask an item suits, or None if that's everyone or it isn't gear."""
    item = items.get(item_id)
    if not item:
        return None
    cls, sub = int(item["ClassID"]), int(item["SubclassID"])
    if cls == ITEM_CLASS_ARMOR and int(item["InventoryType"]) != INVENTORY_CLOAK:
        mask = ARMOR_CLASSES.get(sub, CLASSES_ALL)  # 0: rings, trinkets and the like
    elif cls == ITEM_CLASS_WEAPON:
        mask = WEAPON_CLASSES.get(sub)
        if mask is None:
            warnings.append(f"raid item {item_id}: weapon subclass {sub} isn't in WEAPON_CLASSES; shown to every class")
            mask = CLASSES_ALL
    else:
        mask = CLASSES_ALL
    allowed = int((sparse.get(item_id) or {}).get("AllowableClass") or -1)
    if allowed != -1:
        mask &= allowed
    return mask if mask != CLASSES_ALL else None


def base_skill_line(skill_lines, sl_id):
    seen = set()
    while sl_id in skill_lines and sl_id not in seen:
        seen.add(sl_id)
        parent = int(skill_lines[sl_id]["ParentSkillLineID"] or 0)
        if parent == 0:
            break
        sl_id = parent
    return sl_id


def build_recipe_catalog(client, warnings):
    """Recipe items from client data: {itemID: {...}}."""
    item_class, sparse, effects, item_effects, skill_lines, _, _ = client
    catalog = {}
    no_spell = []
    for item_id, cls in item_class.items():
        if cls != RECIPE_ITEM_CLASS or item_id not in sparse:
            continue
        s = sparse[item_id]
        skill = base_skill_line(skill_lines, int(s["RequiredSkill"] or 0))
        if skill not in PROFESSION_SKILL_LINES:
            continue
        spells = sorted(
            (int(effects[e]["LegacySlotIndex"]), e, int(effects[e]["SpellID"]))
            for e in item_effects.get(item_id, [])
            if e in effects and int(effects[e]["TriggerType"]) == LEARN_TRIGGER_TYPE)
        if not spells:
            no_spell.append(item_id)
            continue
        if len(spells) > 1:
            warnings.append(f"item {item_id} has {len(spells)} TriggerType 6 effects; using the first")
        catalog[item_id] = {
            "name": s["Display_lang"],
            "spell": spells[0][2],
            "skillLine": skill,
            "skill": int(s["RequiredSkillRank"] or 0),
            "buyPrice": int(s["BuyPrice"] or 0),
            "minFaction": int(s["MinFactionID"] or 0),
            "minReputation": int(s["MinReputation"] or 0),
        }
    return catalog, no_spell


def read_corrections(text, prefix, fields, warnings, label):
    """Selected fields of every row in a QuestieDB correction provider's static Load() table.

    Rows are `[id] = {` at eight spaces of indent. Only the requested `[<prefix>.<field>] = <value>`
    assignments are parsed, so unrelated non-literal values (npcFlags.A + npcFlags.B, ...) are never
    touched. A requested value that is not a literal is skipped with a warning.
    """
    m = re.search(r"^function\s+\w+:Load\(\)", text, re.M)
    end = re.compile(r"^end\b", re.M).search(text, m.end())
    body = text[m.end():end.start()]
    field_re = re.compile(r"^[ \t]*\[" + re.escape(prefix) + r"\.(" + "|".join(fields) + r")\]\s*=\s*", re.M)
    heads = list(re.finditer(r"^        \[(\d+)\]\s*=\s*\{", body, re.M))
    rows = {}
    for i, h in enumerate(heads):
        chunk = body[h.end():heads[i + 1].start() if i + 1 < len(heads) else len(body)]
        row = {}
        for fm in field_re.finditer(chunk):
            try:
                row[fm.group(1)] = LuaParser(chunk, fm.end()).parse_value()
            except ValueError:
                warnings.append(f"{label}: {h.group(1)}.{fm.group(1)} is not a literal; skipped")
        if row:
            rows[int(h.group(1))] = row
    return rows


def load_enum(text, name):
    m = re.search(r"constants\." + name + r"\s*=\s*\{", text)
    return LuaParser(text, m.end() - 1).parse_table()


def load_questiedb(qdir, warnings):
    def text(path):
        return read_text(os.path.join(qdir, *path.split("/")))

    q = {
        "items_raw": parse_long_string_assignment(text(QDB_ITEM_DB), "QuestieDB.itemData"),
        "npcs_raw": parse_long_string_assignment(text(QDB_NPC_DB), "QuestieDB.npcData"),
        "quests_raw": parse_long_string_assignment(text(QDB_QUEST_DB), "QuestieDB.questData"),
        "zone_ids": load_enum(text(QDB_ZONE_ENUM), "zoneIDs"),
        "area_to_uimap": parse_long_string_assignment(text(QDB_AREA_TO_UIMAP), "ZoneDB.private.areaIdToUiMapId"),
        "item_layers": [(label, read_corrections(text(path), "itemKeys", ITEM_FIX_FIELDS, warnings, path))
                        for label, path in ITEM_LAYERS],
        "npc_layers": [(label, read_corrections(text(path), "npcKeys", NPC_FIX_FIELDS, warnings, path))
                       for label, path in NPC_LAYERS],
        "quest_layers": [(label, read_corrections(text(path), "questKeys", QUEST_FIX_FIELDS, warnings, path))
                         for label, path in QUEST_LAYERS],
    }
    # Symbols the quest layers use, by the local alias they are written with.
    q["enums"] = {
        "zoneIDs": q["zone_ids"], "raceIDs": RACE_BITS, "classIDs": CLASS_BITS,
        "factionIDs": load_enum(text(QDB_FACTION_ENUM), "factionIDs"),
        "profKeys": load_enum(text(QDB_PROFESSION_ENUM), "professionKeys"),
        "specKeys": load_enum(text(QDB_PROFESSION_ENUM), "specializationKeys"),
        "sortKeys": load_enum(text(QDB_QUEST_ENUM), "sortKeys"),
        "specialFlags": load_enum(text(QDB_QUEST_ENUM), "specialFlags"),
    }
    subzones = parse_long_string_assignment(text(QDB_SUBZONES), "ZoneDB.private.subZoneToParentZone")
    subzones.update(parse_long_string_assignment(text(QDB_SUBZONES), "ZoneDB.private.subZoneToParentZoneOverride"))
    q["subzones"] = subzones
    q["dungeons"], q["dungeon_alias"] = load_dungeons(text(QDB_DUNGEONS))
    q["instance_areas"] = set(q["dungeons"]) | set(q["dungeon_alias"])
    return q


_DUNGEON_RE = re.compile(r'^\s*\[(\d+)\]\s*=\s*\{\s*"([^"]*)"\s*,\s*(\{[\d,\s]*\}|nil)\s*,\s*(\d+)\s*,\s*\{(.*)\}\s*\}\s*,?\s*(--.*)?$',
                         re.M)
_TRIPLE_RE = re.compile(r"\{\s*(\d+)\s*,\s*(-?[\d.]+)\s*,\s*(-?[\d.]+)\s*\}")


def load_dungeons(text):
    """QuestieDB support/Forever/Zones/dungeons.lua, base table only.

    Each line is `[areaID] = {"Name", {altAreaID, ...}|nil, parentZone, {{zoneArea, x, y}, ...}}`.
    Only the unconditional base table is read; the file's later `Expansions.Current >= ...`
    overrides belong to other game flavors. Battleground lines hold `(isHorde and {..}) or {..}`;
    both triples are taken. Entries whose comment says "not Era-converted" use an older map frame,
    so they are flagged and their entrances are not trusted.
    Returns ({areaID: entry}, {altAreaID: areaID}).
    """
    base = text[:text.index("if Expansions.Current")] if "if Expansions.Current" in text else text
    dungeons, alias = {}, {}
    for m in _DUNGEON_RE.finditer(base):
        area = int(m.group(1))
        dungeons[area] = {
            "name": m.group(2),
            "entrances": [(int(a), float(x), float(y)) for a, x, y in _TRIPLE_RE.findall(m.group(5))],
            "trusted": "not Era-converted" not in (m.group(6) or ""),
        }
        for alt in re.findall(r"\d+", m.group(3)):
            alias.setdefault(int(alt), area)
    return dungeons, alias


# QuestieDB raw field indices (src/meta/itemMeta.lua, src/meta/npcMeta.lua)
ITEM_NAME, ITEM_NPC_DROPS, ITEM_ITEM_DROPS, ITEM_QUEST_REWARDS, ITEM_VENDORS = 1, 2, 4, 6, 14
ITEM_SOURCE_FIELDS = {"vendors": ITEM_VENDORS, "npcDrops": ITEM_NPC_DROPS, "questRewards": ITEM_QUEST_REWARDS,
                      "itemDrops": ITEM_ITEM_DROPS}
NPC_NAME, NPC_RANK, NPC_SPAWNS, NPC_ZONE, NPC_FRIENDLY, NPC_SUBNAME = 1, 6, 7, 9, 13, 14
RANK_BOSS = 3  # outdoors: a world boss, which takes a raid


def item_sources(item_id, q, field="vendors"):
    """{ID: 'base' | 'forever'} for an item's `vendors`, `npcDrops`, `questRewards` or `itemDrops`, raw list plus layers.

    'base' = Classic Era data (raw file, legacy Classic corrections); 'forever' = added by a
    Forever-specific layer (Wowhead-Forever delta, in-game traces, authored Forever corrections)."""
    npcs = {}
    raw = q["items_raw"].get(item_id)
    if raw:
        for npc in lua_array(raw.get(ITEM_SOURCE_FIELDS[field])):
            npcs[npc] = "base"
    for label, rows in q["item_layers"]:
        row = rows.get(item_id)
        if not row:
            continue
        tag = "base" if label == "legacy" else "forever"
        for npc in lua_array(row.get(field + "_remove")):
            npcs.pop(npc, None)
        if field in row:  # plain set replaces the list (nil or {} clears it)
            npcs = {npc: tag for npc in lua_array(row[field])}
        for npc in lua_array(row.get(field + "_add")):
            npcs.setdefault(npc, tag)
    return npcs


def item_vendor_sources(item_id, q):
    return item_sources(item_id, q, "vendors")


def norm_spawns(value, zone_ids, warnings):
    """Lua spawn table {[area] = {{x, y, phase?}, ...}} -> {areaID: [(x, y), ...]}; phases dropped."""
    out = {}
    if not isinstance(value, dict):
        return out
    for area, points in value.items():
        if isinstance(area, Ref):
            symbol = area.split(".")[-1]
            if symbol not in zone_ids:
                warnings.append(f"unknown zone symbol {area}")
                continue
            area = zone_ids[symbol]
        if not isinstance(area, int):
            continue
        pts = out.setdefault(area, [])
        for p in lua_array(points):
            c = lua_array(p)
            if len(c) >= 2 and all(isinstance(v, (int, float)) and not isinstance(v, bool) for v in c[:2]):
                pts.append((c[0], c[1]))
    return out


def npc_record(npc_id, q, warnings):
    """Effective NPC name/title/faction/spawns: raw row, then each correction layer in order."""
    raw = q["npcs_raw"].get(npc_id) or {}
    rec = {
        "name": raw.get(NPC_NAME),
        "title": raw.get(NPC_SUBNAME),
        "friendly": raw.get(NPC_FRIENDLY),
        "spawns": norm_spawns(raw.get(NPC_SPAWNS), q["zone_ids"], warnings),
        "spawn_layer": "raw" if raw.get(NPC_SPAWNS) else None,
        "zone": raw.get(NPC_ZONE) or None,
    }
    for label, rows in q["npc_layers"]:
        row = rows.get(npc_id)
        if not row:
            continue
        if "zoneID" in row:
            z = row["zoneID"]
            if isinstance(z, Ref):
                z = q["zone_ids"].get(z.split(".")[-1])
            rec["zone"] = z if isinstance(z, int) and z > 0 else None
        for field, key in (("name", "name"), ("title", "subName"), ("friendly", "friendlyToFaction")):
            if key in row:
                v = row[key]
                rec[field] = v if isinstance(v, str) and v else None  # nil or {} clears the field
        if "spawns_remove" in row:
            for area, pts in norm_spawns(row["spawns_remove"], q["zone_ids"], warnings).items():
                rec["spawns"][area] = [p for p in rec["spawns"].get(area, []) if p not in pts]
            rec["spawn_layer"] = label
        if "spawns" in row:
            rec["spawns"] = norm_spawns(row["spawns"], q["zone_ids"], warnings)
            rec["spawn_layer"] = label
        if "spawns_add" in row:
            for area, pts in norm_spawns(row["spawns_add"], q["zone_ids"], warnings).items():
                cur = rec["spawns"].setdefault(area, [])
                cur.extend(p for p in pts if p not in cur)
            rec["spawn_layer"] = label
    return rec


def resolve_symbols(value, q, where, warnings):
    """Replace enum symbols and sums in a parsed quest field with numbers. Unknown symbols give None."""
    if isinstance(value, Ref):
        enum, _, name = value.partition(".")
        out = q["enums"].get(enum, {}).get(name)
        if out is None:
            warnings.append(f"{where}: unknown symbol {value}")
        return out
    if isinstance(value, Sum):
        terms = [resolve_symbols(v, q, where, warnings) for v in value]
        return None if None in terms else sum(terms)
    if isinstance(value, dict):
        return {k: resolve_symbols(v, q, where, warnings) for k, v in value.items()}
    return value


def id_list(value):
    return [v for v in lua_array(value) if isinstance(v, int)]


def quest_record(quest_id, q, warnings):
    """Effective quest fields: raw row, then each correction layer in order.

    startedBy/finishedBy become {1: [npcIDs], 2: [objectIDs], 3: [itemIDs]}."""
    groups = ("startedBy", "finishedBy")
    raw = q["quests_raw"].get(quest_id) or {}

    def norm(field, value):
        if field in groups:
            value = value if isinstance(value, dict) else {}
            return {g: id_list(value.get(g)) for g in (1, 2, 3)}
        return value

    rec = {field: norm(field, raw.get(i)) for field, i in QUEST_FIELDS.items()}
    for label, rows in q["quest_layers"]:
        row = {k: resolve_symbols(v, q, f"quest {quest_id}.{k}", warnings)
               for k, v in rows.get(quest_id, {}).items()}
        for field in QUEST_FIELDS:
            if field + "_remove" in row:
                gone = norm(field, row[field + "_remove"])
                if field in groups:
                    rec[field] = {g: [v for v in rec[field][g] if v not in gone[g]] for g in (1, 2, 3)}
                else:
                    warnings.append(f"quest {quest_id}: {field}_remove ignored")
            if field in row:
                rec[field] = norm(field, row[field])
            if field + "_add" in row:
                new = norm(field, row[field + "_add"])
                if field in groups:
                    rec[field] = {g: rec[field][g] + [v for v in new[g] if v not in rec[field][g]] for g in (1, 2, 3)}
                else:
                    rec[field] = dict(enumerate(id_list(rec[field]) + [v for v in id_list(new)
                                                                        if v not in id_list(rec[field])], 1))
    return rec


# Reputation value -> reaction (1..8), highest threshold first.
REP_THRESHOLDS = [(42000, 8), (21000, 7), (9000, 6), (3000, 5), (0, 4)]


def recipe_quests(item_id, q):
    """{questID: 'base' | 'forever'} for quests that reward a recipe, directly or in a holiday parcel."""
    quests = item_sources(item_id, q, "questRewards")
    for parcel, tag in item_sources(item_id, q, "itemDrops").items():
        if parcel in HOLIDAY_PARCELS:
            for quest_id, quest_tag in item_sources(parcel, q, "questRewards").items():
                quests.setdefault(quest_id, "forever" if tag == quest_tag == "forever" else "base")
    return quests


def quest_entry(quest_id, q, npc_entry, item_names, parcel_quests, warnings):
    """Data.lua entry for a quest, or None if nobody with a location gives it."""
    rec = quest_record(quest_id, q, warnings)
    if not rec["name"]:
        return None
    starters, finishers = rec["startedBy"], rec["finishedBy"]
    givers = sorted(n for n in starters[1] if npc_entry(n))
    item = None
    if not any(starters[1]) and starters[3]:
        # Started by a looted item. The fixed place to go is whoever takes the quest.
        item = item_names.get(starters[3][0])
        givers = sorted(n for n in finishers[1] if npc_entry(n)) if item else []
    if not givers:
        return None

    races = rec["requiredRaces"] or 0
    side = "A" if races and not races & RACES_H else "H" if races and not races & RACES_A else None
    if races and races not in (RACES_A, RACES_H, RACES_A | RACES_H):
        # Covers Classic masks without the Skyborne bits too; only report real race limits.
        classic = races & 255
        if classic not in (RACES_A & 255, RACES_H & 255, 255):
            warnings.append(f"quest {quest_id} {rec['name']}: limited to race mask {races}; only the side is kept")
    classes = rec["requiredClasses"] or 0
    skill = id_list(rec["requiredSkill"])
    min_rep = id_list(rec["requiredMinRep"])
    group, single = id_list(rec["preQuestGroup"]), id_list(rec["preQuestSingle"])
    before = []
    for pre in group or single:
        name = quest_record(abs(pre), q, warnings)["name"]
        if name:
            before.append((abs(pre), name))
        else:
            warnings.append(f"quest {quest_id}: prerequisite {pre} has no name; left out")
    parcel = parcel_quests.get(quest_id)
    return {
        "name": rec["name"],
        "parcel": item_names.get(parcel) or (q["items_raw"].get(parcel) or {}).get(ITEM_NAME) if parcel else None,
        "level": rec["requiredLevel"] or None,
        "side": side,
        "classes": classes if classes and classes not in CLASSES_SIDE else None,
        "skill": (skill[0], skill[1]) if len(skill) == 2 else None,
        "spec": rec["requiredSpecialization"] or None,
        "rep": ({"faction": min_rep[0], "reaction": next(r for v, r in REP_THRESHOLDS if min_rep[1] >= v)}
                if len(min_rep) == 2 and min_rep[1] >= 0 else None),
        "before": before,
        "beforeAll": bool(group) and len(before) > 1,
        "excludes": sorted(id_list(rec["exclusiveTo"])),
        "repeatable": bool((rec["specialFlags"] or 0) & QUEST_REPEATABLE),
        "event": HOLIDAY_PARCELS.get(parcel) or EVENT_SORTS.get(rec["zoneOrSort"]),
        "item": item,
        "givers": givers,
    }


def normalize_faction(value):
    if not isinstance(value, str) or not value:
        return None
    has_a, has_h = "A" in value, "H" in value
    return "AH" if has_a and has_h else "A" if has_a else "H" if has_h else None


# --------------------------------------------------------------------------------------
# Build
# --------------------------------------------------------------------------------------

def r3(v):
    return round(v + 0.0, 3)


def dungeon_for_area(area, q):
    """Key of the dungeons.lua entry an area belongs to: direct, listed alias, or subzone parents."""
    seen = set()
    while isinstance(area, int) and area not in seen:
        seen.add(area)
        if area in q["dungeons"]:
            return area
        if area in q["dungeon_alias"]:
            return q["dungeon_alias"][area]
        area = q["subzones"].get(area)
    return None


def dungeon_entrances(dkey, q, valid_uimaps):
    """Entrance points [(uiMapID, x, y)] of a dungeon on outdoor zone maps.

    An entry flagged as not converted to Forever coordinates falls back to a trusted entry with
    the same name (Stratholme - The Gauntlet uses Stratholme's converted entrances)."""
    d = q["dungeons"][dkey]
    entries = [d] if d["trusted"] else [e for _, e in sorted(q["dungeons"].items())
                                        if e["name"] == d["name"] and e["trusted"]]
    out = set()
    for e in entries:
        for area, x, y in e["entrances"]:
            m = q["area_to_uimap"].get(area)
            if m in valid_uimaps and 0 <= x <= 100 and 0 <= y <= 100:
                out.add((m, r3(x / 100.0), r3(y / 100.0)))
    return sorted(out)


def locate_npc(rec, q, valid_uimaps, stats):
    """Where to pin an NPC: (spawns, instance name or None).

    Outdoor spawns on a real Forever zone map win. Otherwise an NPC whose spawns (or, with no
    spawns at all, whose zoneID) lie in a dungeon gets that dungeon's entrance(s)."""
    outdoor, inst = set(), collections.Counter()
    for area, points in rec["spawns"].items():
        dkey = dungeon_for_area(area, q)
        uimap = q["area_to_uimap"].get(area)
        for x, y in points:
            if dkey is not None:
                inst[dkey] += 1
            elif (x, y) == (-1, -1):
                stats["sentinel_outside_dungeon"] += 1
            elif not uimap or uimap not in valid_uimaps:
                stats["unmapped"] += 1
                stats["unmapped_areas"][area] += 1
            elif not (0 <= x <= 100 and 0 <= y <= 100):
                stats["out_of_range"] += 1
            else:
                outdoor.add((uimap, r3(x / 100.0), r3(y / 100.0)))
    if outdoor:
        stats["instance"] += sum(inst.values())
        return sorted(outdoor), None
    dkey = min(inst, key=lambda k: (-inst[k], k)) if inst else None
    if dkey is None and not any(rec["spawns"].values()) and rec["zone"]:
        dkey = dungeon_for_area(rec["zone"], q)
    if dkey is None:
        return [], None
    entrances = dungeon_entrances(dkey, q, valid_uimaps)
    if not entrances:
        stats["instance_no_entrance"][q["dungeons"][dkey]["name"]] += 1
        return [], None
    return entrances, q["dungeons"][dkey]["name"]


def classify_wide_drop(droppers, entries):
    """More than DROPS_MAX located droppers: (zoneDrop points, droppers used) or (None, all droppers).

    Droppers are grouped by place: an instance counts once whatever its number of entrances,
    an outdoor dropper counts in each zone map it spawns on. Places holding at least
    ZONE_SHARE_MIN of the droppers are main places. At most ZONE_DROP_MAX_ZONES main places that
    together cover ZONE_COVER_MIN of the droppers make a zone drop; anything wider is a world
    drop. A zone drop has one point per zone map: the centroid of the main-place droppers' spawn
    points there (an instance's points are its entrances).

    Dungeon drops come first: if every place is an instance and there are at most
    DUNGEON_DROP_MAX_INSTANCES of them, the zone drop has one point per entrance of each
    instance, carrying the instance name as a 4th element."""
    places = collections.defaultdict(set)
    for n in droppers:
        e = entries[n]
        if e["instance"]:
            places[("instance", e["instance"])].add(n)
        else:
            for m in {s[0] for s in e["spawns"]}:
                places[("zone", m)].add(n)
    if all(kind == "instance" for kind, _ in places) and len(places) <= DUNGEON_DROP_MAX_INSTANCES:
        points = set()
        for _, name in places:
            n = min(places[("instance", name)])
            points.update((m, x, y, name) for m, x, y in entries[n]["spawns"])
        return sorted(points, key=lambda p: (p[3], p[0], p[1], p[2])), droppers
    total = len(droppers)
    main = sorted((p for p, ns in places.items() if len(ns) / total >= ZONE_SHARE_MIN),
                  key=lambda p: (-len(places[p]), str(p)))
    covered = set().union(*(places[p] for p in main)) if main else set()
    if not main or len(main) > ZONE_DROP_MAX_ZONES or len(covered) / total < ZONE_COVER_MIN:
        return None, droppers
    points = collections.defaultdict(list)
    for kind, key in main:
        for n in sorted(places[(kind, key)]):
            for m, x, y in entries[n]["spawns"]:
                if kind == "instance" or m == key:
                    points[m].append((x, y))
    zone_drop = [(m, r3(sum(x for x, _ in pts) / len(pts)), r3(sum(y for _, y in pts) / len(pts)))
                 for m, pts in sorted(points.items())]
    return zone_drop, sorted(covered)


def load_overrides(path):
    if not path or not os.path.isfile(path):
        return {"vendors": {}}
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def build(args):
    workdir = os.path.abspath(args.workdir)
    if not os.path.isdir(workdir):
        sys.exit(f"work directory {workdir} does not exist; create an empty one first")
    if os.path.commonpath([workdir, REPO]) == REPO:
        sys.exit("the work directory must be outside the repo")

    warnings = []
    build_id = resolve_build(workdir, args.build, args.refresh)
    sha = resolve_questiedb(workdir, args.questiedb_ref, args.refresh)
    log(f"client build {build_id}, QuestieDB {sha}")

    wago_dir = os.path.join(workdir, "wago", build_id)
    for table in WAGO_TABLES:
        fetch_cached(WAGO_CSV_URL.format(table=table, build=build_id), os.path.join(wago_dir, table + ".csv"), args.refresh)
    qdir = os.path.join(workdir, "questiedb", sha)
    for path in QDB_FILES:
        fetch_cached(QDB_RAW_URL.format(sha=sha, path=path), os.path.join(qdir, *path.split("/")), args.refresh)

    client = load_client_data(wago_dir)
    _, _, _, _, skill_lines, faction_names, uimaps = client
    catalog, no_spell = build_recipe_catalog(client, warnings)
    q = load_questiedb(qdir, warnings)
    raid_names, instance_types = load_raid_names(wago_dir, q["dungeons"], warnings)
    overrides = load_overrides(args.overrides)
    valid_uimaps = {i for i, r in uimaps.items() if int(r["Type"]) in OUTDOOR_UIMAP_TYPES}

    # Camp vendors from the overrides file: {npcID: {...}}
    camp = {int(k): v for k, v in overrides.get("vendors", {}).items()}
    camp_items = collections.defaultdict(dict)  # itemID -> {npcID: offer}
    for npc_id, v in camp.items():
        for item_id, offer in v.get("items", {}).items():
            camp_items[int(item_id)][npc_id] = offer

    stats = {"instance": 0, "unmapped": 0, "out_of_range": 0, "sentinel_outside_dungeon": 0,
             "unmapped_areas": collections.Counter(), "instance_no_entrance": collections.Counter()}
    npc_cache = {}

    def npc_entry(npc_id):
        if npc_id in npc_cache:
            return npc_cache[npc_id]
        rec = npc_record(npc_id, q, warnings)
        ov = camp.get(npc_id, {})
        spawns, instance = locate_npc(rec, q, valid_uimaps, stats)
        spawn_source = "entrance" if instance else rec["spawn_layer"]
        if not spawns and ov.get("spawns"):  # fallback: Wowhead Forever NPC page, [uiMapID, x%, y%]
            spawns = sorted({(int(m), r3(x / 100.0), r3(y / 100.0)) for m, x, y in ov["spawns"]
                             if int(m) in valid_uimaps})
            spawn_source = "camp_overrides"
        entry = None
        name = ov.get("name") or rec["name"]  # camp overrides are the fresher Forever source
        if spawns and not name:
            # Some new NPCs exist in QuestieDB only as trace spawns, with no name yet.
            # Keep them under a stand-in name so their drops aren't lost. The addon
            # adds the instance to the label itself.
            name = "Unidentified mob"
        if spawns:
            entry = {
                "name": name,
                "title": ov.get("title") or rec["title"],
                "faction": normalize_faction(ov.get("faction") or rec["friendly"]),
                "spawns": spawns,
                "instance": instance,
                "camp": int(ov["repFaction"]) if ov.get("repFaction") else None,
                "raid": ("vendor" if npc_id in RAID_VENDORS else
                         "boss" if instance is None
                         and (q["npcs_raw"].get(npc_id) or {}).get(NPC_RANK) == RANK_BOSS else None),
                "event": EVENT_TITLES.get(ov.get("title") or rec["title"]),
                "spawn_source": spawn_source,
            }
        npc_cache[npc_id] = entry
        return entry

    item_names = {i: r["Display_lang"] for i, r in client[1].items()}
    parcel_quests = {quest: parcel for parcel in HOLIDAY_PARCELS for quest in item_sources(parcel, q, "questRewards")}
    quest_cache = {}

    def get_quest(quest_id):
        if quest_id not in quest_cache:
            quest_cache[quest_id] = quest_entry(quest_id, q, npc_entry, item_names, parcel_quests, warnings)
        return quest_cache[quest_id]

    recipes = {}
    used_npcs = set()
    used_quests = set()
    unlocated_quests = set()
    report = collections.Counter()
    mixed_cost = []
    rep_choice = []
    dropped = []
    for item_id in sorted(catalog):
        info = catalog[item_id]
        sources = item_vendor_sources(item_id, q)
        for npc_id in camp_items.get(item_id, {}):
            sources[npc_id] = "camp"
        vendors = sorted(n for n in sources if npc_entry(n))

        drop_sources = item_sources(item_id, q, "npcDrops")
        droppers = sorted(n for n in drop_sources if npc_entry(n))
        drops = zone_drop = None
        world_drop = False
        drop_basis = droppers  # the droppers a drop classification rests on
        if 0 < len(droppers) <= DROPS_MAX:
            drops = droppers
        elif droppers:
            zone_drop, drop_basis = classify_wide_drop(droppers, npc_cache)
            world_drop = zone_drop is None

        quest_sources = recipe_quests(item_id, q)
        quests = sorted(n for n in quest_sources if get_quest(n))
        unlocated_quests.update(n for n in quest_sources if not get_quest(n))

        if not vendors and not droppers and not quests:
            if sources or drop_sources or quest_sources:
                report["recipes_dropped_no_located_source"] += 1
                dropped.append(item_id)
            continue
        confirmed = (all(sources[n] in ("forever", "camp") for n in vendors)
                     and all(drop_sources[n] == "forever" for n in drop_basis)
                     and all(quest_sources[n] == "forever" for n in quests))

        offers = {n: camp_items[item_id][n] for n in vendors if n in camp_items.get(item_id, {})}
        others = [n for n in vendors if n not in offers]
        cost = None
        if others:
            if info["buyPrice"] > 0:
                cost = {"copper": info["buyPrice"]}
            if offers and any("currency" in (o.get("cost") or {}) for o in offers.values()):
                mixed_cost.append(item_id)
        elif offers:
            costs = sorted({json.dumps(o["cost"], sort_keys=True) for o in offers.values() if o.get("cost")})
            if costs:
                cost = json.loads(costs[0])
                if len(costs) > 1:
                    warnings.append(f"item {item_id}: camp vendors disagree on cost {costs}; using {costs[0]}")
                if "copper" in cost and info["buyPrice"] > 0:
                    # Wowhead shows a reputation-discounted price; the contract wants the base price.
                    cost = {"copper": info["buyPrice"]}

        # rep: item-level requirement, applies to every character.
        # sideRep: camp vendor gates, per player side ("H"/"A"). Each camp gates on its own
        # faction, so a recipe sold at both camps needs a different faction per side.
        rep = None
        side_rep = None
        if info["minFaction"] > 0:
            rep = {"faction": info["minFaction"], "reaction": info["minReputation"] + 1}
        elif offers and not others:
            by_side, ungated_sides = {}, set()
            for n, o in sorted(offers.items()):
                side = camp[n].get("faction")
                if o.get("rep"):
                    cand = {"faction": int(camp[n]["repFaction"]), "reaction": int(o["rep"])}
                    prev = by_side.get(side)
                    if prev is None or cand["reaction"] < prev["reaction"]:
                        by_side[side] = cand
                else:
                    ungated_sides.add(side)
            for side in ungated_sides:  # an ungated vendor on that side means no requirement there
                by_side.pop(side, None)
            if by_side:
                side_rep = by_side
                if len(by_side) > 1:
                    rep_choice.append(item_id)

        recipes[item_id] = {
            "name": info["name"],
            "spell": info["spell"],
            "skillLine": info["skillLine"],
            "skill": info["skill"],
            "cost": cost,
            "rep": rep,
            "sideRep": side_rep,
            "vendors": vendors or None,
            "drops": drops,
            "zoneDrop": zone_drop,
            "worldDrop": world_drop,
            "quests": quests or None,
            "confirmed": confirmed,
        }
        used_npcs.update(vendors)
        used_npcs.update(drops or [])
        used_quests.update(quests)

    quests = {n: quest_cache[n] for n in sorted(used_quests)}
    for e in quests.values():
        used_npcs.update(e["givers"])

    professions = {sl: skill_lines[sl]["DisplayName_lang"] for sl in PROFESSION_SKILL_LINES if sl in skill_lines}
    used_factions = {r["rep"]["faction"] for r in recipes.values() if r["rep"]}
    used_factions |= {sr["faction"] for r in recipes.values() if r["sideRep"] for sr in r["sideRep"].values()}
    used_factions |= {e["rep"]["faction"] for e in quests.values() if e["rep"]}
    factions = {}
    for fid in sorted(used_factions):
        name = faction_names.get(fid)
        if not name:
            warnings.append(f"faction {fid} not in the Faction table")
            name = f"Faction {fid}"
        factions[fid] = name
    npcs = {n: npc_cache[n] for n in sorted(used_npcs)}

    crafted = load_crafted_items(wago_dir)
    items = {int(r["ID"]): r for r in load_csv(os.path.join(wago_dir, "Item.csv"))}
    for r in recipes.values():
        in_raid = (any(npcs[n]["raid"] or npcs[n]["instance"] in raid_names for n in (r["vendors"] or []) + (r["drops"] or []))
                   or any(len(p) == 4 and p[3] in raid_names for p in r["zoneDrop"] or []))
        r["classes"] = suited_classes(crafted.get(r["spell"]), items, client[1], warnings) if in_raid else None
        if RAID_VENDORS & set(r["vendors"] or []):
            found = [c for name, c in RAID_SET_CLASSES.items() if name in r["name"]]
            if len(found) == 1:
                r["classes"] = CLASS_BITS[found[0]]
            else:
                warnings.append(f"raid vendor recipe {r['name']}: no known class set; classes go by item type")

    used_instances = {e["instance"] for e in npcs.values() if e["instance"]}
    used_instances |= {p[3] for r in recipes.values() for p in r["zoneDrop"] or [] if len(p) == 4}
    generated = args.date or datetime.date.today().isoformat()
    data = {
        "meta": {"build": build_id, "generated": generated},
        "professions": professions,
        "factions": factions,
        "raids": sorted(used_instances & raid_names),
        "npcs": npcs,
        "quests": quests,
        "recipes": recipes,
    }
    lua = render_lua(data, sha)
    validate_output(lua, data)
    out = os.path.abspath(args.out)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(lua)

    # Summary
    log(f"wrote {out}: {len(recipes)} recipes, {len(npcs)} npcs, {len(quests)} quests, {len(factions)} factions, "
        f"{os.path.getsize(out) / 1024:.0f} KiB")
    by_prof = collections.defaultdict(collections.Counter)
    for r in recipes.values():
        c = by_prof[r["skillLine"]]
        c["total"] += 1
        c["confirmed" if r["confirmed"] else "assumed"] += 1
        if r["vendors"]:
            c["vendor"] += 1
            if r["cost"] is None:
                c["unknown_cost"] += 1
        elif r["drops"] or r["zoneDrop"] or r["worldDrop"]:
            c["drop_only"] += 1
        else:
            c["quest_only"] += 1
        if r["quests"]:
            c["quest"] += 1
        for kind in ("drops", "zoneDrop", "worldDrop"):
            if r[kind]:
                c[kind] += 1
        if r["zoneDrop"] and len(r["zoneDrop"][0]) == 4:
            c["dungeon_zone"] += 1
        if r["rep"] or r["sideRep"]:
            c["rep"] += 1
    log("  profession       total vendor  drops  zone world (drop-only) quest (quest-only)  confirmed assumed  vendor cost unknown")
    for sl in sorted(by_prof, key=lambda s: professions.get(s, "")):
        c = by_prof[sl]
        log(f"  {professions.get(sl, sl):15s} {c['total']:6d} {c['vendor']:6d} {c['drops']:6d} {c['zoneDrop']:5d} "
            f"{c['worldDrop']:5d} {c['drop_only']:11d} "
            f"{c['quest']:5d} {c['quest_only']:12d} {c['confirmed']:10d} {c['assumed']:7d} {c['unknown_cost']:20d}")
    log(f"drop thresholds: drops <= {DROPS_MAX} located droppers; dungeon zoneDrop (named entrance points) "
        f"if all droppers are in <= {DUNGEON_DROP_MAX_INSTANCES} instances; zoneDrop <= {ZONE_DROP_MAX_ZONES} "
        f"places each >= {ZONE_SHARE_MIN:.0%} of droppers, together >= {ZONE_COVER_MIN:.0%}; else worldDrop")
    log(f"  zoneDrop recipes with named dungeon points: {sum(c['dungeon_zone'] for c in by_prof.values())}")
    log(f"recipe items without a TriggerType 6 spell (skipped): {len(no_spell)}")
    log(f"recipes dropped, no vendor, dropper or quest giver with a location: {report['recipes_dropped_no_located_source']}")
    if unlocated_quests:
        log("quest rewards left out, no located quest giver: " + ", ".join(
            f"{n} {quest_record(n, q, [])['name']}" for n in sorted(unlocated_quests)))
    dropped_sources = collections.Counter()
    for item_id in dropped:
        for n in list(item_vendor_sources(item_id, q)) + list(item_sources(item_id, q, "npcDrops")):
            dropped_sources[(n, npc_record(n, q, [])["name"])] += 1
    if dropped_sources:
        log("  their NPCs: " + ", ".join(f"{n} {name} x{c}" for (n, name), c in sorted(dropped_sources.items())))
    instance_npcs = collections.Counter(npcs[n]["instance"] for n in npcs if npcs[n]["instance"])
    log(f"instance NPCs mapped to entrances: {sum(instance_npcs.values())} in {len(instance_npcs)} instances; "
        f"instance NPCs without a usable entrance: {sum(stats['instance_no_entrance'].values())}"
        + (f" {dict(stats['instance_no_entrance'])}" if stats["instance_no_entrance"] else ""))
    referenced = {n for iid in catalog for n in list(item_vendor_sources(iid, q))
                  + list(item_sources(iid, q, "npcDrops")) + list(camp_items.get(iid, {}))}
    log(f"referenced vendor/dropper NPCs without any location (left out): "
        f"{sum(1 for n in referenced if not npc_entry(n))} of {len(referenced)}")
    log("instance types (1 dungeon, 2 raid): " + ", ".join(
        f"{n} {'/'.join(sorted(map(str, instance_types[n])))}" for n in sorted(used_instances)))
    log(f"raid recipes limited to some classes: {sum(1 for r in recipes.values() if r['classes'])}")
    log("outdoor raid NPCs: " + ", ".join(f"{n} {e['name']} ({e['raid']})" for n, e in npcs.items() if e["raid"]))
    log("holiday NPCs: " + ", ".join(f"{n} {e['name']} ({e['event']})" for n, e in npcs.items() if e["event"]))
    log(f"trade-camp NPCs with camp set: {sum(1 for n in npcs if npcs[n]['camp'])}")
    spawn_sources = collections.Counter(npcs[n]["spawn_source"] for n in npcs)
    log("npc spawns taken from: " + ", ".join(f"{k} {v}" for k, v in sorted(spawn_sources.items())))
    log(f"spawn points skipped: inside an instance {stats['instance']}, unmapped area {stats['unmapped']}, "
        f"out of range {stats['out_of_range']}, instance sentinel outside a known dungeon "
        f"{stats['sentinel_outside_dungeon']}")
    if stats["unmapped_areas"]:
        log("  unmapped areas: " + ", ".join(f"{a}x{n}" for a, n in stats["unmapped_areas"].most_common(15)))
    if mixed_cost:
        log(f"recipes sold for Merchant's Favor at a camp and for gold elsewhere (cost = gold): {len(mixed_cost)} {mixed_cost[:20]}")
    if rep_choice:
        log(f"recipes gated at both camps (sideRep has an entry per side): {len(rep_choice)}")
    for w in warnings:
        log("warning: " + w)
    if args.stats:
        with open(args.stats, "w", encoding="utf-8") as f:
            json.dump({"by_profession": {professions.get(k, str(k)): dict(v) for k, v in by_prof.items()},
                       "no_spell_items": no_spell, "mixed_cost": mixed_cost, "rep_both_camps": rep_choice,
                       "dropped_recipes": dropped,
                       "instance_npcs": {str(n): npcs[n]["instance"] for n in npcs if npcs[n]["instance"]},
                       "instance_no_entrance": dict(stats["instance_no_entrance"]),
                       "spawn_sources": {str(n): npcs[n]["spawn_source"] for n in npcs},
                       "unmapped_areas": dict(stats["unmapped_areas"]), "warnings": warnings}, f, indent=1)


# --------------------------------------------------------------------------------------
# Lua output
# --------------------------------------------------------------------------------------

def lua_str(s):
    out = ['"']
    for ch in s:
        o = ord(ch)
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append('\\"')
        elif ch == "\n":
            out.append("\\n")
        elif o < 32 or o == 127:
            out.append(f"\\{o:03d}")
        else:
            out.append(ch)  # UTF-8 passes through unchanged; Lua 5.1 strings are bytes
    out.append('"')
    return "".join(out)


def lua_num(v):
    if isinstance(v, bool):
        raise TypeError("bool is not a number")
    if isinstance(v, int):
        return str(v)
    s = f"{round(v, 3):.3f}".rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def lua_points(points):
    """{ { uiMapID, x, y }, ... }; a point may carry a 4th element, an instance name."""
    out = []
    for p in points:
        fields = [str(p[0]), lua_num(p[1]), lua_num(p[2])] + [lua_str(s) for s in p[3:]]
        out.append("{ " + ", ".join(fields) + " }")
    return "{ " + ", ".join(out) + " }"


def render_lua(data, sha):
    L = []
    w = L.append
    w("-- GENERATED by tools/build_data.py. Do not edit.")
    w(f"-- Sources: wago.tools DB2 (wowf {data['meta']['build']}), QuestieDB {sha} (Forever),")
    w("-- tools/camp_overrides.json (Wowhead Forever trade-camp vendor pages).")
    w("local _, ns = ...")
    w("ns.Data = {")
    w("  meta = {")
    w(f"    build = {lua_str(data['meta']['build'])},")
    w(f"    generated = {lua_str(data['meta']['generated'])},")
    w("  },")
    w("  professions = {")
    for k in sorted(data["professions"]):
        w(f"    [{k}] = {lua_str(data['professions'][k])},")
    w("  },")
    w("  factions = {")
    for k in sorted(data["factions"]):
        w(f"    [{k}] = {lua_str(data['factions'][k])},")
    w("  },")
    w("  raids = {")
    for name in data["raids"]:
        w(f"    [{lua_str(name)}] = true,")
    w("  },")
    w("  npcs = {")
    for k in sorted(data["npcs"]):
        n = data["npcs"][k]
        parts = [f"name = {lua_str(n['name'])}"]
        if n.get("title"):
            parts.append(f"title = {lua_str(n['title'])}")
        if n.get("faction"):
            parts.append(f"faction = {lua_str(n['faction'])}")
        if n.get("instance"):
            parts.append(f"instance = {lua_str(n['instance'])}")
        if n.get("raid"):
            parts.append(f"raid = {lua_str(n['raid'])}")
        if n.get("event"):
            parts.append(f"event = {lua_str(n['event'])}")
        parts.append(f"spawns = {lua_points(n['spawns'])}")
        if n.get("camp"):
            parts.append(f"camp = {int(n['camp'])}")
        w(f"    [{k}] = {{ {', '.join(parts)} }},")
    w("  },")
    w("  quests = {")
    for k in sorted(data["quests"]):
        e = data["quests"][k]
        parts = [f"name = {lua_str(e['name'])}"]
        for key in ("level", "classes", "spec"):
            if e[key]:
                parts.append(f"{key} = {int(e[key])}")
        for key in ("side", "event", "item", "parcel"):
            if e[key]:
                parts.append(f"{key} = {lua_str(e[key])}")
        if e["skill"]:
            parts.append(f"skill = {{ {e['skill'][0]}, {e['skill'][1]} }}")
        if e["rep"]:
            parts.append(f"rep = {{ faction = {e['rep']['faction']}, reaction = {e['rep']['reaction']} }}")
        if e["before"]:
            parts.append("before = { " + ", ".join(f"{{ {i}, {lua_str(n)} }}" for i, n in e["before"]) + " }")
        if e["excludes"]:
            parts.append(f"excludes = {{ {', '.join(map(str, e['excludes']))} }}")
        for key in ("beforeAll", "repeatable"):
            if e[key]:
                parts.append(f"{key} = true")
        parts.append(f"givers = {{ {', '.join(map(str, e['givers']))} }}")
        w(f"    [{k}] = {{ {', '.join(parts)} }},")
    w("  },")
    w("  recipes = {")
    for k in sorted(data["recipes"]):
        r = data["recipes"][k]
        parts = [f"name = {lua_str(r['name'])}", f"spell = {r['spell']}", f"skillLine = {r['skillLine']}",
                 f"skill = {r['skill']}"]
        c = r["cost"]
        if c and "currency" in c:
            parts.append(f"cost = {{ currency = {int(c['currency'])}, amount = {int(c['amount'])} }}")
        elif c and "copper" in c:
            parts.append(f"cost = {{ copper = {int(c['copper'])} }}")
        if r["rep"]:
            parts.append(f"rep = {{ faction = {r['rep']['faction']}, reaction = {r['rep']['reaction']} }}")
        if r["sideRep"]:
            sides = ", ".join(f"{s} = {{ faction = {v['faction']}, reaction = {v['reaction']} }}"
                              for s, v in sorted(r["sideRep"].items()))
            parts.append(f"sideRep = {{ {sides} }}")
        if r["vendors"]:
            parts.append(f"vendors = {{ {', '.join(str(v) for v in r['vendors'])} }}")
        if r["drops"]:
            parts.append(f"drops = {{ {', '.join(str(v) for v in r['drops'])} }}")
        if r["zoneDrop"]:
            parts.append(f"zoneDrop = {lua_points(r['zoneDrop'])}")
        if r["worldDrop"]:
            parts.append("worldDrop = true")
        if r["quests"]:
            parts.append(f"quests = {{ {', '.join(str(v) for v in r['quests'])} }}")
        if r["classes"]:
            parts.append(f"classes = {r['classes']}")
        parts.append(f"confirmed = {'true' if r['confirmed'] else 'false'}")
        w(f"    [{k}] = {{ {', '.join(parts)} }},")
    w("  },")
    w("}")
    return "\n".join(L) + "\n"


# --------------------------------------------------------------------------------------
# Wowhead camp import: browser extracts -> tools/camp_overrides.json
# --------------------------------------------------------------------------------------

# The two Forever trade camps and their profession vendors.
CAMPS = {
    2587: {"name": "Durotar Supply and Logistics", "side": "H",
           "npcs": [248196, 248197, 248198, 248199, 248200, 248201, 248202]},
    2586: {"name": "Azeroth Commerce Authority", "side": "A",
           "npcs": [256729, 256730, 256731, 256732, 256733, 256734, 256735]},
}
REACTIONS = {"Hated": 1, "Hostile": 2, "Unfriendly": 3, "Neutral": 4, "Friendly": 5, "Honored": 6,
             "Revered": 7, "Exalted": 8}


def wowhead_cost(cost, where):
    """Wowhead listview cost [[money, [[currencyID, n], ...], [[itemID, n], ...]]] -> contract cost."""
    money, currencies, items = (list(cost[0]) + [0, [], []])[:3] if cost else (0, [], [])
    if items or len(currencies) > 1 or (money and currencies):
        raise ValueError(f"{where}: cost {cost} does not fit the contract")
    if currencies:
        return {"currency": int(currencies[0][0]), "amount": int(currencies[0][1])}
    if money:
        return {"copper": int(money)}
    return None


def import_wowhead(src_dir, out_path):
    """Convert wh-npc-<id>.json browser extracts (see tools/README.md) into the overrides file."""
    vendors = {}
    for rep_faction, camp in sorted(CAMPS.items()):
        for npc_id in camp["npcs"]:
            path = os.path.join(src_dir, f"wh-npc-{npc_id}.json")
            if not os.path.isfile(path):
                log(f"missing {path}; vendor {npc_id} gets no Wowhead data")
                continue
            page = json.loads(read_text(path))
            if isinstance(page, str):  # the browser tool saves a JSON-encoded string
                page = json.loads(page)
            m = re.fullmatch(r"\s*(.*?)\s*(?:<(.*)>)?\s*", page.get("heading") or "")
            spawns = []
            for groups in (page.get("mapper") or {}).values():
                for g in groups:
                    spawns.extend([int(g["uiMapId"]), float(x), float(y)] for x, y in g["coords"])
            items = {}
            for row in page["recipes"]:
                offer = {"cost": wowhead_cost(row["cost"], f"npc {npc_id} item {row['id']}")}
                for text in row.get("conditions") or []:
                    cm = re.fullmatch(r"Requires (\w+) with this faction\.", text)
                    if not cm or cm.group(1) not in REACTIONS:
                        raise ValueError(f"npc {npc_id} item {row['id']}: unknown condition {text!r}")
                    offer["rep"] = REACTIONS[cm.group(1)]
                items[str(row["id"])] = offer
            vendors[str(npc_id)] = {
                "name": m.group(1), "title": m.group(2), "faction": camp["side"], "repFaction": rep_faction,
                "url": page.get("url"), "spawns": spawns, "items": items,
            }
    doc = {
        "about": ("Trade-camp vendor data an agent read from Wowhead Forever NPC pages in a browser (listview 'sells' "
                  "and g_mapperData). cost: Wowhead price (gold prices are reputation-discounted; "
                  "build_data.py uses ItemSparse.BuyPrice for those). rep: reaction (5 Friendly, 6 Honored) "
                  "from 'Requires <Standing> with this faction.', where the faction is the vendor's camp "
                  "(repFaction). spawns: [uiMapID, x%, y%]. Regenerate with build_data.py --import-wowhead."),
        "collected": datetime.date.today().isoformat(),
        "camps": {str(k): v["name"] for k, v in sorted(CAMPS.items())},
        "vendors": vendors,
    }
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(dump_overrides(doc))
    log(f"wrote {out_path}: {len(vendors)} vendors, {sum(len(v['items']) for v in vendors.values())} offers")


def dump_overrides(doc):
    """JSON with one item offer per line, so diffs stay readable."""
    out = ["{"]
    for key in ("about", "collected", "camps"):
        out.append(f"  {json.dumps(key)}: {json.dumps(doc[key], ensure_ascii=False)},")
    out.append('  "vendors": {')
    vkeys = sorted(doc["vendors"], key=int)
    for vi, vk in enumerate(vkeys):
        v = doc["vendors"][vk]
        out.append(f"    {json.dumps(vk)}: {{")
        for key in ("name", "title", "faction", "repFaction", "url", "spawns"):
            out.append(f"      {json.dumps(key)}: {json.dumps(v[key], ensure_ascii=False)},")
        out.append('      "items": {')
        ikeys = sorted(v["items"], key=int)
        for ii, ik in enumerate(ikeys):
            comma = "," if ii < len(ikeys) - 1 else ""
            out.append(f"        {json.dumps(ik)}: {json.dumps(v['items'][ik], sort_keys=True)}{comma}")
        out.append("      }")
        out.append("    }" + ("," if vi < len(vkeys) - 1 else ""))
    out.append("  }")
    out.append("}")
    return "\n".join(out) + "\n"


def valid_points(t, named_ok=False):
    """A non-empty dense Lua list of { uiMapID, x, y } with x and y in 0..1. With named_ok, a point
    may have a 4th element, a non-empty instance name."""
    pts = lua_array(t)
    if not pts or len(pts) != len(t):
        return False
    for p in pts:
        c = lua_array(p)
        if len(c) != len(p) or len(c) not in ((3, 4) if named_ok else (3,)):
            return False
        if not isinstance(c[0], int) or not all(
                isinstance(v, (int, float)) and not isinstance(v, bool) and 0 <= v <= 1 for v in c[1:3]):
            return False
        if len(c) == 4 and not (isinstance(c[3], str) and c[3]):
            return False
    return True


def validate_output(lua, data):
    """Re-parse the rendered Lua and check it round-trips and keeps the contract's invariants."""
    m = re.search(r"^ns\.Data = ", lua, re.M)
    p = LuaParser(lua, m.end())
    parsed = p.parse_table()
    if p.tok[0] != "eof":
        raise AssertionError("trailing content after ns.Data")
    problems = []
    if set(parsed) != {"meta", "professions", "factions", "raids", "npcs", "quests", "recipes"}:
        problems.append(f"top-level keys {sorted(map(str, parsed))}")
    if parsed["meta"] != data["meta"]:
        problems.append("meta does not round-trip")
    npcs, recipes = parsed["npcs"], parsed["recipes"]
    if set(parsed["raids"]) != set(data["raids"]) or not parsed["raids"]:
        problems.append(f"raids {sorted(parsed['raids'])}")
    if len(npcs) != len(data["npcs"]) or len(recipes) != len(data["recipes"]):
        problems.append("npc/recipe counts do not round-trip")
    for nid, n in npcs.items():
        if n["name"] != data["npcs"][nid]["name"] or n.get("title") != data["npcs"][nid]["title"]:
            problems.append(f"npc {nid} strings do not round-trip")
        if n.get("faction") not in (None, "A", "H", "AH"):
            problems.append(f"npc {nid} faction {n.get('faction')!r}")
        if not valid_points(n["spawns"]):
            problems.append(f"npc {nid} spawns {n['spawns']}")
        if "instance" in n and not (isinstance(n["instance"], str) and n["instance"]):
            problems.append(f"npc {nid} instance {n['instance']!r}")
        if "camp" in n and n["camp"] not in (2586, 2587):
            problems.append(f"npc {nid} camp {n['camp']!r}")
    referenced = set()
    quests, used_quests = parsed["quests"], set()
    if len(quests) != len(data["quests"]):
        problems.append("quest count does not round-trip")
    for qid, e in quests.items():
        givers = lua_array(e["givers"])
        if not givers or any(n not in npcs for n in givers):
            problems.append(f"quest {qid} givers {givers}")
        referenced.update(givers)
        if e["name"] != data["quests"][qid]["name"] or e.get("side") not in (None, "A", "H"):
            problems.append(f"quest {qid} name/side")
        if "skill" in e and (len(e["skill"]) != 2 or e["skill"][1] not in parsed["professions"]):
            problems.append(f"quest {qid} skill {e['skill']}")
        if "rep" in e and (e["rep"]["faction"] not in parsed["factions"] or not 1 <= e["rep"]["reaction"] <= 8):
            problems.append(f"quest {qid} rep {e['rep']}")
    for iid, r in recipes.items():
        if r["name"] != data["recipes"][iid]["name"]:
            problems.append(f"recipe {iid} name does not round-trip")
        if r["skillLine"] not in parsed["professions"]:
            problems.append(f"recipe {iid} skillLine {r['skillLine']} not in professions")
        kinds = [k for k in ("drops", "zoneDrop", "worldDrop") if k in r]
        if "vendors" not in r and "quests" not in r and not kinds:
            problems.append(f"recipe {iid} has no source")
        if len(kinds) > 1:
            problems.append(f"recipe {iid} has more than one drop kind {kinds}")
        for key in ("vendors", "drops"):
            if key in r:
                ids = lua_array(r[key])
                if not ids or len(ids) != len(r[key]) or any(v not in npcs for v in ids):
                    problems.append(f"recipe {iid} {key} {ids}")
                referenced.update(ids)
        if "classes" in r and not (isinstance(r["classes"], int) and 0 < r["classes"] < CLASSES_ALL
                                   and r["classes"] & ~CLASSES_ALL == 0):
            problems.append(f"recipe {iid} classes {r['classes']}")
        if "quests" in r:
            ids = lua_array(r["quests"])
            if not ids or any(v not in quests for v in ids):
                problems.append(f"recipe {iid} quests {ids}")
            used_quests.update(ids)
        if "drops" in r and len(lua_array(r["drops"])) > DROPS_MAX:
            problems.append(f"recipe {iid} lists more than {DROPS_MAX} droppers")
        if "zoneDrop" in r:
            # Unnamed points: one per zone map. Named (dungeon) points: one per entrance and instance.
            pts = [tuple(lua_array(p)) for p in lua_array(r["zoneDrop"])]
            maps = [p[0] for p in pts if len(p) == 3]
            if (not valid_points(r["zoneDrop"], named_ok=True) or len(set(maps)) != len(maps)
                    or len(set(pts)) != len(pts)):
                problems.append(f"recipe {iid} zoneDrop {r['zoneDrop']}")
        if "worldDrop" in r and r["worldDrop"] is not True:
            problems.append(f"recipe {iid} worldDrop {r['worldDrop']!r}")
        if "rep" in r and (r["rep"]["faction"] not in parsed["factions"] or not 1 <= r["rep"]["reaction"] <= 8):
            problems.append(f"recipe {iid} rep {r['rep']}")
        if "sideRep" in r:
            sr = r["sideRep"]
            if not sr or not set(sr) <= {"A", "H"} or any(
                    v["faction"] not in parsed["factions"] or not 1 <= v["reaction"] <= 8 for v in sr.values()):
                problems.append(f"recipe {iid} sideRep {sr}")
        cost = r.get("cost")
        if cost is not None and set(cost) not in ({"copper"}, {"currency", "amount"}):
            problems.append(f"recipe {iid} cost {cost}")
        if not isinstance(r["confirmed"], bool) or not isinstance(r["spell"], int):
            problems.append(f"recipe {iid} spell/confirmed")
    if set(quests) != used_quests:
        problems.append(f"quests not referenced by any recipe: {sorted(set(quests) - used_quests)[:10]}")
    orphans = set(npcs) - referenced
    if orphans:
        problems.append(f"npcs not referenced by any recipe: {sorted(orphans)[:10]}")
    if problems:
        raise AssertionError("generated Data.lua failed validation:\n  " + "\n  ".join(problems[:20]))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("workdir", nargs="?", help="existing download/cache directory outside the repo")
    ap.add_argument("--import-wowhead", metavar="DIR",
                    help="only convert wh-npc-<id>.json browser extracts in DIR into --overrides, then exit")
    ap.add_argument("--build", help="wowf client build, e.g. 1.60.1.71139 (default: latest on wago.tools)")
    ap.add_argument("--questiedb-ref", default="master",
                    help="QuestieDB commit SHA or branch (default: master, resolved to a SHA)")
    ap.add_argument("--overrides", default=DEFAULT_OVERRIDES, help="camp overrides JSON (default: tools/camp_overrides.json)")
    ap.add_argument("--out", default=DEFAULT_OUT, help="output Lua file (default: SaneRecipeTracker/Data.lua)")
    ap.add_argument("--date", help="value for meta.generated (default: today)")
    ap.add_argument("--refresh", action="store_true", help="download cached files again")
    ap.add_argument("--stats", help="optional path for a JSON build report")
    args = ap.parse_args(argv)
    if args.import_wowhead:
        import_wowhead(args.import_wowhead, args.overrides)
        return
    if not args.workdir:
        ap.error("workdir is required")
    build(args)


if __name__ == "__main__":
    main()
