#!/usr/bin/env python3
"""Generate bundled recipe facts for the pinned Forever client (stdlib only)."""

import argparse
import math
import re
import sys
import urllib.error
from collections import Counter, defaultdict

from gen_thresholds import (
    BUILD,
    CREATE_ITEM,
    DUMMY,
    ENCHANT_ITEM,
    ITEM_DEPRECATED,
    LEARN_SPELL,
    RANK_SKILL,
    ROOT,
    SKILL,
    SKILL_STEP,
    SOURCE_DATE,
    TELEPORT_UNITS,
    TRANS_DOOR,
    db2,
    professions,
    scroll_requirements,
)

OUTPUT = ROOT / "Data" / "Recipes.lua"
THRESHOLDS = ROOT / "Data" / "Thresholds.lua"
THRESHOLD_ROW = re.compile(r"\s*\[(\d+)\] = \{ \d+, \d+, \d+, \d+ \},(?: --.*)?")
YIELD_MODIFIERS = (
    "EffectRealPointsPerLevel",
    "EffectPointsPerResource",
    "Coefficient",
    "ResourceCoefficient",
    "ScalingClass",
    "EffectTriggerSpell",
)
APPLY_AURA = 6
MOD_SKILL = 30  # EffectAura: the buff raises a skill line, named by its misc value
ENCHANT_ITEM_TEMPORARY = 54  # a sharpening stone, oil or lure on a held item
UNIT_CASTER = 1  # ImplicitTarget: the one using the item
ON_USE = 0  # ItemEffect TriggerType: the item's "Use:" line
# Forever's Well Fed buffs also carry this XP bonus, a separate spell the meal triggers. It describes no
# stat or skill, so the buff's own first aura is the one that names its row.
XP_BONUS = 1243969
# AuraInterruptFlags_0 bit: the aura ends when its holder stands up. Eating and drinking restore health and
# mana that way; a buff such as Well Fed, which the meal triggers, has no such flag.
NOT_SEATED = 0x40000


def threshold_ids():
    content = THRESHOLDS.read_text(encoding="utf-8")
    if f"wow_classic_beta {BUILD}," not in content:
        raise ValueError("Thresholds.lua build differs; run gen_thresholds.py first")
    ids = set()
    for line in content.splitlines():
        if not line.lstrip().startswith("["):
            continue
        match = THRESHOLD_ROW.fullmatch(line)
        if not match or int(match[1]) in ids:
            raise ValueError(f"Invalid/duplicate Thresholds.lua row: {line}")
        ids.add(int(match[1]))
    if not ids:
        raise ValueError("No recipe IDs in Thresholds.lua")
    return ids


def put_unique(table, key, value, label):
    if key in table and table[key] != value:
        raise ValueError(f"Conflicting {label} for {key}: {table[key]!r} / {value!r}")
    table[key] = value


# Every profession each recipe belongs to. A few recipes are taught by two
# professions; they keep a trainer-name mapping in each but no RecipeData row,
# since the runtime keys a recipe to a single profession.
def memberships(ids, ability_rows, skill_rows):
    skills, selected, _ = professions(skill_rows)
    result = defaultdict(set)
    for row in ability_rows:
        spell, sid = int(row["Spell"]), int(row["SkillLine"])
        if spell not in ids or sid not in selected:
            continue
        seen = set()
        while True:
            if sid in seen or sid not in skills:
                raise ValueError(f"Missing/cyclic SkillLine parent for recipe {spell}: {sid}")
            seen.add(sid)
            parent = int(skills[sid]["ParentSkillLineID"])
            if parent not in selected:
                break
            sid = parent
        result[spell].add(sid)
    missing = ids - result.keys()
    if missing:
        raise ValueError(f"Threshold recipes without a profession: {sorted(missing)}")
    return result


def reagents_by_spell(ids, rows):
    result = {}
    for row in rows:
        spell = int(row["SpellID"])
        if spell not in ids:
            continue
        reagents, unresolved = Counter(), False
        for slot in range(8):
            item, quantity = int(row[f"Reagent_{slot}"]), int(row[f"ReagentCount_{slot}"])
            if item < 0:
                unresolved = True  # Non-item/sentinel reagent: never treat it as free.
            elif quantity == 0:
                continue  # Empty slot, or a reagent the client dropped by zeroing its count (#1221).
            elif item <= 0 or quantity <= 0:
                raise ValueError(f"Recipe {spell}: contradictory reagent {item} x {quantity}")
            else:
                reagents[item] += quantity
        value = None if unresolved else tuple(sorted(reagents.items()))
        put_unique(result, spell, value, "reagents")
    return result


