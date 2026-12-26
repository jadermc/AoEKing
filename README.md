# AoE King — World of Warcraft: Forever

![AoE King: Welcome, travelers, join me by my campfire](docs/images/cover-welcome.jpg)

*Welcome, travelers, join me by my campfire.*

Created by **Muumuuhummuh Bonebreaker** for **World of Warcraft: Forever** (`Interface: 16001`).

**AoE King** paints the estimated reach of your area abilities on the ground (only on your screen), class by class, with live countdown timers, party-in-range counters, an optional top-down radar, cleansing alerts, and an experimental visual filter.

---

## Download & Automatic Updates

AoE King is published simultaneously to all three official channels on every release:

- **Wago Addons (instant download & Wago App):** https://addons.wago.io/addons/aoeking
- **CurseForge (CurseForge App):** https://www.curseforge.com/wow/addons/aoe-king *(Project ID `1898497`)*
- **GitHub Releases & WowUp:** https://github.com/jadermc/AoEKing/releases *(includes `release.json` for WowUp auto-updates — in WowUp, click **Install from URL** and paste `https://github.com/jadermc/AoEKing`)*

### Manual installation

1. Close World of Warcraft before updating (do not overwrite an older `AoEKing` folder in place).
2. Download the latest `AoEKing-*.zip` from **Wago Addons**, **CurseForge**, or **GitHub Releases**.
3. Extract the `AoEKing` folder into:
   `World of Warcraft\_forever_\Interface\AddOns\`
   so that `AddOns\AoEKing\AoEKing.toc` exists.
4. Log in, read the first-run notice, and open settings with `/aoe config` or by left-clicking the minimap button.

---

## What It Does Today

- **Shaman Ground Area Circles:** Live 3D ground projection around each active Shaman totem with customizable colors per element or per totem, fill opacity, outline thickness, icon, remaining timer, and party-in-range count. *(Other classes are listed as Coming Soon.)*
- **Automatic Spell-ID Range Detection:** Reads spell radii dynamically from live spell tooltips by Spell ID across all 6 supported languages (`enUS`, `ptBR`, `deDE`, `esES`/`esMX`, `frFR`, `ruRU`), including automatic handling of swapped `ptBR` tooltip numbers on Strength of Earth and Grace of Air.
- **Accurate Camera & Waypoint Tracking:** Follows camera turns, tilts, zoom, running, jumping, and `Totemic Call`. Choose between keeping a nearby waypoint, using the waypoint only when your personal pin is free, or turning map-marker tracking off — your personal pin and nameplate settings are restored automatically.
- **Cleansing Advisor:** Optional visual/audio reminder suggesting Tremor, Poison Cleansing, or Disease Cleansing when a dispellable effect is detected.
- **Experimental Visual Filter:** Try **DO NOT CLICK HERE (experimental)** on the Welcome tab for `2x`, `5x`, `8x`, and `10x` visual presets (works in the open world and dungeons outside combat, and restores your graphics CVars cleanly on exit).
- **Full-Size Settings Window (`1048×736`) with Scale & Themes:** Remembers its position, offers `75%`–`110%` scale, 3 themes, and instant switching across 6 languages.
- **Privacy First:** Zero data leaves your PC. Automatic recording is off by default, diagnostic tools stay hidden unless enabled, and no other players' names are stored.

> **Important WoW Forever limitation:** Blizzard hides player positions inside dungeons, raids, and battlegrounds, so ground circles only appear in the open world and hide automatically inside instances.

---

## Screenshots

| Fire Totem ground circle (red desert) | Earth Totem ground circle (open grass) |
|---|---|
| ![Fire Totem ground circle](https://media.forgecdn.net/attachments/2474/616/screenshot-fire-totem-jpg.jpg) | ![Earth Totem ground circle](https://media.forgecdn.net/attachments/2474/617/screenshot-earth-totem-jpg.jpg) |

*Artistic edits of real in-game footage: interface removed and scenery retouched. In-game look may differ.*

---

## DO NOT CLICK HERE (The Purple Campfire)

Click **DO NOT CLICK HERE (experimental)** on the Welcome tab out of combat (open world or dungeons) and the purple campfire roars up with **2x**, **5x**, **8x**, and **10x** visual presets built from your game's own graphics settings. Click again to switch it off and restore your previous CVars cleanly.

![The Welcome page with the experimental filter on: the purple campfire roars up](docs/images/cover-welcome-lit.jpg)

---

## Reporting Bugs & Suggesting Ideas

- Open an issue using the [Bug Report template](.github/ISSUE_TEMPLATE/bug_report.md).
- Inside the game, click **Copy diagnostic** (or run `/aoe diag`) to copy a privacy-safe report with version, settings, and error logs — no character names, other players' names, or coordinates.

---

## Buy the Shaman a Coffee

![Shaman and traveler by the campfire with coffee](https://media.forgecdn.net/attachments/2474/696/coffee-small-gif.gif)

**There is always a seat for you by this fire.** Every feature of AoE King is free for everyone. If the circles helped your group or the purple fire made you grin, you can support future classes and updates on **[Buy Me a Coffee](https://buymeacoffee.com/giantcrab)**.

---

## License

All rights reserved. AoE King is free to download and use from its official **Wago Addons**, **CurseForge**, and **GitHub Releases** pages. Copying, modifying, redistributing, re-uploading, or selling any part of it (code, textures, texts) requires the author's written permission. See [LICENSE.txt](LICENSE.txt).

World of Warcraft is a trademark of Blizzard Entertainment, Inc. AoE King is not affiliated with or endorsed by Blizzard Entertainment.
