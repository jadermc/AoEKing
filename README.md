# AoE King — World of Warcraft: Forever (v1.0.0)

![AoE King: Welcome, travelers, join me by my campfire](docs/images/cover-welcome.jpg)

*Welcome, travelers, join me by my campfire.* *(Campfire illustration created with AI-assisted artwork.)*

Created by **Muumuuhummuh Bonebreaker** for **World of Warcraft: Forever** (`1.60.1`, `Interface: 16001`).

**AoE King** paints the estimated reach of your area abilities on the ground (only on your screen), class by class, with live countdown timers, party-in-range counters, an optional top-down radar, cleansing alerts, and an experimental visual filter.

**Classes ready in 1.0.0: Shaman.** More class updates are on the way soon in upcoming releases!

> **Open-world limit:** Blizzard hides player positions inside dungeons, raids, battlegrounds, and arenas, so ground circles work in the open world only and hide automatically inside instances (with a short one-time chat notice). The experimental visual filter also works in dungeons.

---

## Download & Automatic Updates

AoE King **1.0.0 (Stable Release)** is published simultaneously to all three official channels on every release:

- **Wago Addons (Wago App & instant download):** https://addons.wago.io/addons/aoeking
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

## Commands

Type `/aoe` (or `/aoeking`) in chat for the full command list:

- `/aoe config [tab]` — open settings (e.g. `/aoe config shaman`)
- `/aoe ground` — toggle ground circles on/off
- `/aoe test` — toggle test totems on/off
- `/aoe clear` — clear tracked totems
- `/aoe radar`, `/aoe lock`, `/aoe unlock` — toggle or position the optional top-down radar
- `/aoe export`, `/aoe import` — export or import a character profile
- `/aoe status` — show version and local status
- `/aoe diag` — open a privacy-safe diagnostic report ready for **Ctrl+C**
- `/aoe plates` — list nameplates currently seen on screen
- `/aoe record [seconds]`, `/aoe record stop`, `/aoe record clear` — record or clear local diagnostic measurements (then `/reload`)
- `/aoe reset` — restore defaults (asks for confirmation)

---

## What's Included in 1.0.0

- **Shaman Ground Area Circles:** Live 3D ground projection around each active Shaman totem with customizable colors per element, fill opacity, outline thickness, icon, remaining timer, and party-in-range count. **More classes are coming soon in future updates!**
- **Automatic Spell-ID Range Detection:** Reads spell radii dynamically from live spell tooltips by Spell ID across all 6 supported languages (`enUS`, `ptBR`, `deDE`, `esES`/`esMX`, `frFR`, `ruRU`), including automatic handling of swapped `ptBR` tooltip numbers on Strength of Earth and Grace of Air.
- **Accurate Camera & Waypoint Tracking:** Follows camera turns, tilts, zoom, running, jumping, and `Totemic Call`. Choose between keeping a nearby waypoint, using the waypoint only when your personal pin is free, or turning map-marker tracking off — your personal pin and nameplate settings are restored automatically.
- **Cleansing Advisor:** Movable visual/audio reminder suggesting Tremor, Poison Cleansing, or Disease Cleansing Totem when a dispellable effect is detected.
- **Experimental Visual Filter:** Try **DO NOT CLICK HERE (experimental)** on the Welcome tab for `2x`, `5x`, `8x`, and `10x` visual presets (works in the open world and dungeons outside combat, and restores your graphics CVars cleanly on exit).
- **Full-Size Settings Window (`1048×736`) with Scale & Themes:** Remembers its position, offers `75%`–`110%` scale, 3 themes, and instant switching across 6 languages.
- **Lightweight & Privacy First:** ~0.75 MB download, zero data leaves your PC, automatic recording is off by default (with 7-day auto-expiry), developer tools stay hidden unless enabled, and no other players' names are stored.
- **Public Addon API Only:** Uses only the game's public addon functions. Blizzard may change or disable them at any time.

---

## Screenshots

| Fire Totem ground circle (red desert) | Earth Totem ground circle (open grass) |
|---|---|
| ![Fire Totem ground circle](https://media.forgecdn.net/attachments/2474/616/screenshot-fire-totem-jpg.jpg) | ![Earth Totem ground circle](https://media.forgecdn.net/attachments/2474/617/screenshot-earth-totem-jpg.jpg) |

*AI-assisted artistic edits of real in-game footage: interface removed and scenery retouched. Actual in-game look differs.*

---

## DO NOT CLICK HERE (The Purple Campfire)

Click **DO NOT CLICK HERE (experimental)** on the Welcome tab out of combat (open world or dungeons) and the purple campfire roars up with **2x**, **5x**, **8x**, and **10x** visual presets built from your game's own graphics settings. Click again to switch it off and restore your previous CVars cleanly.

![Campfire illustration with the experimental filter on](docs/images/cover-welcome-lit.jpg)

*Campfire illustration (AI-assisted artwork) shown on the Welcome tab when the visual filter is active — not an in-game screenshot.*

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

All rights reserved. AoE King is free to download and use from its official **Wago Addons**, **CurseForge**, and **GitHub Releases** pages, and through third-party addon managers authorized by those platforms. Copying, modifying, redistributing, re-uploading, or selling any part of it (code, textures, texts) requires the author's written permission. See [LICENSE.txt](LICENSE.txt).

World of Warcraft is a trademark of Blizzard Entertainment, Inc. AoE King is not affiliated with or endorsed by Blizzard Entertainment.