def cooldowns_by_spell(ids, rows):
    """[recipe spell] = cooldown in whole seconds: the longer recovery on its base-difficulty row."""
    result = {}
    for row in rows:
        if int(row["DifficultyID"]) != 0:
            continue
        spell = int(row["SpellID"])
        if spell not in ids:
            continue
        milliseconds = max(int(row["RecoveryTime"]), int(row["CategoryRecoveryTime"]))
        if milliseconds <= 0:
            continue
        seconds = milliseconds // 1000
        if seconds > 0:
            put_unique(result, spell, seconds, "cooldown")
    return result


def output_of(spell, rows):
    if not rows:
        raise ValueError(f"Recipe {spell}: no effects to resolve output")
    creates = [row for row in rows if int(row["Effect"]) == CREATE_ITEM]
    if not creates:
        # Permanent enchants may also have dummy/teleport effects; campfires
        # summon an object. No other effect is evidence of a non-item output.
        effects = {int(row["Effect"]) for row in rows}
        if effects == {TRANS_DOOR} or (ENCHANT_ITEM in effects and effects <= {DUMMY, TELEPORT_UNITS, ENCHANT_ITEM}):
            if any(int(row["EffectItemType"]) or int(row["EffectTriggerSpell"]) for row in rows):
                raise ValueError(f"Recipe {spell}: indirect item/triggered output needs review")
            return False
        raise ValueError(f"Recipe {spell}: unresolved output effects {sorted(effects)}")
    if len(creates) != 1:
        raise ValueError(f"Recipe {spell}: multiple create-item effects")
    row = creates[0]
    item = int(row["EffectItemType"])
    base, variance = float(row["EffectBasePointsF"]), float(row["Variance"])
    if (
        item <= 0
        or not math.isfinite(base)
        or not math.isfinite(variance)
        or base < 0
        or variance < 0
        or (base == 0 and variance != 0)
        or any(float(row[key]) != 0 for key in YIELD_MODIFIERS)
    ):
        raise ValueError(f"Recipe {spell}: invalid or scaled output yield")
    # BasePointsF is the centre of the yield range, not the old DB2 base-minus-one.
    # Variance is its relative full width. CREATE_ITEM clamps zero yield to one;
    # accept a random yield only when this clamp cannot change its mean.
    if variance and base * (1 - variance / 2) < 1 - 1e-6:
        raise ValueError(f"Recipe {spell}: output variance crosses the minimum yield")
    return item, max(1, base)


def root_skill(skill, parents):
    """The parent profession line a child skill line hangs off; a parent line is itself."""
    seen = set()
    while parents.get(skill, 0) != 0:
        if skill in seen:
            raise ValueError(f"Cyclic SkillLine parent for skill {skill}")
        seen.add(skill)
        skill = parents[skill]
    return skill


