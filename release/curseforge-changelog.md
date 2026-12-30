# AoE King 1.1.0.0

**All nine classes are in.** Each one has its own page with its main helper already on. Everything else is a switch away. Dynamite, bombs and grenades have circles too.

**New**

- **Shaman:** the names of who is outside your totems, and an optional edge for Fire Nova around the fire totem.
- **Paladin:** Consecration with its time left. Optional: the edge of your aura around you, and the names of who is out of it.
- **Hunter:** Explosive Trap, dashed while it waits and solid once the game reports that it went off. Optional: Frost Trap, Volley and Flare, a timer where you left a Freezing or Immolation Trap, a warning when your pet is too far, who is out of reach of Aspect of the Pack and Trueshot Aura, and a check of aspect, ammo and pet before the pull.
- **Mage:** Blizzard. Optional: Flamestrike, and a check of armor, mana gem, water and food before the pull.
- **Warlock:** Rain of Fire. Optional: Inferno, and a warning when your pet is too far.
- **Druid:** Hurricane. Optional: who is out of reach of Moonkin Aura, Tranquility and Wild Growth.
- **Priest:** who is out of reach of Prayer of Healing.
- **Rogue:** Distract with its time left.
- **Warrior:** who is out of reach of Battle Shout.
- **Thrown items:** 35 kinds of dynamite, bombs, grenades and the like, each with its own size. They are off by default. Turn them on under **Misc.** The circle stays for 3 seconds after the blast, so you can see what it reached.
- **Aiming:** use the game's green circle as always. The addon's circle goes where you let go of the mouse button.

**Better**

- **Totems cast on the run:** the circle, icon and timer now sit much closer to the totem. Before, they were 3 to 4 yards ahead of it, so you could stand inside the circle without the bonus. A yard or two can remain, because the game does not share the totem's exact spot.
- **Edges only:** circles no longer paint the ground inside them. Choose **Light**, **Medium**, **High** or **Very High** for the edge. Your colors stay.
- **Radar:** edges only there too, with no dark background. The size, range, background and fill sliders are gone. The size and range you had stay.
- **Cleaner window:** the test totems button, the developer tools and the recording controls are gone, together with `/aoe test`, `/aoe status`, `/aoe plates` and `/aoe record`. For bug reports, use **Copy diagnostic** or `/aoe diag`. If you had changed the map pin setting in the developer tools, it is back on Automatic.

**Good to know**

- Ground circles work in the open world. Blizzard hides positions in dungeons, raids, battlegrounds and arenas.
- Aimed circles are estimated on level ground. On slopes and stairs they can be off.
- So far we checked totems, a dynamite and a bomb in the game itself. The other new circles use the sizes in the game's own data for this version and were tested in a simulation. If one looks wrong to you, please tell us with **Send suggestion** on the Welcome page.

---

# AoE King 1.0.0

**First stable 1.0.0 release for WoW Forever (1.60.1)!** Shaman is ready today, and **more class updates are coming soon** in upcoming updates.

- **Ready for Release:** Removed `(beta experimental)` labels from the Shaman totem circles and cleansing totems warning across all 6 languages (`enUS`, `ptBR`, `esES`/`esMX`, `deDE`, `frFR`, `ruRU`).
- **Clear instance notice in chat:** When you enter a dungeon, raid, battleground, or arena with ground circles enabled, AoE King now shows a short one-time chat message explaining that your position is hidden there by Blizzard (no spam, resets back in the open world).
- **In-game help updated:** `/aoe` now lists `/aoe diag` (privacy-safe diagnostic report) in all 6 languages.
- **Everything from our beta cycle included:**
  - Definitive campfire artwork and clean class icons (~0.75 MB download).
  - Automatic Spell-ID range detection across all 6 languages (including the `ptBR` fix for Strength of Earth and Grace of Air Totems).
  - Full-size settings window (`1048×736`) with saved position, `75%`–`110%` scale, 3 themes, and 6 languages.
  - Accurate camera & map-pin tracking, `Totemic Call` support, and clean nameplate/pin restoration.
  - Privacy first: automatic recording is off by default (with automatic cleanup of old recordings from earlier betas), 7-day expiry, `/aoe record clear`, and zero other players' names saved.

*Ground circles work in the open world only (Blizzard blocks positions in instances). More classes are on the way soon!*

---

# AoE King 0.5.0-beta20

- **Definitive non-Christmas artwork & class icons:** Replaced the seasonal Christmas campfire pictures and Santa-hat sidebar icons with the definitive Welcome campfire artwork (filter off and on) and clean Welcome/class tab icons.
- **Even lighter download:** Removed all seasonal `-xmas` textures from the package (cutting the ZIP size down from ~1.28 MB to ~0.75 MB).

---

# AoE King 0.5.0-beta19

