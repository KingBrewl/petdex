#!/usr/bin/env node
// Generates PetDex/Data/Looks.lua: the dex's looks, as the game draws them.
//
// classic-db gives every beast one or more creature display IDs, but most
// display IDs are the same model and skin at a different size (Panther,
// Young Panther and Shadowmaw Panther all wear the black panther skin). A
// look is a model plus its skin textures, so display IDs are grouped by
// those, and each look is named from the game's file names:
// creature/tiger/tigerskinblackspotted.blp -> model "Tiger", skin
// "Black Spotted".
//
// Sources:
// - CreatureDisplayInfo and CreatureModelData from the WoW Forever client
//   (Blizzard's CDN, public game data).
// - File names from the community listfile
//   (https://github.com/wowdev/wow-listfile), since the client stores files
//   by number. Download community-listfile.csv from its latest release.
// - Display IDs from PetDex/Data/Beasts.lua.
//
// Usage (from tools/): npm install, then
//   node import-looks.mjs <community-listfile.csv> [--out ../PetDex/Data/Looks.lua]

import './casc-shims.mjs';
import { createReadStream, readFileSync, writeFileSync } from 'node:fs';
import { createInterface } from 'node:readline';
import { CASCClient, WDCReader, DBDParser } from '@rhyster/wow-casc-dbc';

const args = process.argv.slice(2);
const outIndex = args.indexOf('--out');
const output = outIndex >= 0 ? args[outIndex + 1] : '../PetDex/Data/Looks.lua';
const listfile = args.find((a, i) => !a.startsWith('--') && args[i - 1] !== '--out');
const beastsFile = '../PetDex/Data/Beasts.lua';
if (!listfile) {
  console.error('Usage: node import-looks.mjs <community-listfile.csv> [--out file]');
  process.exit(1);
}

const FILES = { creatureDisplayInfo: 1108759, creatureModelData: 1365368 };

// Model names that read better than the file name. Keyed by the model file's
// base name; anything not listed is title-cased from the file name.
const MODEL_NAMES = {
  tiger: 'Panther',          // panthers, tigers, nightsabers, cougars
  lion: 'Lion',
  frostsabre: 'Frostsaber',
  ridingtiger: 'Saber',
  bearcub: 'Bear Cub',
  carrionbird: 'Carrion Bird',
  windserpent: 'Wind Serpent',
  tallstrider: 'Tallstrider',
  crocodile: 'Crocolisk',
  turtle: 'Turtle',
  wolf: 'Wolf',
  direwolf: 'Dire Wolf',
  worg: 'Worg',
  raptor: 'Raptor',
  spider: 'Spider',
  tarantula: 'Tarantula',
  scorpion: 'Scorpid',
  silithidscorpion: 'Silithid Scorpid',
  gorilla: 'Gorilla',
  hyena: 'Hyena',
  boar: 'Boar',
  bat: 'Bat',
  owl: 'Owl',
  crab: 'Crab',
  bear: 'Bear',
  felbat: 'Bat',
  minespider: 'Spider',
  seaturtle: 'Turtle',
};

// Words that skin file names run together ("blackspotted"), longest first
// when splitting.
const WORDS = `black white brown red blue green yellow gold golden grey gray dark light pale silver
  orange purple pink tan aqua lavender snow ice icy frost fire spotted striped stripe nostripe spots
  stripes plain mottled albino ghost ghostly shadow elite young old diseased plague undead crystal
  sand desert jungle swamp mountain forest night day sun moon star blood bone iron stone rock
  savage vicious mangy black2 white2 lion lioness tiger panther cub skin reddish`.split(/\s+/).filter(Boolean);
const SPLIT = [...new Set(WORDS)].sort((a, b) => b.length - a.length);

function titleCase(text) {
  return text.replace(/(^|[\s-])([a-z])/g, (_, gap, c) => gap + c.toUpperCase());
}