def rank_books(effect_rows, item_rows, item_effect_rows, effect_link_rows, profession_lines):
    """[skill line] = [(cap, item, price, required skill, required level)]: a profession rank an item teaches.

    A rank spell sets a profession's cap (SKILL or SKILL_STEP, tier in its base points); a teaching spell
    learns it (LEARN_SPELL); a book item casts the teaching spell (ItemEffect). The book's own ItemSparse
    row gives what reading it asks and its list price. A deprecated item, or one this build doesn't have,
    teaches nobody. Forever's First Aid and Cooking take Expert from a book no trainer replaces (#121).
    """
    ranks, teaches = {}, defaultdict(set)
    for row in effect_rows:
        if int(row["DifficultyID"]) != 0:
            continue
        effect, spell = int(row["Effect"]), int(row["SpellID"])
        if effect in (SKILL, SKILL_STEP):
            skill, tier = int(row["EffectMiscValue_0"]), float(row["EffectBasePointsF"])
            if skill in profession_lines and tier.is_integer() and 1 <= tier <= 4:
                put_unique(ranks, spell, (skill, int(tier) * RANK_SKILL), "rank effect")
        elif effect == LEARN_SPELL:
            teaches[spell].add(int(row["EffectTriggerSpell"]))
    casts = {int(row["ID"]): int(row["SpellID"]) for row in item_effect_rows}
    items = {int(row["ID"]): row for row in item_rows if not int(row.get("Flags_0") or 0) & ITEM_DEPRECATED}
    books = defaultdict(dict)
    for row in effect_link_rows:
        item = int(row["ItemID"])
        sparse = items.get(item)
        if sparse is None:
            continue
        for taught in teaches.get(casts.get(int(row["ItemEffectID"]), 0), ()):
            if taught not in ranks:
                continue
            skill, cap = ranks[taught]
            price, required, level = (
                int(sparse["BuyPrice"]),
                int(sparse["RequiredSkillRank"]),
                int(sparse["RequiredLevel"]),
            )
            if price < 0 or level < 0 or not 0 <= required < cap:
                raise ValueError(f"Rank book {item}: price {price}, skill {required}, level {level} for cap {cap}")
            held = books[skill].get(cap)
            # Where two books teach one rank, the one asking least, then the cheaper.
            if held is None or (required, price, item) < (held[2], held[1], held[0]):
                books[skill][cap] = (item, price, required, level)
    return {
        skill: [(cap, *book) for cap, book in sorted(caps.items())] for skill, caps in sorted(books.items()) if caps
    }


def buff_items(output_ids, item_effect_rows, effect_link_rows, effect_rows, interrupt_rows):
    """Crafted items a use consumes that leave a buff: [item] = the spell of the buff.

    A buff is an aura the use puts on the user that does not end on standing up (so not the eating or
    drinking itself), or an enchant the use puts on a held item (an armour kit, stone, oil or lure). The
    use spell's triggered spells count too: a meal's Well Fed is triggered by the meal. The spell named is the
    first one, nearest the use, that holds the buff, so the client can describe it.
    """
    effects = defaultdict(list)
    for row in effect_rows:
        if int(row["DifficultyID"]) == 0:
            effects[int(row["SpellID"])].append(row)
    seated = {
        int(row["SpellID"])
        for row in interrupt_rows
        if int(row["DifficultyID"]) == 0 and int(row["AuraInterruptFlags_0"]) & NOT_SEATED
    }

    def holds_buff(spell):
        for row in effects.get(spell, ()):
            kind = int(row["Effect"])
            if kind in (ENCHANT_ITEM, ENCHANT_ITEM_TEMPORARY):
                return True
            if kind == APPLY_AURA and int(row["ImplicitTarget_0"]) == UNIT_CASTER and spell not in seated:
                return True
        return False

    def buff_of(spell):
        queue, seen = [spell], {spell}
        while queue:
            current = queue.pop(0)
            if holds_buff(current):
                return current
            for row in effects.get(current, ()):
                triggered = int(row["EffectTriggerSpell"])
                # Only what the use does to its user leads on: a bomb's triggered spells land on its target.
                if triggered and int(row["ImplicitTarget_0"]) in (0, UNIT_CASTER) and triggered not in seen:
                    seen.add(triggered)
                    queue.append(triggered)
        return None

    uses = {
        int(row["ID"]): int(row["SpellID"])
        for row in item_effect_rows
        if int(row["TriggerType"]) == ON_USE and int(row["Charges"]) != 0
    }
    buffs = {}
    for row in sorted(effect_link_rows, key=lambda r: (int(r["ItemID"]), int(r["ItemEffectID"]))):
        item, use = int(row["ItemID"]), uses.get(int(row["ItemEffectID"]))
        if item in output_ids and use and item not in buffs:
            buff = buff_of(use)
            if buff:
                buffs[item] = buff
    return buffs


