#!/usr/bin/env node
// Generates PetDex/Data/PetSpells.lua: the abilities each beast teaches when
// tamed, as spell sets (classic-db's PetSpellDataId on each beast points at
// one).
//
// Sources, read from Blizzard's CDN (public game data):
// - CreatureSpellData from the Classic Era client (wow_classic_era); the
//   WoW Forever client doesn't ship this table, and Forever's beast
//   training comes from Classic.
// - SkillLineAbility from the WoW Forever client (wowf): keeps only spells
//   that are pet abilities in Forever.
// - SpellName and Spell from the WoW Forever client: ability names and ranks.
//
// It also writes PetDex/Data/PetAbilities.lua: what each family can learn
// (Forever's SkillLineAbility for the family's skill line, plus the skill
// line every pet shares), with each rank's pet level (SpellLevels; Classic
// Era's where Forever's is 0), icons, and which abilities are passive
// (SpellMisc).
//
// Usage (from tools/): npm install, then
//   node import-pet-abilities.mjs [--out ../PetDex/Data/PetSpells.lua]
//                                 [--abilities ../PetDex/Data/PetAbilities.lua]

import './casc-shims.mjs';
import { writeFileSync } from 'node:fs';
import { CASCClient, WDCReader, DBDParser } from '@rhyster/wow-casc-dbc';

const args = process.argv.slice(2);
const outIndex = args.indexOf('--out');
const output = outIndex >= 0 ? args[outIndex + 1] : '../PetDex/Data/PetSpells.lua';
const abilitiesIndex = args.indexOf('--abilities');
const abilitiesOutput = abilitiesIndex >= 0 ? args[abilitiesIndex + 1] : '../PetDex/Data/PetAbilities.lua';

const FILES = {
  creatureSpellData: 3032554,
  skillLineAbility: 1266278,
  spellName: 1990283,
  spell: 1140089,
  creatureFamily: 1351351,
  spellLevels: 1140079,
  spellMisc: 1003144,
};
// Spells on the pet skill lines that aren't abilities a hunter teaches a
// pet: hidden scaling auras, the summon, and passives that come from the
// hunter's own talents.
const NOT_TAUGHT = /(DND)|^Hunter Pet Scaling$|^Summoning$|^Intimidation$|^Faster Attack|^Slower Attack|^Pet (Aggression|Hardiness|Recovery|Resistance)$/;
const SPELL_ATTR0_PASSIVE = 0x40;
const PET_SKILL_LINE = 270; // abilities every hunter pet shares

async function open(product) {
  const version = await CASCClient.getProductVersion('us', product);
  const client = new CASCClient('us', product, version);
  await client.init();
  await client.loadRemoteTACTKeys();
  return { client, version };
}

async function table(client, fileDataID) {
  const keys = client.getContentKeysByFileDataID(fileDataID);
  if (!keys || !keys.length) throw new Error(`file ${fileDataID} is not in this build`);
  const key = keys.find((k) => !!(k.localeFlags & CASCClient.LocaleFlags.enUS)) ?? keys[0];
  const result = await client.getFileByContentKey(key.cKey, true);
  const parser = await DBDParser.parse(new WDCReader(result.buffer, result.blocks));
  return parser;
}

function rows(parser) {
  return parser.getAllIDs().map((id) => [id, parser.getRowData(id)]);
}

const era = await open('wow_classic_era');
const forever = await open('wowf');
console.error(`Classic Era ${era.version.VersionsName}, Forever ${forever.version.VersionsName}`);

// Pet skill lines in Forever: each hunter-pet family's, plus the shared one.
const petSkillLines = new Set([PET_SKILL_LINE]);
const lineFamily = new Map(); // skill line -> family name
for (const [, family] of rows(await table(forever.client, FILES.creatureFamily))) {
  if (family.SkillLine?.[1] === PET_SKILL_LINE && family.PetFoodMask > 0) {
    petSkillLines.add(family.SkillLine[0]);
    lineFamily.set(family.SkillLine[0], family.Name_lang);
  }
}

// Spells that are pet abilities in Forever.
const petSpells = new Set();
const lineSpells = new Map(); // skill line -> Set(spellID)
for (const [, ability] of rows(await table(forever.client, FILES.skillLineAbility))) {
  if (petSkillLines.has(ability.SkillLine)) {
    petSpells.add(ability.Spell);
    if (!lineSpells.has(ability.SkillLine)) lineSpells.set(ability.SkillLine, new Set());
    lineSpells.get(ability.SkillLine).add(ability.Spell);
  }
}

const names = new Map(rows(await table(forever.client, FILES.spellName)).map(([id, r]) => [id, r.Name_lang]));
const ranks = new Map(rows(await table(forever.client, FILES.spell)).map(([id, r]) => [id, r.NameSubtext_lang]));

// Spell sets from Classic Era, keeping Forever pet abilities.
const sets = [];
let dropped = 0;
for (const [id, set] of rows(await table(era.client, FILES.creatureSpellData))) {
  const abilities = [];
  set.Spells.forEach((spellID, i) => {
    if (!spellID) return;
    if (!petSpells.has(spellID) || !names.get(spellID)) {
      dropped++;
      return;
    }
    const rank = Number(String(ranks.get(spellID) ?? '').match(/\d+/)?.[0] ?? 0);
    abilities.push({ spellID, name: names.get(spellID), rank, chance: set.Availability?.[i] ?? 100 });
  });
  if (abilities.length) sets.push({ id, abilities });
}
sets.sort((a, b) => a.id - b.id);

