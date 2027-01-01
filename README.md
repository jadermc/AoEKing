# AoE King

**Your Blizzard covers the whole pack. You swear it does.**

AoE King draws the edge of your area abilities on the ground. Now you can check.

Free addon for **WoW Forever** by **GiantCrab**. All nine classes. Only you see the circles. Type `/aoe` in chat to start, or click the crown on the minimap.

![Campfire illustration with the words: Welcome, travelers, join me by my campfire](docs/images/cover-welcome.jpg)

*Welcome, travelers, join me by my campfire. (Illustration, not a screenshot.)*

[Install](#install) · [Your class](#what-your-class-gets) · [Commands](#commands) · [Good to know](#good-to-know) · [Report a bug](#found-a-bug)

## You know these moments

- **The melee standing one step outside Windfury.** Your totems get a circle, and you get the names of who is outside. Still a skill issue, but now a visible one.
- **"Where did I put that Blizzard?"** The game's green circle goes away when you cast. This one stays, with the time left.
- **The trap nobody saw.** Dashed outline while it waits, solid when the game says it went off. Your tank still can't see it, so call it out.
- **The Battle Shout for an audience of one.** A short line tells you who is too far away.

![Two totems on the ground, each with its icon, timer and circle edge](docs/images/totem-circles.jpg)

*Real in-game capture: two totems with their timers. The edges are thin on purpose: you still need to see the floor.*

## What you get

- **Circles on the ground.** Only the edge is drawn, the inside stays clear. Pick your colors and one of four edge strengths.
- **Time left in the middle.** Totems can also show their icon and how many of your group are inside.
- **A cleansing warning for Shamans.** When the game reveals a fear, poison or disease, it suggests Tremor, Poison Cleansing or Disease Cleansing Totem. Sound starts off.
- **A check before the pull** (optional). Hunters get a reminder for a missing aspect, low ammo or an unhappy pet. Mages get one for missing armor, mana gem, water or food.
- **Things that go boom** (optional). 35 kinds of dynamite, bombs, grenades and the like, for every class.
- **A top-down radar** (optional), if you like your circles on a small map too.
- **Your style.** Three themes (Forever, Dark, Caverns of Time), window scale from 75% to 110%, and profiles you can copy to another character.
- **Six languages.** English, Deutsch, Français, Русский, Português (Brasil) and Español.

![Four thin circle edges in different colors around a character](docs/images/four-circles.jpg)

*Real in-game capture: four circles at once. The yellow diamond is the map waypoint the addon borrows.*

## What your class gets

| Class | On from the start | Optional |
|---|---|---|
| **Shaman** | Every totem with an area, names of who is outside, cleansing warning | Fire Nova around the fire totem |
| **Paladin** | Consecration | Edge of your aura, names of who is out of it |
| **Hunter** | Explosive Trap | Frost Trap, Volley, Flare, Freezing and Immolation Trap timers, pet too far, names of who is out of your aspect or aura, check before the pull |
| **Mage** | Blizzard | Flamestrike, check before the pull |
| **Warlock** | Rain of Fire | Inferno, pet too far |
| **Druid** | Hurricane | Names of who is out of Moonkin Aura, Tranquility or Wild Growth |
| **Priest** | Names of who is out of Prayer of Healing (a line of text, no circle) | |
| **Rogue** | Distract | |
| **Warrior** | Names of who is out of Battle Shout (a line of text, no circle) | |
| **Misc.** (every class) | | 35 kinds of dynamite, bombs, grenades and the like |

Optional means off until you turn it on.

![A troll Mage seen from behind casts Blizzard inside a golden circle in front of the Dark Portal](docs/images/troll-dark-portal.jpg)

*Blizzard at the Dark Portal, kept inside the edge. (Artistic illustration, not a screenshot. The in-game look will differ.)*

![A dwarf throws a grenade towards a golden circle on the cobblestones of Goldshire](docs/images/dwarf-goldshire.jpg)

*Grenade out in Goldshire, and you can see where it lands. (Artistic illustration, not a screenshot. The in-game look will differ.)*

## New in 1.1.2.0

- Circles follow sudden camera moves more closely, with smaller jumps after a quick nudge or a hard stop.
- The addon asks the game to fade the map waypoint diamond for a moment when you change zones.
- Slash commands are the same English words in every language.

## Install

You need WoW Forever (game version `1.60.1`, interface `16001`). No other addons. The download is about 0.8 MB.

| Where | How |
|---|---|
| **[CurseForge](https://www.curseforge.com/wow/addons/aoe-king)** | Search for **AoE King** in the CurseForge app and click **Install** |
| **[Wago Addons](https://addons.wago.io/addons/aoeking)** | Install with the Wago App or download the ZIP |
| **WowUp** | Click **Install from URL** and paste `https://github.com/jadermc/AoEKing` |
| **[GitHub Releases](https://github.com/jadermc/AoEKing/releases)** | Download the latest `AoEKing-*.zip` and install it by hand |

**By hand:**

1. Close the game. If you are updating, move the old `AoEKing` folder out of `AddOns` first.
2. Extract the ZIP into `World of Warcraft\_forever_\Interface\AddOns\`.
3. Check that `AddOns\AoEKing\AoEKing.toc` is there.
4. Log in, pick your language, and cast an area ability on open ground. Warriors and Priests get no circle, but a line with names when someone is out of reach.

## Commands

| Command | What it does |
|---|---|
| `/aoe` | Shows the commands in chat (`/aoeking` works too) |
| `/aoe config [tab]` | Opens the settings, for example `/aoe config mage` |
| `/aoe ground` | Ground circles on or off |
| `/aoe clear` | Clears your tracked totems and areas |
| `/aoe radar` | Radar on or off |
| `/aoe unlock`, `/aoe lock` | Move the radar, then lock it in place |
| `/aoe export`, `/aoe import` | Copy or paste a profile |
| `/aoe diag` | Opens a report for bug fixing, ready for **Ctrl+C** |
| `/aoe reset` | Restores the defaults (it asks first) |

On the minimap button, left-click opens the settings and right-click turns the circles on or off.

## 🔥 DO NOT CLICK HERE

There is a big button on the Welcome page. It says **DO NOT CLICK HERE (experimental)**. We both know what happens next.

Do it out of combat and the campfire turns purple, with four strengths of a visual filter: **2x**, **5x**, **8x** and **10x**. It is built from the game's own graphics settings. Click again and your old settings come back.

It can cost FPS, and 10x is the hungriest. It also ends when you reload or log out, and it is not available everywhere. The button did say not to.

![Illustration of the campfire burning purple](docs/images/cover-welcome-lit.jpg)

*The purple campfire from the Welcome page. (Illustration, not a screenshot of the filter.)*

## Good to know

- **Circles are estimates.** Use them as a guide, not as a ruler. Slopes, walls that push the camera in and moving a totem after you place it can put them off. Most aimed spells have only been tested in simulation, so tell me if one looks wrong.
- **Made for the open world.** Level ground works best, above all for spells you aim.
- **Casting on the run** can leave a circle a yard or two off. A very fast camera turn can shift it for a moment.
- **It borrows your map waypoint** while you aim or have an area up, then gives yours back. If it is slow to return, close the world map.
- **Shamans may see extra nameplates** while ground circles are on. The addon uses them to follow your totems. Turn the circles off and your nameplate settings come back.
- **Combat hides things.** The game shares less with addons in a fight, so names and warnings can go quiet.
- **Nothing is sent from your PC.**
- **Blizzard makes the rules.** AoE King only uses the game's public addon functions, and those can change.

## Found a bug?

1. Type `/aoe diag` before you reload and press **Ctrl+C**. The report has no names and no coordinates.
2. [Open an issue](https://github.com/jadermc/AoEKing/issues), paste it and tell me what happened.
3. Adding a screenshot? Crop out other players' names first.

Ideas are welcome there too. Small ones count.

## License

Created by **GiantCrab**. All rights reserved.

AoE King is free to download and use from its official CurseForge, Wago Addons and GitHub Releases pages, and through addon managers authorized by those platforms. Copying, modifying, redistributing, re-uploading or selling any part of it (code, textures or texts) requires the author's written permission. See [LICENSE.txt](LICENSE.txt).

World of Warcraft is a trademark of Blizzard Entertainment, Inc. AoE King is not affiliated with or endorsed by Blizzard Entertainment.

## Buy the Shaman a coffee

![A Shaman and a young traveler share a campfire and a mug of coffee](https://media.forgecdn.net/attachments/2474/696/coffee-small-gif.gif)

Every feature is free for everyone, coffee or no coffee. If the circles saved you a wipe, you can [share a mug here](https://buymeacoffee.com/giantcrab).

There is always a seat for you by this fire.