def buff_effects(spells, effect_rows, skill_parents=None):
    """[buff spell] = (aura, misc): the effect that names the buff's row.

    The first aura the spell applies, in effect order, gives the row its stat or skill: MOD_STAT's misc is
    the stat index, MOD_SKILL's the skill line. A MOD_SKILL line that hangs off a profession line is written
    as that parent (Forever's child line 2944 is Herbalism 182), so the row is named through the profession
    data the addon already carries. The XP bonus its meal also triggers describes no effect of its own, so it
    is never the row. A spell with no aura (a sharpening stone enchants a held item) has no entry and is
    named by the spell instead.
    """
    parents = skill_parents or {}
    auras = defaultdict(list)
    for row in effect_rows:
        spell = int(row["SpellID"])
        if int(row["DifficultyID"]) == 0 and int(row["Effect"]) == APPLY_AURA and spell != XP_BONUS:
            auras[spell].append(row)
    result = {}
    for spell in sorted(spells):
        for row in sorted(auras.get(spell, ()), key=lambda r: int(r["EffectIndex"])):
            if int(row["EffectTriggerSpell"]) == XP_BONUS:
                continue
            aura, misc = int(row["EffectAura"]), int(row["EffectMiscValue_0"])
            if aura == MOD_SKILL:
                misc = parents.get(misc, 0) or misc
            result[spell] = (aura, misc)
            break
    return result


def scroll_abilities(ids, item_rows, item_class_rows, item_effect_rows, effect_link_rows, effect_rows):
    """The spell required to use a recipe item, keyed by the item rather than the crafted recipe."""
    teaches = defaultdict(set)
    for row in effect_rows:
        if int(row["DifficultyID"]) == 0 and int(row["Effect"]) == LEARN_SPELL:
            teaches[int(row["SpellID"])].add(int(row["EffectTriggerSpell"]))
    casts = {int(row["ID"]): int(row["SpellID"]) for row in item_effect_rows}
    recipe_items = {int(row["ID"]) for row in item_class_rows if int(row["ClassID"]) == 9}
    abilities = {
        int(row["ID"]): int(row["RequiredAbility"])
        for row in item_rows
        if int(row["ID"]) in recipe_items
        and int(row["RequiredAbility"]) > 0
        and not int(row["Flags_0"]) & ITEM_DEPRECATED
    }
    result = {}
    for row in effect_link_rows:
        item = int(row["ItemID"])
        spell = casts.get(int(row["ItemEffectID"]))
        if item in abilities and (spell in ids or ids.intersection(teaches.get(spell, ()))):
            result[item] = abilities[item]
    return result


