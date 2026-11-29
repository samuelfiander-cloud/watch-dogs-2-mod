# Watch Dogs 2 Mod

Personal add-on built on top of **Watch Dogs 2 Extended** by HeySlickThatsMe
(https://www.nexusmods.com/watchdogs2/mods/82). For personal use only.

Source mod files (`patch3.fat` / `patch3.dat`) are attached to the `v1` release.

## Tools

`tools/wd2fat.py` — unpack/repack Watch Dogs 2 `.fat`/`.dat` archives (Python 3, no dependencies).

```
python tools/wd2fat.py unpack patch3.fat patch3.dat wd2e tools/known_names.txt
python tools/wd2fat.py pack   wd2e patch3.fat patch3.dat
```

Verified: unpack → pack reproduces the original WD2 Extended `patch3` byte-for-byte.
`tools/known_names.txt` holds 538 recovered file paths; other files keep their hash names under `__unknown/`.

Format reference: [Gibbed.Disrupt](https://github.com/gibbed/Gibbed.Disrupt) (zlib license).
