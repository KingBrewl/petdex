# PetDex

A collection log add-on for hunters in World of Warcraft: Forever (interface `16001`), in Lua.
Used on stream. This repo is public.

[README.md](README.md) has the file-by-file map, Forever client notes and the data import commands.

## Layout
- `PetDex/`: the add-on. `PetDex.toc` sets the load order; `Core.lua` has events and saved variables.
- `PetDex/Views/`: one file per tab. `PetDex/Data/`: beast, family, look and ability tables.
- `tools/`: Node scripts that generate the data. Not part of the add-on.

## How a change reaches the game
The game's `Interface\AddOns\PetDex` is meant to be a junction to this checkout's `PetDex/` (setup
in the README). On a machine set up that way, **the working tree is the live add-on**: saving a
file, switching branches or pulling changes what loads at the next `/reload` or game start.

- Do branch work in a separate `git worktree`, not by switching the linked checkout.
- Check `git status` first: unreleased work may be sitting uncommitted, and it is what runs in game.
- A new file must be listed in `PetDex.toc`; restart the game if `/reload` doesn't pick it up.

## Running and testing
No automated tests or linter. Test in game: `/reload`, then `/petdex`. An error catcher such as
BugSack helps. Debug tools: `/petdex probe`, `/petdex lab`, `/petdex testtoast`, `/petdex petinfo`.
WoW runs Lua 5.1, so don't use newer syntax.

## Releases
If `.github/workflows/release.yml` exists, pushing a `v*` tag publishes a release publicly. See the
README before touching tags.

## Traps
- `Data/Beasts.lua`, `FamilyData.lua`, `PetSpells.lua`, `PetAbilities.lua`, `Looks.lua` (and any
  other file headed GENERATED) come from `tools/`. Put corrections in `Data/Overrides.lua`.
- `PetDexDB` is players' collection data. Don't change its format without a way to upgrade old data.
- Don't assign Blizzard's global tables (e.g. `StaticPopupDialogs = ...`): add keys only, or the
  game's menus get tainted and blocked.
- Detect Forever by interface number (16000-19999), not `WOW_PROJECT_ID`.
- Family data and some pet matching assume an English client.
- License is GPL-3.0 and the beast data is derived from CMaNGOS classic-db: keep the credits.

## Never without the owner
- Tag, release, upload to an add-on site, or post about it.
- Run `/petdex reset` or `clearseen`, or edit SavedVariables files.
- Change the live add-on during a stream.
- Commit account names, local game data caches, tokens or private details. This repo is public.