def generate(
    ids,
    ability_rows,
    skill_rows,
    reagent_rows,
    effect_rows,
    item_rows,
    item_class_rows,
    name_rows,
    item_effect_rows,
    effect_link_rows,
    interrupt_rows,
    cooldown_rows,
):
    member = memberships(ids, ability_rows, skill_rows)
    parents = {int(row["ID"]): int(row["ParentSkillLineID"]) for row in skill_rows}
    lines = {spell: next(iter(sids)) for spell, sids in member.items() if len(sids) == 1}
    reagents = reagents_by_spell(ids, reagent_rows)
    cooldowns = cooldowns_by_spell(ids, cooldown_rows)
    effects = defaultdict(dict)
    for row in effect_rows:
        spell = int(row["SpellID"])
        if spell in ids and int(row["DifficultyID"]) == 0:
            put_unique(effects[spell], int(row["EffectIndex"]), row, f"effects of recipe {spell}")
    recipes = {}
    for spell in sorted(ids):
        if spell in lines and reagents.get(spell) is not None:
            recipes[spell] = (
                lines[spell],
                reagents[spell],
                output_of(spell, list(effects[spell].values())),
                cooldowns.get(spell),
            )
    if not recipes:
        raise ValueError("No resolved recipes; leaving existing output untouched")

    output_ids = {output[0] for _, _, output, _ in recipes.values() if output is not False}
    sell, sparse = {}, {}
    for row in item_rows:
        item = int(row["ID"])
        if item in output_ids:
            copper = int(row["SellPrice"])
            if copper < 0:
                raise ValueError(f"Item {item}: negative sell price")
            put_unique(sell, item, copper, "sell price")
            level, classes = int(row["RequiredLevel"]), int(row["AllowableClass"])
            skill, rank = int(row["RequiredSkill"]), int(row["RequiredSkillRank"])
            if level < 0 or skill < 0 or rank < 0:
                raise ValueError(f"Item {item}: negative level or skill requirement")
            # A rank with no skill line is stale client data; the client ignores it too. An item names
            # the profession's child line (2937-2948) where it means the parent the character trains.
            if skill == 0:
                rank = 0
            else:
                skill = root_skill(skill, parents)
            put_unique(sparse, item, (level, classes, skill, rank), "wear facts")
    # A zero sell price is bundled too: it is what the client reports, so a live read never differs from it
    # and reprices every route on each new hover (#1094).
    missing_items = output_ids - sell.keys()

    kinds = {}
    for row in item_class_rows:
        item = int(row["ID"])
        if item in output_ids:
            class_id, subclass, slot = int(row["ClassID"]), int(row["SubclassID"]), int(row["InventoryType"])
            if class_id < 0 or subclass < 0 or slot < 0:
                raise ValueError(f"Item {item}: negative class, subclass or inventory type")
            put_unique(kinds, item, (class_id, subclass, slot), "item class")
    # A nonzero charge on any of an item's effects marks a use that consumes it.
    charged = {int(row["ID"]) for row in item_effect_rows if int(row["Charges"]) != 0}
    consumed = set()
    for row in effect_link_rows:
        if int(row["ItemID"]) in output_ids and int(row["ItemEffectID"]) in charged:
            consumed.add(int(row["ItemID"]))
    gear = {
        item: (
            sparse[item][0],
            kinds[item][0],
            kinds[item][1],
            kinds[item][2],
            sparse[item][1],
            sparse[item][2],
            sparse[item][3],
            1 if item in consumed else 0,
        )
        for item in output_ids
        if item in sparse and item in kinds
    }

    scrolls = scroll_requirements(ids, item_rows, item_effect_rows, effect_link_rows)
    abilities = scroll_abilities(ids, item_rows, item_class_rows, item_effect_rows, effect_link_rows, effect_rows)
    buffs = buff_items(output_ids, item_effect_rows, effect_link_rows, effect_rows, interrupt_rows)
    buff_row_effects = buff_effects(set(buffs.values()), effect_rows, parents)

    spell_names = {}
    for row in name_rows:
        spell = int(row["ID"])
        if spell in ids and row["Name_lang"]:
            put_unique(spell_names, spell, row["Name_lang"], "spell name")
    names = defaultdict(dict)
    for spell, name in sorted(spell_names.items()):
        for sid in sorted(member[spell]):
            profession = names[sid]
            profession[name] = False if name in profession else spell
    # Every profession, with or without a skill-up recipe: the runtime finds a gathering
    # profession by its name to price what it gathers.
    skills, selected, _ = professions(skill_rows)
    profession_lines = {}
    for sid in sorted(selected):
        if int(skills[sid]["ParentSkillLineID"]) not in selected:
            put_unique(profession_lines, skills[sid]["DisplayName_lang"], sid, "profession name")
    books = rank_books(effect_rows, item_rows, item_effect_rows, effect_link_rows, set(profession_lines.values()))
    stats = {
        "thresholds": len(ids),
        "recipes": len(recipes),
        "omitted_reagents": len(ids) - len(recipes),
        "multi_profession": len(ids) - len(lines),
        "reagent_entries": sum(len(r) for _, r, _, _ in recipes.values()),
        "distinct_reagents": len({item for _, r, _, _ in recipes.values() for item, _ in r}),
        "item_outputs": sum(o is not False for _, _, o, _ in recipes.values()),
        "non_item_outputs": sum(o is False for _, _, o, _ in recipes.values()),
        "sell_prices": len(sell),
        "missing_output_items": len(missing_items),
        "gear_items": len(gear),
        "missing_gear_items": len(output_ids) - len(gear),
        "consumed_gear_items": len(consumed & output_ids),
        "buff_items": len(buffs),
        "buff_effects": len(buff_row_effects),
        "recipe_scrolls": len(scrolls),
        "rank_books": sum(len(rows) for rows in books.values()),
        "names": sum(len(n) for n in names.values()),
        "ambiguous_names": sum(v is False for n in names.values() for v in n.values()),
        "missing_names": len(ids) - len(spell_names),
    }
    return recipes, sell, gear, scrolls, names, profession_lines, books, buffs, buff_row_effects, stats, abilities


def lua_string(value):
    # Preserve the source locale and exact spelling; do not normalize trainer names.
    escapes = {"\\": "\\\\", '"': '\\"', "\n": "\\n", "\r": "\\r", "\t": "\\t"}
    return '"' + "".join(escapes.get(c, f"\\{ord(c):03d}" if ord(c) < 32 else c) for c in value) + '"'


