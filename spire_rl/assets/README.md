# Board-game mod reference assets

`board_game_mod/` is a copy of the runtime images and English localization /
bestiary records from [LuaViper's StSBoardGameMod](https://github.com/LuaViper/StSBoardGameMod).
Its `manifest.json` records the exact source commit, file sizes, and SHA-256
hashes. The upstream MIT license is included as `board_game_mod/LICENSE`.

The JSON files contain names, descriptions, and monster move text (including
ascension variants). They are **not** normalized mechanics definitions. Some
descriptions contain the mod's markup and dynamic placeholders. The Java
implementations were deliberately not imported. `load_catalog()` reads the raw
records, while the current simulator continues to use only the small built-in
definitions in `spire_rl.game.content`.

The image files are preserved for visual reference and are not used by the
simulator or encoder. Upstream images may include material derived from the
commercial game; review asset rights before redistributing them separately.
The mod source has only eight files under `images/cards` (mostly shared card
frames), so this import does not contain individual artwork for every card.
Catalog counts include internal/helper entries and should not be interpreted
as counts of playable board-game items.

To refresh from a local checkout of the mod:

```bash
python scripts/import_board_game_assets.py /path/to/StSBoardGameMod
```