// "blackspotted" -> "black spotted", greedily; unknown runs stay whole.
function splitWords(text) {
  const out = [];
  let rest = text;
  while (rest.length) {
    const word = SPLIT.find((w) => rest.startsWith(w));
    if (word) {
      out.push(word);
      rest = rest.slice(word.length);
    } else {
      // Take characters until a known word starts.
      let i = 1;
      while (i < rest.length && !SPLIT.some((w) => rest.startsWith(w, i))) i++;
      out.push(rest.slice(0, i));
      rest = rest.slice(i);
    }
  }
  return out;
}

const SKIN_WORDS = {
  nostripe: 'Striped', stripe: 'Striped', black2: 'Black', white2: 'White', grey: 'Grey', gray: 'Grey',
  // Spellings as they appear in Blizzard's file names.
  oarnge: 'Orange', drk: 'Dark', saphire: 'Sapphire', vermillian: 'Vermilion', armo: 'Armored',
  ivoryarmo: 'Ivory Armored', reddish: 'Reddish',
};
// Model words that also start skin file names ("batbrown").
const MODEL_WORDS = ['felbat', 'bat', 'wolf', 'bear', 'boar', 'crab', 'owl', 'raptor', 'hyena', 'gorilla',
  'seaturtle', 'turtle', 'spider', 'tarantula', 'scorpion', 'scorpid', 'tallstrider', 'crocodile', 'crocolisk',
  'lion', 'tiger', 'windserpent', 'carrionbird', 'vulture'];
// Name a skin from its texture file: drop the folder, the model's own name
// and the word "skin", then split and title-case what's left.
function skinName(path, modelBase) {
  if (!path) return null;
  let base = path.split('/').pop().replace(/\.blp$/, '').toLowerCase();
  base = base.replace(/[_\s]+/g, '');
  for (const strip of [modelBase, modelBase.replace(/s$/, ''), 'ridingtiger', 'skin', 'creature', ...MODEL_WORDS]) {
    // "lioness" is part of the skin's name, not the lion model's.
    if (strip && base.startsWith(strip) && !base.startsWith('lioness')) base = base.slice(strip.length);
  }
  base = base.replace(/skin/g, '').replace(/^[_\d]+/, '').replace(/\d+$/, '');
  if (!base) return null;
  const words = splitWords(base).filter((w) => w && w !== 'skin' && !/^\d+$/.test(w));
  const named = words.map((w) => SKIN_WORDS[w] ?? w).filter((w, i, all) => all.indexOf(w) === i);
  return named.length ? titleCase(named.join(' ')) : null;
}