- **Full-size settings window restored (`1048×736`)** with the large Welcome campfire artwork and buttons, while keeping saved window position, optional window scale (`75%`–`110%`, `100%` default), and developer tools hidden until enabled.
- Includes everything from `0.5.0-beta18` (automatic Spell-ID ranges, clearer first-run notice with "Don't show again", **Copy diagnostic** button / `/aoe diag`, accurate map-pin tracking, privacy/recording cleanup, `DLSS 5` fix, and startup/frame stability).

---

# AoE King 0.5.0-beta18

- **Automatic range by Spell ID.** Totem and area ranges are read dynamically from each spell's tooltip by Spell ID, so Blizzard range updates apply automatically. Fixed wrong Portuguese tooltip numbers for Strength of Earth and Grace of Air Totems (30 yd) and updated Forever fallback values (including Mana Tide Rank 4).
- **Clearer first-run notice.** Explains that ground circles do not appear in dungeons, raids or battlegrounds (Blizzard hides player positions there) and adds a **"Don't show again"** checkbox.
- **Copy diagnostic button.** New safe report in the Diagnostics section (or `/aoe diag`) ready for Ctrl+C in bug reports, with version, settings and errors — no character names, player names or coordinates.
- **More accurate map-pin tracking** across every pin option ("If pin is free" now uses the same accurate camera tracker as "Automatic").
- **Compact settings window** (`860×620`) that remembers its position, lets you choose window size (`75%`–`110%`), and keeps developer tools tucked away until you enable them.
- **Stronger privacy & stability.** Automatic recording after login is off for everyone (and old auto-recordings are cleaned up), saved recordings expire after 7 days, `/aoe record clear` clears saved data, and error throttling keeps gameplay smooth if another addon or game change causes an error.
- **Small fixes:** clearer first-step hint pointing to the Shaman tab, `DLSS 5` typo fixed, and `Totemic Call` + nameplate restoration from beta17 included.

---

# AoE King 0.5.0-beta17

- **Totemic Call.** When you call your totems to you, their circles now move with them and keep their size and timer.
- **Your nameplate settings come back** when you turn the areas off, log out or finish a fight. Classes without circles no longer have their nameplates changed.
- Circles hold their place better while you use the mouse wheel, and they come back if the map marker was removed.
- **Restore defaults** now asks for a second click before it erases your settings. `/aoe reset` asks too.
- The 2-minute recording after login is now off unless you turn it on in the **Shaman** tab.
- The cleansing warning never keeps the names of other players.
- **Much smaller download.** The Welcome campfire pictures are now compressed. The file is about 1.3 MB instead of 5 MB, and the pictures look the same.
- Only the **Shaman** tab opens in this version. The other classes are listed as coming soon.
- **Ground circles follow the camera in a new way.** The tracking was rebuilt to keep them in place while you turn, tilt, zoom, run and jump, also when a totem is beside you, behind you or off the screen.
- Fixed: circles no longer slide away while you turn the camera with the right mouse button, run or use the mouse wheel.
- Circles shake less while you run. They adjust when a wall or a tree pulls the camera in or lets it go, and when your character changes size.
- Choosing a quest while totems are up no longer hides the circles. The game follows your quest again when the totems are gone.
- While totems are up, the map marker stays a few yards in front of you. It moves as you turn or run and rests when you stand still.
- `/aoe record 60` now compares the circles with the game and shows in chat how many pixels they were off. The marker blinks on the minimap while it records.
- If addon files are missing after a manual copy, the chat now names them.
- New **10x** strength for the experimental filter, the strongest step. It adds more contrast, deeper shadows, stronger glow and sharpening, and a colored lens fringe at the screen edges.
- More natural light at every strength: brighter mid tones, softer contrast and a cooler daylight haze. At night, colors are closer to white and less yellow.
- The tents in the Welcome campfire picture are now plain canvas.
- New suggestion box on Welcome. Write your idea for the next update and click **Send suggestion**. Copy the ready message and paste it in the comments on this page.
- When the experimental filter is on, a small **AoE King** window opens with **On/Off**, **2x**, **5x**, **8x** and **10x**. Drag it anywhere.
- Every circle, radar and profile option is now in the **Shaman** tab. Scroll down to see them all.
- Brighter tab icons for Welcome and every class.
- Try **DO NOT CLICK HERE (experimental)** on Welcome. The filter stays on in dungeons. The campfire turns purple and **2x**, **5x**, **8x** and **10x** appear below it, each one stronger. The preset sharpens the image, deepens contrast and shadows and blends daylight, indoor and night grades without lifting the blacks. Click again to switch it off and restore your settings. Available graphics settings and performance vary by client.

Ground circles are experimental. The overlay temporarily uses the map waypoint. Slopes, blocked views and Totemic Projection can affect alignment.
