# AoE King — World of Warcraft: Forever (v1.1.2.0)

![AoE King: Welcome, travelers, join me by my campfire](docs/images/cover-welcome.jpg)

*Welcome, travelers, join me by my campfire.*

Created by **GiantCrab** for **World of Warcraft: Forever** (`1.60.1`, `Interface: 16001`).

**AoE King** paints the estimated reach of your area abilities on the ground (only on your screen), class by class, with live countdown timers, party-in-range counters and names, an optional top-down radar, cleansing alerts, and an experimental visual filter.

**New in 1.1.2.0** — Ground circles follow sudden camera moves more closely, and your own circles can now appear in dungeons and raids (experimental). [Read the release notes](release/curseforge-changelog.md).

> **Dungeons and raids are experimental:** Blizzard limits position data inside instances. Your own circles are estimated on level ground there, may need `/aoe align`, and hide when tracking is lost. Ground circles stay off in battlegrounds, arenas and scenarios. The experimental visual filter also works in dungeons.

---

## Download & Automatic Updates

AoE King **1.1.2.0** is sent to all three channels in one release. Each platform controls when its download becomes available.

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

- `/aoe config [tab]` — open settings (e.g. `/aoe config mage`)
- `/aoe ground` — toggle ground circles on/off
- `/aoe clear` — clear tracked totems
- `/aoe radar`, `/aoe lock`, `/aoe unlock` — toggle or position the optional top-down radar
- `/aoe export`, `/aoe import` — export or import a character profile
- `/aoe align` — align the camera in a dungeon or raid (`/aoe align 2` starts a two-point measurement near a wall)
- `/aoe anchor [1-4]` — recover a lost totem circle in a dungeon or raid
- `/aoe diag` — open a privacy-safe diagnostic report with your version, ready for **Ctrl+C**
- `/aoe reset` — restore defaults (asks for confirmation)

---

## What's Included in 1.1.2.0

| Class | On from the start | Optional |
|---|---|---|
| **Shaman** | Every totem, names of who is outside | Fire Nova around the fire totem |
| **Paladin** | Consecration | Edge of your aura, names of who is out of it |
| **Hunter** | Explosive Trap | Frost Trap, Volley, Flare, Freezing and Immolation Trap timers, pet too far, aspect and aura reach, check before the pull |
| **Mage** | Blizzard | Flamestrike, check before the pull |
| **Warlock** | Rain of Fire | Inferno, pet too far |
| **Druid** | Hurricane | Reach of Moonkin Aura, Tranquility and Wild Growth |
| **Priest** | Reach of Prayer of Healing | |
| **Rogue** | Distract | |
| **Warrior** | Reach of Battle Shout | |
| **Misc.** (every class) | | 35 kinds of dynamite, bombs, grenades and the like |

Optional features stay off until you turn them on.

- **Ground Circles:** Live 3D projection of each active totem or area with your colors, four edge strengths (Light, Medium, High, Very High), icon, and remaining timer. Only the edge is drawn, the ground inside stays clear.
- **Aimed Spells & Thrown Items:** Aim with the game's green circle. The addon's circle goes where you let go of the mouse button, the same spot the game uses. It is estimated on level ground.
- **Reach Notices:** One movable line with who is out of reach of your aura, shout or group heal, when your pet is too far, and what is missing before the pull (Hunter and Mage).
- **Automatic Spell-ID Range Detection:** Reads spell radii dynamically from live spell tooltips by Spell ID across all 6 supported languages (`enUS`, `ptBR`, `deDE`, `esES`/`esMX`, `frFR`, `ruRU`), including automatic handling of swapped tooltip numbers on Strength of Earth and Grace of Air.
- **Accurate Camera & Waypoint Tracking:** Follows camera turns, tilts, zoom, running, jumping, and `Totemic Call`. While you aim or have an area up, it keeps the map waypoint a few yards in front of you. Your personal pin and nameplate settings are restored automatically.
- **Cleansing Advisor:** Movable visual/audio reminder suggesting Tremor, Poison Cleansing, or Disease Cleansing Totem when a dispellable effect is detected.
- **Experimental Visual Filter:** Try **DO NOT CLICK HERE (experimental)** on the Welcome tab for `2x`, `5x`, `8x`, and `10x` visual presets (works in the open world and dungeons outside combat, and restores your graphics CVars cleanly on exit).
- **Full-Size Settings Window (`1048×736`) with Scale & Themes:** Remembers its position, offers `75%`–`110%` scale, 3 themes, and instant switching across 6 languages.
- **Lightweight & Privacy First:** a download of about 0.8 MB, zero data leaves your PC, no recordings, and no other players' names are stored.
- **Public Addon API Only:** Uses only the game's public addon functions. Blizzard may change or disable them at any time.

---

## Screenshots

| Fire Totem ground circle (red desert) | Earth Totem ground circle (open grass) |
|---|---|
| ![Fire Totem ground circle](https://media.forgecdn.net/attachments/2474/616/screenshot-fire-totem-jpg.jpg) | ![Earth Totem ground circle](https://media.forgecdn.net/attachments/2474/617/screenshot-earth-totem-jpg.jpg) |

*These images use edited game footage. The interface was removed and the scenery retouched.*

---

## DO NOT CLICK HERE (The Purple Campfire)

Click **DO NOT CLICK HERE (experimental)** on the Welcome tab out of combat (open world or dungeons) and the purple campfire roars up with **2x**, **5x**, **8x**, and **10x** visual presets built from your game's own graphics settings. Click again to switch it off and restore your previous CVars cleanly.

![Campfire illustration with the experimental filter on](docs/images/cover-welcome-lit.jpg)

*The Welcome tab shows this campfire illustration when the visual filter is active.*

---

## Reporting Bugs & Suggesting Ideas

- Open an issue using the [Bug Report template](.github/ISSUE_TEMPLATE/bug_report.md).
- Inside the game, click **Copy diagnostic** (or run `/aoe diag`) to copy a privacy-safe report with version, settings, and error logs — no character names, other players' names, or coordinates.

---

## Buy the Shaman a Coffee

![Shaman and traveler by the campfire with coffee](https://media.forgecdn.net/attachments/2474/696/coffee-small-gif.gif)

**There is always a seat for you by this fire.** Every feature of AoE King is free for everyone. If the circles helped your group or the purple fire made you grin, you can support future updates on **[Buy Me a Coffee](https://buymeacoffee.com/giantcrab)**.

---

## License

All rights reserved. AoE King is free to download and use from its official **Wago Addons**, **CurseForge**, and **GitHub Releases** pages, and through third-party addon managers authorized by those platforms. Copying, modifying, redistributing, re-uploading, or selling any part of it (code, textures, texts) requires the author's written permission. See [LICENSE.txt](LICENSE.txt).

World of Warcraft is a trademark of Blizzard Entertainment, Inc. AoE King is not affiliated with or endorsed by Blizzard Entertainment.