const lua = (s) => '"' + String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"';
const out = [];
out.push(`-- GENERATED by tools/import-pet-abilities.mjs. Do not edit by hand.
--
-- What a beast teaches when tamed, by spell set (Data/Beasts.lua's petSpells
-- field). Spell sets come from the Classic Era client's CreatureSpellData
-- (${era.version.VersionsName}); WoW Forever's client doesn't ship that table.
-- Only spells that are pet abilities in WoW Forever (${forever.version.VersionsName},
-- SkillLineAbility) are kept, named from Forever's SpellName and Spell.
-- World of Warcraft data is copyright Blizzard Entertainment.
--
-- ns.PetSpellSets[setID] = { { spell, name, rank, chance }, ... }
--   chance: percent of these beasts that know it (usually 100)
local _, ns = ...

ns.PetSpellSets = {`);
for (const set of sets) {
  const entries = set.abilities.map((a) => {
    const fields = [`spell = ${a.spellID}`, `name = ${lua(a.name)}`];
    if (a.rank) fields.push(`rank = ${a.rank}`);
    if (a.chance !== 100) fields.push(`chance = ${a.chance}`);
    return `{ ${fields.join(', ')} }`;
  });
  out.push(`    [${set.id}] = { ${entries.join(', ')} },`);
}
out.push('}', '');
writeFileSync(output, out.join('\n'));
console.error(`wrote ${sets.length} spell sets to ${output} (${petSpells.size} Forever pet abilities; ${dropped} non-pet spells dropped)`);

// --- PetAbilities.lua: what each family can learn ---------------------------
const levelsOf = async (client) => new Map(rows(await table(client, FILES.spellLevels)).map(([, r]) => [r.SpellID, r.BaseLevel]));
const foreverLevels = await levelsOf(forever.client);
const eraLevels = await levelsOf(era.client);
const misc = new Map(rows(await table(forever.client, FILES.spellMisc)).map(([, r]) => [r.SpellID, r]));

const abilities = new Map(); // name -> { icon, passive, ranks: Map(rank -> { spell, level }) }
function abilityNamesOf(line) {
  const found = new Set();
  for (const spellID of lineSpells.get(line) ?? []) {
    const name = names.get(spellID);
    if (!name || NOT_TAUGHT.test(name)) continue;
    found.add(name);
    const rank = Number(String(ranks.get(spellID) ?? '').match(/\d+/)?.[0] ?? 1);
    const info = misc.get(spellID);
    if (!abilities.has(name)) abilities.set(name, { icon: 0, passive: false, ranks: new Map() });
    const entry = abilities.get(name);
    if ((info?.Attributes?.[0] ?? 0) & SPELL_ATTR0_PASSIVE) entry.passive = true;
    if (!entry.icon && info?.SpellIconFileDataID) entry.icon = info.SpellIconFileDataID;
    const level = foreverLevels.get(spellID) || eraLevels.get(spellID) || 0;
    const known = entry.ranks.get(rank);
    if (!known || spellID < known.spell) entry.ranks.set(rank, { spell: spellID, level });
  }
  return [...found].sort();
}
const shared = abilityNamesOf(PET_SKILL_LINE);
const families = [...lineFamily.entries()].map(([line, name]) => [name, abilityNamesOf(line)])
  .sort((a, b) => a[0].localeCompare(b[0]));

const ab = [];
ab.push(`-- GENERATED by tools/import-pet-abilities.mjs. Do not edit by hand.
--
-- What hunter pets can learn in WoW Forever (${forever.version.VersionsName}): each family's
-- skill line and the one every pet shares (SkillLineAbility), each rank's pet
-- level (SpellLevels; Classic Era's ${era.version.VersionsName} where Forever's is unset),
-- icons, and passives (SpellMisc).
-- World of Warcraft data is copyright Blizzard Entertainment.
--
-- ns.PetAbilities[name] = { icon, passive, ranks = { [rank] = { spell, level } } }
--   level: pet level the rank needs (nil when the game data doesn't say)
-- ns.FamilyAbilities[family] = { name, ... }  abilities of that family's line
-- ns.SharedPetAbilities = { name, ... }       abilities every family can learn
local _, ns = ...

ns.PetAbilities = {`);
for (const name of [...abilities.keys()].sort()) {
  const entry = abilities.get(name);
  const rankList = [...entry.ranks.entries()].sort((a, b) => a[0] - b[0])
    .map(([rank, r]) => `[${rank}] = { spell = ${r.spell}${r.level ? `, level = ${r.level}` : ''} }`);
  const fields = [];
  if (entry.icon) fields.push(`icon = ${entry.icon}`);
  if (entry.passive) fields.push('passive = true');
  fields.push(`ranks = { ${rankList.join(', ')} }`);
  ab.push(`    [${lua(name)}] = { ${fields.join(', ')} },`);
}
ab.push('}', '', 'ns.FamilyAbilities = {');
for (const [family, list] of families) ab.push(`    [${lua(family)}] = { ${list.map(lua).join(', ')} },`);
ab.push('}', '', `ns.SharedPetAbilities = { ${shared.map(lua).join(', ')} }`, '');
writeFileSync(abilitiesOutput, ab.join('\n'));
console.error(`wrote ${abilities.size} pet abilities for ${families.length} families to ${abilitiesOutput}`);