def render(recipes, sell, gear, scrolls, names, professions, books, buffs, buff_row_effects, stats, abilities):
    lines = [
        "-- Generated by tools/gen_recipes.py — do not edit.",
        "-- luacheck: ignore 631",  # Deliberately compact generated rows.
        f"-- Source: wago.tools DB2, wow_classic_beta {BUILD}, {SOURCE_DATE}.",
        f"-- DB2: https://wago.tools/db2/SpellReagents/csv?build={BUILD}",
        "-- SkillLineAbility, SkillLine, SpellEffect, Item, ItemSparse, SpellName, SpellCooldowns:",
        "-- same source and build. cooldown is the longer of SpellCooldowns RecoveryTime and CategoryRecoveryTime,",
        "-- in whole seconds, on the base-difficulty row.",
        "-- Threshold recipe spell IDs only; skillLine is the parent profession ID.",
        "-- Output quantity is mean yield; false is verified non-item output. Missing recipes are unknown.",
        "-- Trainer names use the source locale (enUS); false means ambiguous within the profession.",
        "-- " + "; ".join(f"{key}={value}" for key, value in stats.items()) + ".",
        "---@type string, SkillUpNamespace",
        "local _, ns = ...",
        "-- stylua: ignore",
        "ns.RecipeData = {",
    ]
    for spell, (skill, reagents, output, cooldown) in sorted(recipes.items()):
        reagent_text = ", ".join(f"{{ itemID = {item}, quantity = {quantity} }}" for item, quantity in reagents)
        out = "false" if output is False else f"{{ itemID = {output[0]}, quantity = {output[1]:g} }}"
        cooldown_text = f", cooldown = {cooldown}" if cooldown else ""
        lines.append(
            f"\t[{spell}] = {{ skillLine = {skill}, reagents = {{ {reagent_text} }}, output = {out}{cooldown_text} }},"
        )
    lines.extend(
        [
            "}",
            "",
            "-- RecipeScrolls: [recipe spell] = { scroll item, required skill }, the pattern or recipe",
            "-- item that teaches it and the skill that item asks for, from ItemEffect and ItemSparse.",
            "-- stylua: ignore",
            "ns.RecipeScrolls = {",
        ]
    )
    for spell, (item, skill) in sorted(scrolls.items()):
        lines.append(f"\t[{spell}] = {{ {item}, {skill} }},")
    lines.extend(
        [
            "}",
            "",
            "-- [recipe item] = spell required to use it (ItemSparse.RequiredAbility).",
            "-- stylua: ignore",
            "ns.ScrollAbilities = {",
        ]
    )
    lines.extend(f"\t[{item}] = {spell}," for item, spell in sorted(abilities.items()))
    lines.extend(
        [
            "}",
            "",
            "-- RankBooks: [skill line] = { { cap, book, list price, required skill, level } }:",
            "-- the profession ranks a book teaches (SpellEffect SKILL, LEARN_SPELL; ItemEffect; ItemSparse).",
            "-- stylua: ignore",
            "ns.RankBooks = {",
        ]
    )
    for skill, rows in sorted(books.items()):
        entries = ", ".join(
            f"{{ {cap}, {item}, {price}, {required}, {level} }}" for cap, item, price, required, level in rows
        )
        lines.append(f"\t[{skill}] = {{ {entries} }},")
    lines.extend(["}", "", "ns.ItemSellPrices = {"])
    for item, copper in sorted(sell.items()):
        lines.append(f"\t[{item}] = {copper},")
    lines.extend(
        [
            "}",
            "",
            "-- ItemGear: required level, item class (2 weapon, 4 armour), subclass (type),",
            "-- inventory type (slot), allowable class bitmask, required skill and its rank, and 1 when",
            "-- a use of the item consumes it (a nonzero charge on one of its effects), per crafted output.",
            "-- stylua: ignore",
            "ns.ItemGear = {",
        ]
    )
    for item, (level, class_id, subclass, slot, classes, skill, rank, consumed) in sorted(gear.items()):
        lines.append(
            f"\t[{item}] = {{ {level}, {class_id}, {subclass}, {slot}, {classes}, {skill}, {rank}, {consumed} }},"
        )
    lines.append("}")
    lines.extend(
        [
            "",
            "-- BuffItems: [crafted item] = buff spell, for an item a use consumes that leaves a buff on you",
            "-- (an aura that outlasts standing up) or an enchant on a held item; the spell may be one the use",
            "-- triggers (a meal's Well Fed). From ItemEffect, SpellEffect and SpellInterrupts.",
            "-- stylua: ignore",
            "ns.BuffItems = {",
        ]
    )
    for item, spell in sorted(buffs.items()):
        lines.append(f"\t[{item}] = {spell},")
    lines.append("}")
    lines.extend(
        [
            "",
            "-- BuffEffects: [buff spell] = { aura, misc }, the spell effect that names its row: MOD_STAT's",
            "-- stat index, MOD_SKILL's skill line, and so on. From SpellEffect: the first aura the spell applies,",
            "-- past the XP bonus its meal also triggers. A spell with no aura is named by the spell itself.",
            "-- stylua: ignore",
            "ns.BuffEffects = {",
        ]
    )
    for spell, (aura, misc) in sorted(buff_row_effects.items()):
        lines.append(f"\t[{spell}] = {{ {aura}, {misc} }},")
    lines.append("}")
    lines.extend(["", "-- stylua: ignore", "ns.RecipeNames = {"])
    for skill, entries in sorted(names.items()):
        lines.append(f"\t[{skill}] = {{")
        for name, spell in sorted(entries.items()):
            value = "false" if spell is False else str(spell)
            lines.append(f"\t\t[{lua_string(name)}] = {value},")
        lines.append("\t},")
    lines.extend(
        [
            "}",
            "",
            "-- Profession name (source locale) to skill line; the game's own profession",
            "-- APIs report other IDs on Forever.",
            "ns.ProfessionSkillLines = {",
        ]
    )
    for name, skill in sorted(professions.items()):
        lines.append(f"\t[{lua_string(name)}] = {skill},")
    lines.append("}")
    return "\n".join(lines) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--refresh", action="store_true", help="redownload the pinned sources")
    mode.add_argument("--offline", action="store_true", help="use cached sources only")
    args = parser.parse_args()
    options = {"refresh": args.refresh, "offline": args.offline}
    ids = threshold_ids()
    recipes, sell, gear, scrolls, names, professions, books, buffs, buff_row_effects, stats, abilities = generate(
        ids,
        db2("SkillLineAbility", ("Spell", "SkillLine"), **options),
        db2("SkillLine", ("ID", "DisplayName_lang", "CategoryID", "CanLink", "ParentSkillLineID"), **options),
        db2(
            "SpellReagents",
            ("SpellID", *(f"Reagent_{i}" for i in range(8)), *(f"ReagentCount_{i}" for i in range(8))),
            **options,
        ),
        db2(
            "SpellEffect",
            (
                "SpellID",
                "DifficultyID",
                "EffectIndex",
                "Effect",
                "EffectItemType",
                "EffectBasePointsF",
                "EffectMiscValue_0",
                "Variance",
                "EffectAura",
                "ImplicitTarget_0",
                *YIELD_MODIFIERS,
            ),
            **options,
        ),
        db2(
            "ItemSparse",
            (
                "ID",
                "SellPrice",
                "BuyPrice",
                "RequiredLevel",
                "AllowableClass",
                "RequiredSkill",
                "RequiredSkillRank",
                "RequiredAbility",
                "Flags_0",
            ),
            **options,
        ),
        db2("Item", ("ID", "ClassID", "SubclassID", "InventoryType"), **options),
        db2("SpellName", ("ID", "Name_lang"), **options),
        db2("ItemEffect", ("ID", "TriggerType", "Charges", "SpellID"), **options),
        db2("ItemXItemEffect", ("ID", "ItemID", "ItemEffectID"), **options),
        db2("SpellInterrupts", ("SpellID", "DifficultyID", "AuraInterruptFlags_0"), **options),
        db2(
            "SpellCooldowns",
            ("SpellID", "DifficultyID", "RecoveryTime", "CategoryRecoveryTime"),
            **options,
        ),
    )
    content = render(recipes, sell, gear, scrolls, names, professions, books, buffs, buff_row_effects, stats, abilities)
    OUTPUT.write_text(content, encoding="utf-8")
    for key, value in stats.items():
        print(f"{key}: {value}")
    print(f"Unresolved reagent recipes omitted: {sorted(ids - recipes.keys())}")
    print(f"Wrote {OUTPUT.relative_to(ROOT)}: {len(content.encode('utf-8')):,} bytes")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, urllib.error.URLError) as error:
        sys.exit(f"error: {error}")