// --- display IDs the beasts use -------------------------------------------
const beastsLua = readFileSync(beastsFile, 'utf8');
const displays = new Map(); // displayID -> [npcID]
for (const match of beastsLua.matchAll(/^\s*\[(\d+)\] = \{.*looks = \{ ([\d, ]+) \}/gm)) {
  for (const id of match[2].split(',').map((s) => Number(s.trim()))) {
    if (!displays.has(id)) displays.set(id, []);
    displays.get(id).push(Number(match[1]));
  }
}

// --- game tables ----------------------------------------------------------
const version = await CASCClient.getProductVersion('us', 'wowf');
const client = new CASCClient('us', 'wowf', version);
await client.init();
await client.loadRemoteTACTKeys();
async function table(fileDataID) {
  const keys = client.getContentKeysByFileDataID(fileDataID);
  if (!keys || !keys.length) throw new Error(`file ${fileDataID} is not in this build`);
  const key = keys.find((k) => !!(k.localeFlags & CASCClient.LocaleFlags.enUS)) ?? keys[0];
  const result = await client.getFileByContentKey(key.cKey, true);
  const parser = await DBDParser.parse(new WDCReader(result.buffer, result.blocks));
  return new Map(parser.getAllIDs().map((id) => [id, parser.getRowData(id)]));
}
const displayInfo = await table(FILES.creatureDisplayInfo);
const modelData = await table(FILES.creatureModelData);

// --- file names, only the ones we need ------------------------------------
const wanted = new Set();
for (const id of displays.keys()) {
  const info = displayInfo.get(id);
  if (!info) continue;
  const model = modelData.get(info.ModelID);
  if (model) wanted.add(model.FileDataID);
  for (const tex of info.TextureVariationFileDataID ?? []) if (tex) wanted.add(tex);
}
const fileNames = new Map();
const lines = createInterface({ input: createReadStream(listfile) });
for await (const line of lines) {
  const sep = line.indexOf(';');
  const id = Number(line.slice(0, sep));
  if (wanted.has(id)) fileNames.set(id, line.slice(sep + 1).toLowerCase());
}

// --- group display IDs into looks -----------------------------------------
const looks = new Map(); // key -> { displays, model, textures }
let missing = 0;
for (const id of [...displays.keys()].sort((a, b) => a - b)) {
  const info = displayInfo.get(id);
  if (!info) { missing++; continue; }
  const model = modelData.get(info.ModelID);
  const modelFile = model ? model.FileDataID : 0;
  const textures = (info.TextureVariationFileDataID ?? []).filter(Boolean);
  const key = `${modelFile}:${textures.join(',')}`;
  if (!looks.has(key)) looks.set(key, { displays: [], modelFile, textures });
  looks.get(key).displays.push(id);
}

const modelBaseOf = (fileID) => (fileNames.get(fileID) ?? '').split('/').pop()?.replace(/\.m2$/, '') ?? '';
const result = [];
for (const look of looks.values()) {
  const base = modelBaseOf(look.modelFile);
  const modelName = MODEL_NAMES[base] ?? (base ? titleCase(splitWords(base).join(' ')) : 'Unknown');
  // The first texture is the body; wings and alpha masks don't name a look.
  const fileOf = (t) => (fileNames.get(t) ?? '').split('/').pop() ?? '';
  const body = look.textures.filter((t) => !/(wing|alpha)/.test(fileOf(t)));
  const skins = (body.length ? body : look.textures).slice(0, 1)
    .map((t) => skinName(fileNames.get(t), base)).filter(Boolean);
  result.push({
    id: look.displays[0], // a look is known by its lowest display ID
    model: base || String(look.modelFile),
    modelName,
    skin: skins[0] || null,
    displays: look.displays,
  });
}
// Two looks of one model can derive the same skin name; number them.
const byName = new Map();
for (const look of result) {
  const key = `${look.model}|${look.skin}`;
  if (!byName.has(key)) byName.set(key, []);
  byName.get(key).push(look);
}
for (const group of byName.values()) {
  if (group.length > 1) group.forEach((look, i) => { look.skin = `${look.skin ?? 'Classic'} ${i + 1}`; });
}
result.sort((a, b) => a.id - b.id);

// --- write ----------------------------------------------------------------
const lua = (s) => '"' + String(s).replace(/\\/g, '\\\\').replace(/"/g, '\\"') + '"';
const out = [];
out.push(`-- GENERATED by tools/import-looks.mjs. Do not edit by hand; rename looks in
-- Data/Overrides.lua.
--
-- A look is one model wearing one skin. classic-db's display IDs are grouped
-- by the model and textures the WoW Forever client (${version.VersionsName}) draws for
-- them, so size variants of one skin are one dex entry. Names come from the
-- game's file names (community listfile).
-- World of Warcraft data is copyright Blizzard Entertainment.
--
-- ns.LookData[lookID] = { model, modelName, skin, displays = { displayID, ... } }
--   lookID     the look's lowest display ID
--   model      model file (groups looks on a family page)
-- ns.DisplayLook[displayID] = lookID
local _, ns = ...

ns.LookData = {`);
for (const look of result) {
  const fields = [`model = ${lua(look.model)}`, `modelName = ${lua(look.modelName)}`];
  if (look.skin) fields.push(`skin = ${lua(look.skin)}`);
  fields.push(`displays = { ${look.displays.join(', ')} }`);
  out.push(`    [${look.id}] = { ${fields.join(', ')} },`);
}
out.push('}', '', 'ns.DisplayLook = {}', 'for lookID, look in pairs(ns.LookData) do',
  '    for _, displayID in ipairs(look.displays) do', '        ns.DisplayLook[displayID] = lookID', '    end', 'end', '');
writeFileSync(output, out.join('\n'));
console.error(`wrote ${result.length} looks from ${displays.size} display IDs to ${output}` +
  (missing ? ` (${missing} display IDs not in the client)` : ''));
