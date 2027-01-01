# AoE King – Changelog

## 1.1.2.0 - 2027-01-01

**Steadier circles while the camera moves**

- Ground circles follow sudden camera moves more closely. The jumps after a quick nudge or a hard stop are smaller. A very fast turn can still shift them for a moment.

**Experimental: your own circles in dungeons and raids**

- Your own areas can now be drawn in dungeons and raids, on level ground. They hide when the addon loses track of your position.
- If the addon needs a reference, stand still and out of combat with the camera behind you, put the cursor between your feet and type `/aoe align`. If the guide opens, click between your feet inside the two lines. If a yellow bar appears, scroll until it touches your feet and click again to confirm. Repeat this after you rotate the camera.
- If the circle of an active totem is missing, type `/aoe anchor`, choose the element and click the base of the totem when prompted. The radius and the timer stay the same.
- Both actions can also be assigned under Key Bindings.
- This part is new and has been checked mostly in simulation. Slopes, walls and data the game hides can put a circle in the wrong place. Battlegrounds, arenas and scenarios remain off. If something looks wrong, copy `/aoe diag` before you reload.

**Other changes**

- The addon lets go of its map waypoint during zone changes and asks the game to fade the waypoint diamond for a moment. Your own waypoints are left alone.
- Slash commands are the same English words in every language, also in the translated help.

## 1.1.1.0 - 2026-12-31

**Smoother circles at close range**

- Move up to the edge of a large area and the outline stays round. AoE King adds shorter line segments where the curve needs them and skips arcs outside the screen.
- Your edge strength, colors and timers stay the same. Centers stay clear, and waiting traps keep their dashed outline.
- AoE King waits for a readable map before restoring your waypoint and quest tracking. A new pin you place nearby takes priority.
- Diagnostics can still open when a camera setting is unavailable. The addon starts in English and keeps your chosen language and saved profiles.

**Where it works**

Ground circles are available in the open world. They remain off in dungeons, raids, battlegrounds and arenas. The new outline changes how the edge is drawn. Spell radii and buff ranges are unchanged.

## 1.1.0.0 - 2026-12-30

First public version since 1.0.0. It holds the unpublished 1.1.0 and 1.1.1-beta1 below, the test versions beta2 to beta4, and the fixes from the first recording of thrown items in the game.

- **Nine classes and Misc.** (`Aim.lua`, `Keys.lua`, `Notice.lua`, `Reach.lua`, `Ready.lua`): circles for Consecration, Explosive and Frost Trap, Volley, Flare, Blizzard, Flamestrike, Rain of Fire, Inferno, Hurricane and Distract, a mark with the time left for Freezing and Immolation Trap, 35 thrown items, who is out of reach of an aura, a shout or a group heal, the pet that is too far, and a check before the pull for Hunter and Mage. Each class starts with its main helper only.
- **The spot of an aimed spell is where the button is let go.** In a recording of a dynamite and a bomb, the game's targeting circle went away on the frame of the release, both times. The addon used the press, so a mouse or a character that moved during the click left the circle beside the area, and a button held for more than 0.25 s left no circle at all. Now both the press and the release are measured and the release counts. If the release cannot be measured, the press stays.
- **Time in the air.** The speed of each thrown item comes from the client's tables (14 yd/s, 25 for four of them, none for Stratholme Holy Water), so the circle stays for 3 s after the blast at any distance.
- **Sizes checked against the client's tables** of 1.60.1.71619: 61 spells and items agree. Stratholme Holy Water was wrong: its text says 10 yd, its effect has 5.
- **Seen in the game:** totems, one dynamite (5 yd, thrown 16 yd) and one bomb (3 yd, thrown 21 yd). The other aimed spells use the same code with the client's sizes and are proven in simulation only.
- **Edges only.** No fill on the ground, on nameplates or on the radar, and none left in old profiles. Four edge strengths replace the fill, outline and opacity settings.
- **Player version without test tools.** `/aoe test`, `/aoe status`, `/aoe plates`, `/aoe record`, the test button, the developer box and the marker mode live in `Dev.lua`, which the package leaves out. A profile that had them on cannot bring them back. The map pin setting that lived there is back on "Automatic" for everyone: aimed circles need the pin, and the setting is gone.
- **One chat notice for every class:** without a usable marker, the chat spoke of a totem's nameplate to a Mage as well. Classes with their own areas now read "Your areas are not on screen".
- **Checks:** aimed throws are also tested with the camera and the character moving, at 15 to 144 pictures a second. The package refuses a translation that lost its letters: in the test versions, four languages had one such text.

## 1.1.1-beta1 - 2026-12-29 (test version, not uploaded)

- **Totems cast on the run, finer:** 1.1.0 took off the same 0.2 s from every cast, but how old the server's position is should change from cast to cast, from nothing to half a second. The addon now follows what the game tells the server: your position at a start, a stop, another key, a jump, a landing, a turn, and every half second in between. The totem is put near the last of those before the key. **Not proven in this game:** the rules come from packets of older clients measured by others. The three casts on the run on video and the recordings do not decide between them and a fixed delay, so a quarter of the place still comes from the average age (0.25 s). In simulation the mean error at a run falls from 0.8 to 0.4 yd if the rules hold; if the delay is something else it can be the larger one.
- After a long straight run the beats may have slipped by a part of a picture each: the middle of the two possibilities is used. A key pressed right at a beat can still be half a second off. After a portal in the middle of a run the old rule is used until the next stop, key, jump or turn.
- **Keys pressed before the last cooldown ended:** counted back by the time the answers have been taking.
- **Test versions only:** a small diary of the last 14 casts of Strength of Earth (`AoEKingDB.casts`), all measured from the totem: no coordinates, no names. The public version never writes it.
- Casts standing still are where they were in 1.1.0. What changed there: stopped less than 0.2 s before the key and off again at once (nearer now), and a key pressed too early while turning on the spot. `Camera.lua` and `Nav.lua` are the same files; Consecration cast on the run uses the same rule as the totems.

## 1.1.0 - 2026-12-28 (test version, not uploaded)

- **Totems cast on the run:** the circle, its icon and its timer were put 3 to 4 yards ahead of the totem, so you could stand inside the drawn circle without the Strength bonus. The game says "cast" only after the server answered, and the server had you further back. The addon now keeps your last positions, times each cast (`UNIT_SPELLCAST_SENT` to `UNIT_SPELLCAST_SUCCEEDED`) and uses the position the server had. A cast standing still, or right after a stop, is exactly at you, as before. In the recordings of 24 and 28 December the circle now agrees with the bonus in 6 of 6 observations (1.0.0: 4 of 6). On the run 1 to 2 yards can remain: the game does not say where it put the totem.
- **Keys pressed before the last cooldown ended, slow and fast networks:** the game's own latency tells how long an answer may take.
- **Paladin: Consecration.** 8 yards, all five ranks, for its 8 seconds, with its own tab, color and test area in the 6 languages. It uses the same position and camera as the totems. A Paladin's nameplate settings are left alone.
- **Recording:** says whether the totem's bonus is there (yes, no, or hidden by the game); it always said "?" while the bonus was absent. It also stores the wait of each cast.
- `Camera.lua` and `Nav.lua` are unchanged: the marker in front of you works as in 1.0.0.

## 1.0.0 - 2026-12-26

- **First stable 1.0.0 release for WoW Forever (`1.60.1`, Interface `16001`)!** Shaman ground circles, cleansing advisor, top-down radar, 6 languages, 3 themes, and the experimental purple campfire visual filter are ready. **More class updates are coming soon** in upcoming updates.
- **Removed `(beta experimental)` labels** from the Shaman totem circles and cleansing totems warning titles across all 6 languages (`enUS`, `deDE`, `esES`/`esMX`, `frFR`, `ptBR`, `ruRU`).
- **One-time instance chat notice:** entering a dungeon, raid, battleground, or arena now shows a short localized notice once in chat explaining that ground circles are hidden because Blizzard hides player positions in instances (resets when returning to the open world; never spams).
- **Updated `/aoe` help & metadata:** added `/aoe diag` to the in-game `/aoe` help output in all 6 languages, updated fallback version in `Core.lua` to `1.0.0`, added `## X-License: All Rights Reserved` to `AoEKing.toc`, and updated `LICENSE.txt` and `README.txt`.
- Includes all improvements through `0.5.0-beta20`: definitive non-Christmas campfire artwork and clean class icons (~0.75 MB lightweight package), dynamic Spell-ID ranges with `ptBR` fix, `Totemic Call` support, full-size `1048×736` window with saved position & scale, `/aoe diag` zero-PII diagnostic popup, and automatic recording disabled by default with 7-day expiry.

## 0.5.0-beta20 - 2026-12-25

- Switched to the definitive non-Christmas Welcome campfire artwork (`Media/campfire.jpg`, `Media/campfire-lit.jpg`, optimized 1024×512 progressive JPEG) and clean class/Welcome tab icons (`Media/icon-*.tga`, no Santa hats).
- Removed all 12 seasonal Christmas media files (`Media/campfire*-xmas.jpg`, `Media/icon-*-xmas.tga`) and disabled seasonal switching in `Config.lua`, reducing the packaged download size significantly.
- Updated `tests/check_package.lua` and `tests/run_tests.lua` to enforce the absence of `-xmas` assets and verify definitive art and icons on every date.

## 0.5.0-beta19 - 2026-12-25 (local field test, not uploaded)

- Restored the full-size settings window (`1048×736`, `216` sidebar, full Welcome campfire art `736×414` and large filter button `576×88`) per owner preference, keeping saved screen position across sessions, optional window scale (`75%`/`85%`/`100%`/`110%`, defaulting to `100%`), hidden developer tools, and all beta18 improvements.

## 0.5.0-beta18 - 2026-12-25 (local field test, not uploaded)

- Dynamic Spell-ID radii across all classes and future skills: AoE King now reads range directly from each spell's tooltip by Spell ID, automatically adapting to any Blizzard balance update. Fixes the inverted placeholders in Portuguese tooltips for Strength of Earth Totem and Grace of Air Totem (30 yd instead of 7–89 yd), and updates fallback values in `Data.lua` to Forever defaults (30 yd / 300 s, Searing Totem per-rank 30–55 s, Mana Tide Rank 4 `1325256`). Validated across 408 real tooltips in all 6 languages.
- First-run disclaimer (`AoEKingNotice`) now explains that ground circles do not appear in dungeons, raids or battlegrounds (Blizzard hides unit positions there), and keeps showing on startup until the player checks "Don't show again".
- Clearer first-step chat hint across all 6 languages naming the Shaman tab and the test-totem button.
- Safe bug-report diagnostics (R9): added a **Copy diagnostic** button (always visible in Diagnostics, also `/aoe diag`) that generates a ready-to-copy report with addon version, client build, locale, class, settings, CVars and recent versioned errors/stacks, with zero player names, realms, GUIDs or coordinates. Errors forward once per unique error to `geterrorhandler()` (BugSack compatible), and stale error logs from older addon versions clear automatically on upgrade.
- Privacy and recording cleanup: automatic 2-minute login recording is disabled by default and turned off for existing profiles (migration v12), old automatic recordings are deleted, saved recordings expire after 7 days, `/aoe record clear` wipes saved data, and non-totem player names/GUIDs are never recorded.
- Accurate camera tracking for every map-pin mode: "If pin is free" and legacy "Always" now use `Camera.lua` instead of legacy `Track.lua` ("Always" removed from the UI and migrated to "Automatic").
- Compact settings window (`860×620`) with window scale options (`75%`/`85%`/`100%`/`110%`), saved screen position across sessions, and developer tools hidden behind "Show developer tools".
- Startup and runtime resilience: `Profile.Init` and every event registration are isolated (`ns.SafeRegisterEvent`), `ns.Safe` throttles error bursts (3 logs + `(throttled)` per 10 s), and `Ground.lua` pauses `OnUpdate` after 5 consecutive errors until `Apply()`.
- Text fix: `DLLS 5` -> `DLSS 5` across all 6 languages.
- Package checks (`tests/check_package.lua` and `tests/release_regressions.lua`) verify `SavedVariables`, `Interface`, `Bindings.xml`, all `Media/*.tga` and `Media/*.jpg` textures, and the diagnostic report.

## 0.5.0-beta17 - 2026-12-25 (local field test, not uploaded)

Everything below is proven in the simulator only (383 tests), not yet in the game.

- Totemic Call (spell 437009): the circles of the totems that are up move to the player with their size, timer and nameplate, in every language and whatever the order of the game's events. Before, they stayed behind or, in combat, turned into unnamed 20-yard circles. Where the game really puts each totem, and what it does with totems farther than 30 yards, still has to be seen in the game. No radius is measured from a totem moved this way.
- Nameplate settings come back when the areas are switched off, at logout and after the fight. They are kept per account, so a second character no longer takes our values for the player's. Classes without circles no longer have their nameplates changed.
- Circles come back with the next totem after our map pin was removed. A failing recording no longer erases the circles. Nameplates no longer stay invisible when the areas are switched off with a totem out.
- Circles hold their place while the mouse wheel changes the distance. Less memory and processor time per frame.
- Restoring the defaults asks first: a second click on the button, or `/aoe reset` twice within 8 seconds.
- After the first notice, the chat names the next step (crown icon, then Show test totems).
- The recording after login is off for new characters. Saved profiles keep their choice.
- Cleansing warning: names of other players are never kept, and the list stops at 200 enemies.
- Login runs in separate steps: one that fails no longer leaves the player without circles.
- The Hunter preview speaks of how far a trap reaches, not of where it triggers.
- New tests: `tests/restore_regressions.lua` and `tests/beta17_regressions.lua`.

## 0.5.0-beta16 - 2026-12-25 (local field test)

- The four Welcome campfire pictures are now JPG (1024 by 512, quality 90, full color resolution) instead of uncompressed TGA. They were 92% of the download. Nothing else in the addon changed.
- `tests/check_package.lua` reads the JPG headers and fails if a large campfire TGA comes back. The TGA originals are kept outside the addon.
- JPG has not been seen in the game by us yet. Another addon for the same game version loads the same kind of JPG.

## 0.5.0-beta15 - 2026-12-23 (local field test)

- Retune the filter's light on three new night clips from the owner that switch the reference filter off and on. More gamma and less contrast at every strength, Brightness is no longer lowered, the night tint is close to white instead of yellow, and 10x has a higher glow floor (0.65 to 0.80).
- The new values come from a simulation on the clips, not from the game. Lamp halos, wet reflections and light bouncing on the ground cannot be copied by an addon.

## 0.5.0-beta14 - 2026-12-23 (local field test)

- The small filter window has only On/Off, 2x, 5x, 8x and 10x. The live values are gone and the background is more opaque (90% to 97%). Off keeps the window open, so the same button turns the filter on again.
- The options behind the gear (other players' totems, drawing, radar, profile and recording) moved into the Shaman tab, below the cleansing warning. The tab scrolls. The gear and the Advanced page are gone; `/aoe config radar`, `/aoe export` and `/aoe import` jump to their section.
- The short description in the addon list no longer speaks only of totems.

## 0.5.0-beta13 - 2026-12-23 (local field test)

- Use the owner's official logo. The ring and crown, without letters, are the icon in the addon list, on the minimap button and in the settings window. New file: `Media/logo.tga` (`tools/make_logo.py`). `release/logo-400.png` is the owner's 400 by 400 file, unchanged.

## 0.5.0-beta12 - 2026-12-23 (local field test)

- Replace the normal Welcome pictures (filter off and on) with the owner's new ones, with clean tents. They take over from the Christmas pictures by themselves on January 1, 2027. Changed files: `Media/campfire.tga` and `Media/campfire-lit.tga`.

## 0.5.0-beta11 - 2026-12-23 (local field test)

- Fix the circles that slid away while the camera turned with the right mouse button. The owner's one-minute recording with beta10 (33 pictures a second) shows what is late in the game: only the reading of the map marker is one picture old. The character's position and facing already belong to the picture being drawn. The tracker treated all three as old.
- With the right button held, take the turn of the camera from the character's facing, also in the first picture of a sudden turn. The same goes for turning with the keys while the camera follows.
- Follow the mouse wheel for the picture being drawn.
- Correct the timing in the test world and add six tests at 33 pictures a second.

## 0.5.0-beta10 - 2026-12-23 (local field test)

- Show the owner's Christmas pictures on Welcome, with the filter off and on, and Christmas tab icons until December 31, 2026 on the computer's clock. The normal art returns by itself. New files: `Media/campfire-xmas.tga`, `Media/campfire-lit-xmas.tga` and ten `Media/icon-*-xmas.tga`.
- Open only the Shaman tab among the classes. Mage and Hunter join the "coming soon" list and have no page, also from `/aoe config mage`.
- During the season the "coming soon" icons are dimmed instead of gray.
- Add `tools/make_xmas_art.py` and `tools/make_icons_xmas.py`.

## 0.5.0-beta9 - 2026-12-23 (local field test)

- Rebuild how the ground circles follow the camera (new file `Camera.lua`). The recordings of December 18 and 21 show circles that jump, flatten, swing or vanish while the camera turns. The map marker stood near a totem. Beside or behind the character, one marker reading fits several cameras or hardly shows a turn. Off the screen there is no reading at all.
- Keep the marker a few yards ahead of the character on the screen, where one reading has one answer. It moves while you turn or run and rests while you stand still.
- Follow the angle, tilt, distance and their speeds from picture to picture. A reading that does not fit is explained from the last readings (sudden turn, wall, mouse wheel) before the circles use it. A short gap in the readings no longer hides them.
- Draw for the next picture. The recordings show the drawing about one game picture behind the scene.
- Use the finer position from the map instead of the one rounded to 0.1 yd, so circles shake less while running.
- Keep the circles on the ground while the character jumps.
- Learn the height the camera looks at for each body: on foot, mounted and each animal form. Measure it again when it stops fitting: after a wrong value, or when the character grows or shrinks, standing still, running or turning the view.
- Handle a wall that holds the camera in, lets it go again or is already there when the first totem drops, and a view that jumps in front of a wall.
- Find the camera from the first totem on while the zoom is still moving, with the view turned away and right behind a tall character. With the world map open at that moment, the circles come when it closes.
- Keep the circles when you choose a quest while totems are out. The last quest you chose is followed again when the totems are gone.
- Draw the visible part of an outline when its totem is behind the camera.
- `/aoe record` stores every picture, compares the drawn circle with the marker twice a second and shows the average and the largest error in the chat. A recording started by hand is kept for a day. The automatic one after login no longer replaces it.
- Rename the marker option "On my totems" to "Automatic", because the marker no longer stands on the totem. "Always" and "If pin is free" keep the earlier tracker.
- Name the missing files in the chat when the addon folder was only partly copied. The game skips them without a word.
- Development build: add `/aoe pin why`, `edge`, `old`, `lead` and `jump`.
- Add tests that move the camera picture by picture with the delay seen in the real game. One of them follows the camera path of a recording at 40, 60 and 100 pictures per second.

## 0.5.0-beta8 - 2026-12-22 (local field test)

- Add a 10x strength to the visual toggle, after 2x, 5x and 8x. It pushes contrast, gamma, sharpening, ambient occlusion, shadows and glow further, deepens the color grade and the vignette, and adds a colored lens fringe at the screen edges. The live window has a 10x button and shows the fringe as Aberration.
- Retune the light after a closer review of the reference videos. They brighten the mid tones, keep the highlights and blacks, and show no glow or real color fringes. 5x and 8x now use less glow, 8x relies more on gamma than on contrast, and the daylight haze is blue-gray and no longer brightens the top of the screen.

## 0.5.0-beta7 - 2026-12-22 (local field test)

- Repaint the tents in the Welcome campfire picture, in both the normal and the lit version. They now show plain canvas without game logos.

## 0.5.0-beta6 - 2026-12-22 (local field test)

- Add a suggestion box on Welcome. Send turns the text into a ready message with the version, class and language. A window shows it with the addon page address so it can be copied and posted in the comments. Unsent text is kept between sessions.
- Add a small movable "AoE King" window that opens with the visual toggle. It shows the light, contrast, gamma, sharpening, shadows, glow, vignette and sky haze in real time, with the previous value in gray, and has the 2x, 5x and 8x buttons. Its position is saved. The X hides it until the next activation.
- Draw new tab icons for Welcome and each class, with brighter colors and class themes.
- Move the author credit from Welcome to the sidebar, under the language button, in small blue text.
- Fix accented letters in the instance notice for German, Spanish, French, Portuguese and Russian.

## 0.5.0-beta5 - 2026-12-21 (local field test)

- Add 2x, 5x and 8x strength buttons under the visual toggle while it is on. The choice is saved for the account and can change at any time. Settings changes wait until combat ends.
- Rebuild the visual preset around contrast, gamma, sharpening, ambient occlusion, shadows and a tight glow. A neutral color grade replaces the added light, so blacks stay dark. Night adds a vignette, daylight adds a light sky haze.
- Show the author credit in neutral gray in every theme.

## 0.5.0-beta4 - 2026-12-21 (local field test)

- Keep the visual preset active in dungeons. Ground circles still require open-world position data.
- Show a localized FPS warning under the active state and a small author credit on Welcome.

## 0.5.0-beta3 – 2026-12-21 (local field test)

- Keep the same usable waypoint across totem casts, read the stored position, reject stale samples and stop moving the marker while the client cannot project it.
- Separate camera calibration from trial fits. Track fast turns, side views, obstruction and recovery after gaps. Include missing readings and placement counts in local diagnostics.
- Replace the welcome signature with a localized visual toggle, alternate campfire image and optional per-session lighting preset. Restore the previous graphics settings when possible.

## 0.5.0-beta2 – 2026-12-21 (local field test)

- Use the latest reliable navigation reading during turns, retain the calibrated distance and stop projecting stale poses when tracking is lost. Reduce waypoint movement after calibration and check for a player replacement even while parked.
- Track the camera moving out from behind an obstacle. Suppress ground circles inside instances.
- Add the first-run account notice, a larger Welcome panel with the supplied campfire art and a language picker below the themes. Move area appearance controls to Shaman.
- Add motion, minimap, instance, first-run, localization and package checks. A new in-game recording is still needed.

## 0.5.0-beta1 – 2026-12-21 (packaged locally)

- The public package credits Muumuuhummuh Bonebreaker. Live validation is pending.
- English is the default for all clients. The flag menu switches between English, German, French, Russian, Brazilian Portuguese and Spanish without reloading. The choice is shared by the account.
- Class names, totem labels and alerts follow the selected language. The tracker still uses the original spell names for matching.
- Spell descriptions can use French or Russian distance units, including nonbreaking spaces.

## 0.4.31 – 2026-12-20 (developer build)

- The addon releases its waypoint after the last totem, when position becomes unavailable, or when ground areas are disabled. It remembers the previous pin and tracking choice across a blocked logout. A newer player pin takes priority.
- The regular sweep retries deferred cleanup after closing the map. Waiting for combat to end before restoring the navigation text no longer blocks the next cast.
- Recording tolerates totems cast without coordinates. The local diagnostic now compares the tooltip, learned, table and displayed radii for each sampled spell.
- The seven navigation samples now cover the same 1.5 yd radius evenly. The camera remains under player control.
- The settings command accepts a tab name, including `/aoe config shaman`.
- Normal recording and status checks leave saved camera views untouched. Only an explicit developer probe may save a view.
- Characters with a blank realm can use the normalized realm name. The original profile is retained and an existing realm profile always wins. Profile imports also preserve switches set to off.
- Development commands stay in the private build. The public packaging check excludes both developer modules and the internal changelog.

## 0.4.30 – 2026-12-14 (developer build)
### Shaman tab
- The switch for the circles moved here: "AoE circle around the totems (beta experimental)", with its status.
- Circle colors: one per element, with its name under it (Fire, Earth, Water, Air).
- No more sizes set by hand: each totem's area is read from the spell's own text (what the game shows in its
  tooltip), so Forever's changes and talents that widen totems are followed. Old hand-set sizes and per-totem
  colors are cleared once.
- New "Cleansing totems warning (beta experimental)": the right totem's icon and a short line at the top of the
  screen when Tremor (fear, charm, sleep), Poison Cleansing or Disease Cleansing Totem would help. It reads the
  debuffs on you and your party and your loss of control when the game allows it, and learns which enemies
  fear, poison or sicken you (by name, from the second time). Quiet when that totem is already down. Sound off
  by default; "Move the warning" lets you drag it. In dungeons Forever hides the enemies' names from addons.
### Developer
- `/aoe pin threat`: what the warning can read right now (debuffs, loss of control, nameplate names, instance).

## 0.4.29 – 2026-12-14 (developer build)
### Settings window: one tab per class
- Side menu: General, then Shaman, Mage and Hunter (open), then Warrior, Paladin, Rogue, Priest, Warlock and
  Druid grayed out with a small yellow "coming soon". Class names and icons come from the game.
- Shaman: the element colors (moved from General) and the per-totem sizes and colors (the old Totems tab).
- Mage and Hunter: what is planned for them, as cards marked "coming soon".
- The technical options (map pin, radar, profile, recording) open from the gear next to the close button;
  clicking the gear again goes back to the tab you were on. Old names (/aoe config totems) still work.

## 0.4.28 – 2026-12-13 (developer build, tested live in the owner's game)
### The camera from the navigation marker, with a still pin ("micro marker")
- The marker now visits 7 points within 1.5 yd of one of your totems. On the minimap the pin moves about one
  pixel (3 yd), and only while the camera moves; a still camera parks it. Each reading is a different exact
  ground point, so the whole camera is fitted: turn, tilt, real distance (walls, trees) and aim height.
- Live check (new `/aoe pin edge 20`): now and then the marker goes to a point ON the area's edge, 20 yd away,
  and the game's own screen position is compared with the drawn circle. That reading is never used in the fit.
  Results in the owner's game (Un'Goro, zoom 39): still camera 0.06-0.3 px; slow orbit 1-3 px while dragging;
  mouse-wheel zoom 1-2.5 px for half a second; reading noise 0.01 px.
- Camera moving by itself (the game easing it back out after a tree): a distance rate is fitted on the short
  window, and the long still window is used only while nothing moved. Live: 10 px for half a second (was 23 px
  for a second and a half).
### Fixed
- The circle shook while the camera drifted slowly (the owner's 12:04 video, measured frame by frame against the
  ground: it stood still, then jumped). The parked marker point sits next to the camera's pivot, where a turn
  barely moves it, so its 0.75 px tolerance let the circle's edge drift up to 30 px before anything moved.
  The tolerance now follows the lever (0.5 px at the edge) and the readings' noise, a slowly drifting camera
  is no longer parked, and its recent readings are kept when it unparks. Simulator, 0.5 deg/s drift with no
  input: worst 0.40 px (was 29 px).
- Totems standing before a `/reload` had no area until cast again: they are kept on unload and restored on
  login if the same totem is still up (same slot and start time).
- In nav mode the totems' names and bars came back every frame (the drawing gave the plate's look back right
  after hiding it). They stay hidden now, and come back when the area goes.
- A camera hold whose "Stop" never comes (the owner's mouse wheel calls MoveViewOutStart only) counted as camera
  input forever. Mouse buttons are now asked directly; a view key counts for 1 s.
- After a parked camera moved, one point next to the camera's pivot was solved alone (up to 80 px off). The
  last camera is held for the 2-3 frames until there are 3 new points.
### Developer tools (removed for the beta)
- `/aoe pin edge <yd>|0`, `/aoe pin log` (half-second rows in SavedVariables: mode, fit, check, edge, input),
  `/aoe pin micro <yd>|on|off`, `/aoe pin why` (why nothing is drawn).

## 0.4.19 - 0.4.27 – 2026-12-13 (developer builds, summary)
- 0.4.19-0.4.21: probes and recordings of the tracker in the owner's game.
- 0.4.22-0.4.25: the area drawn on the totem's own nameplate (disc + ring in a neutral color, totem icon framed
  in the element's color), names and bars of the totem plates hidden.
- 0.4.23: still pin on one totem (navAnchor "fixed"), camera from that one point.
- 0.4.26: camera input hooks (42 functions): while you drag, the tilt and turn are solved again; otherwise kept.
- 0.4.27: on a cliff the marker sits at the player's height, so the areas hang on the totems' plates, lowered to
  their feet (altitude zero).
- API exploration: 11,165 functions in 272 C_ groups scanned, 369 getters called; none gives the world camera.
  Nameplates and unit frames cannot be measured (FrameMeasurement restricted); SetCursorPosition is blocked;
  GetCursorDelta is 0 while dragging; only the navigation marker is projected by the game and measurable.

## 0.4.18 – 2026-12-13 (developer build for the live session)
### Performance (Frame rate dropped when placing a totem)
- The drawing sent about 480 changes to the game per area on every frame, even when nothing moved. Each one makes
  the game lay the interface out again. Now only real changes are sent (0.01 px threshold). With a still camera
  and the marker parked, an area costs nothing; while turning, about 180 per area.
- Tracker restarts (24 fits in one frame) at most once every 0.5 s while a camera is known.
### Developer tools (removed for the beta)
- `/aoe perf`: panel with FPS, AoE King's time per frame, the game's addon profiler (AoE King, all addons, top 5),
  marker moves per second, parked, camera. `/aoe perf marker`: marker on/off to compare.
- `/aoe pin scan | poi | icons <s> | near <s>`: tests to hide the minimap pin.

## 0.4.17 – 2026-12-12
### Fixed (The outline shimmered in the 19:52 video)
- Measured frame by frame (1039 frames, 30 fps): the camera was still (ground moved 0.03 px per frame), yet the arcs
  moved 0.5-1 px back and forth. That is 0.4.15 re-measuring the camera every frame, with tiny noise. On a
  1.5 px line, the game's pixel snapping turns that into whole-pixel jumps: the shimmer. Two fixes:
  outline lines and fill pieces no longer snap to the pixel grid (SetSnapToPixelGrid(false),
  SetTexelSnappingBias(0); both exist on Forever's Line and Texture), and the parked marker of 0.4.16 holds a
  still camera exactly (zero change from frame to frame instead of up to about 1 px).
- Checked: the game has no newer way to put a world point on the screen. Nameplates can't be measured on
  Forever, so the navigation marker stays the method.

## 0.4.16 – 2026-12-12
### Fixed (the owner's 0.4.15 test, Temple of Zin-Malor, and a minimap video)
- My totems are now drawn where their ground is whenever the camera comes from the marker. Until now, a totem
  whose nameplate was on screen was hung on that nameplate, placed with a guessed plate height (2.5 yd for every
  totem). The real height is unknown and cannot be measured on Forever, so the circle sat off by about 40 px per
  yard of that guess, and the offset changed as the camera tilted or zoomed.
- A wrong saved aim height can no longer lock the tracker. 0.4.14 had left 1.70 yd (the camera aims at 2.25):
  every fit then missed by about 3 px, the drawing fell back to the nameplate mode (the flicker in the test), and
  learning crawled for 8 s. When the normal fit misses, it now runs again with the aim height free and draws with
  that value at once. Three estimates that agree replace the saved value. On the three real probes, 1.70 is
  corrected in 1.1-1.6 s; in the simulator, in 0.8 s.
### Changed
- Calmer minimap: when the camera has been still for half a second, the marker stops visiting points and stays
  on one. The camera is the same as long as that point stays where it should (within 0.75 px). Turning,
  walking or zooming moves it, and the marker starts visiting points again in the same frame (0.00 px in the
  simulator; a slow 3 deg/s drift stays under 1 px). While the camera moves, the pin still moves (that is what
  measures the camera).
- Tracker: when the normal fit misses (a camera hitting a wall), it is retried on the newest 0.05 s with the
  distance free, before a restart. The solve is now its own function (K.Solve). tools/track_replay.lua runs
  exactly that code on real probe readings.
- `/aoe status` shows how the camera was found (full, aim, short, single, held) or "marker parked".
### Measured (probe 3, Temple of Zin-Malor, indoors, 77 fps)
- Aim height 2.2464 yd (2.2478 and 2.2485 before), FOV factor 0.5995, model 0.66 px. The camera hit the
  temple in 177 frames.
- Replay of the in-game code on probes 1-3, with the marker moving (what play looks like), as on-screen error
  of a 20-yd circle. Median: 0.4-1.1 px while visiting points, 0.8-3.4 px while turning at 45-90 deg/s. Worst
  5%: 2.4-3.8 px and 2.6-19.5 px.

## 0.4.15 – 2026-12-12
### Fixed (19:14 recording of 0.4.14 in Azshara)
- Totems dropped IN combat had no camera at all: the marker never moved in combat, so the areas fell back to the
  old nameplate mode with a guessed 35 deg tilt (122 of 133 samples). `C_Map.SetUserWaypoint` is not protected on
  Forever (API data), so the marker now moves in combat too; only an open world map stops it. If the game ever
  blocks an action naming AoE King, it is logged and shown once in chat.
- The drawing flickered between the tracker and the old mode, frame by frame: some frames had only one or two
  points in the window and were solved with GetCameraZoom (19.7 yd while the real distance was 21.1). Now the
  window widens to 0.3 s before falling back to one point, one point uses the distance trusted from clean fits
  (smoothed, never from a fit across a sudden change), a stuck marker (world map) switches to one point at once,
  and short gaps carry the last camera on with its motion: the drawing never changes method for a frame.
- The aim height was learned wrong (2.25 -> 2.81 yd) while the zoom was changing (the real camera glides to a
  new zoom for ~1 s). It is now learned only with the zoom still for 0.8 s, slow turning, 12+ readings of 6+
  points and a fit under 1 px; one odd value does not move it (three in a row do). Mounted is kept apart.
### Measured (probe 2, Ruins of Eldarath, 67 fps)
- Aim height 2.2485 yd again (zoom 19.7; probe 1: 2.2478 at zoom 27.7): it does not depend on the zoom.
- The camera hit the ruins while turning: real distance 14 yd for 11 s while GetCameraZoom said 19.7/23.7/15.7.
  The tracker measures it; the moment of the hit costs a few frames of larger error.
### Added (developer, removed for the beta)
- `/aoe save` = /reload (writes the recordings to disk).

## 0.4.14 – 2026-12-12
### Changed – camera tracker measured in the real client
- `/aoe probe` in the owner's client (Azshara, 103 fps, 854 readings): the marker shows a moved waypoint one frame
  later but with the CURRENT frame's camera; the camera model fits to 0.92 px over 298 points; field of view
  0.598 x cameraFov; the camera aims 2.25 yd above a Tauren's feet (the addon used 1.8 for everybody).
  Replayed on the same readings, the old one-point solve was 52 px median / 220–470 px worst on a 20 yd circle.
- New `Track.lua`: the marker visits 12 spread ground points in front of the camera, one per frame; the last
  0.12 s of readings are fitted together (yaw, pitch, their rates and the REAL camera distance; roofs/walls).
  The addon's own Lua code replayed on the real readings: 0.8–1.0 px median, 2.4–3.3 px worst 5%, also while
  turning at 45 deg/s. Aim height learned while the camera is fairly still, saved per character (Tauren
  starts at the measured 2.25). In combat the marker stays put and its single point keeps the angles with
  the last trusted distance.
- The ground layer is updated every frame (it was 30 times a second: on a 100 fps client the circle was
  3–4 frames late while the camera moved, ~27 px at 45 deg/s). Cost: ~1.1 ms per frame with 4 areas.
- `/aoe status` and recordings show the tracker (readings, rms, real distance, aim height).
### Fixed
- `/aoe probe`: tilt with short pulses only (Forever tilts far faster than the speed asked; "down" looks at the sky).

## 0.4.13 – 2026-12-12 (measurement build)
### Changed
- Outline: thin lines of a fixed 1.5 px along the projected circle (Line objects), instead of a stretched
  ring texture that got thick on big areas (owner, 18:18). Verified: every segment end lies on the true circle
  (< 0.05 yd) in the simulator.
### Added
- `/aoe probe` (developer measurement, ~36 s, out of combat, stand still): the addon moves the camera by itself
  (MoveView*/CameraZoom*/SetView are not protected on Forever) while the map marker visits 36 known ground
  points, one per frame, and records where the game draws it. `tools/probe_dump.lua` + `tools/probe_analyze.py`
  fit the real camera from it: marker lag, field of view factor, camera aim height, real distance (walls and
  roofs) and the motion every frame. The camera goes back to where it was (saved view 5).

## 0.4.12 – 2026-12-12 (test build for the owner)
### Changed
- New settings window (layout B chosen by the owner): side menu with 3 tabs – General (master switch with a live
  status line, fill, outline, icon, time, party, element colors), Totems (color AND size of each totem;
  right click on a color goes back to the element color) and Advanced (experimental, drawing, radar,
  profile, recording; scrolls). 3 themes picked at the bottom of the menu, saved in the profile:
  Forever (colors measured from the WoW: Forever logo pixels), Dark and Caverns of Time.
  Shortcut kept in Esc > Options > AddOns.
- Light really is 2% now: the fill was multiplied by
  1.6 inside the area, the outline stayed at 65–90% at every level, and totems on the same spot added up.
  Now the fill is exactly the level, the outline follows the level (Light 0.30 … Very high 0.75) and k
  overlapping areas each get 1-(1-t)^(1/k), so the pile never passes the level.
### Added
- Radius self-test (`RadiusCheck.lua`): out of combat, your own totem buff appearing or renewing proves you
  are inside (lower bound), the buff going away proves you are outside (upper bound). With 2+ of each and
  bounds within 5 yd the measured size replaces the Classic table value when they differ by 3 yd or more.
  A size set by hand is never changed. Slow pulses or a lingering buff never give a wrong size.
- Per-totem colors (`totemColors`, exported with the profile).
### Removed (owner's request)
- The circle around you (`/aoe self`, its key binding and settings).
- Manual marks (`/aoe mark`, `/aoe unmark`, "Mark here", key bindings, settings).
- The calibration assistant (`/aoe calibrate`) and the old calibration knobs in the window.
### Fixed
- Every AoE King key binding raised an error: `Bindings.xml` still called the old function name
  `AoEKing_Atalho`. A test now runs each binding body as the game does.

## 0.4.11 – 2026-12-12
### Fixed
- The circle could suddenly change its angle (owner, 11:06): when the navigation marker was lost for a moment
  (moved back to the middle of the view, combat, world map), the shape fell back to the tilt SETTING.
  Now a loss of up to 0.35 s is bridged with the last real camera, even while dragging, and longer losses
  use the last real camera (pitch and its angle to your facing) instead of the setting.
### Added
- Recordings log every camera-mode change with the marker state and zoom.

## 0.4.10 – 2026-12-12
### Changed – new drawing technique (the camera comes from the game)
- New `Nav.lua`: the game projects one world point for addons – the in-world navigation marker of the
  super-tracked user waypoint (`C_Navigation.GetFrame()`; measured on Forever by other addons). AoE King
  puts a hidden pin ~15 yd from the player along the camera's view, reads where the game draws it, and
  solves the real camera yaw and pitch every frame (multi-start, nearest to the last camera). Areas are then
  projected with the real camera: flat on the ground, at the totem, for any orbit, tilt and zoom – even
  without a nameplate. Simulator: < 1 px from the true ground circle over 6 camera moves.
- Vertical field of view = 0.6 x cameraFov (fitted on Forever by another addon). 90 deg made areas ~2x small.
- The manual camera knobs (horizontal FOV, camera aim height) are removed: the addon adapts to the camera.
- The player's pin, tracked quest and showInGameNavigation are saved and given back (totems gone, ground off,
  logout). Nothing changes in combat or with the world map open (taint). Setting ground.navAnchor:
  "always" (default), "free" (only when you have no pin/tracked quest), "off".
- `/aoe status` shows the marker state; recordings include it.

## 0.4.9 – 2026-12-12
### Fixed
- Far totems' circles were far too small: 0.4.8 used the saved-view camera distance even when it was
  a stale value (26–39 yd) while the real camera was ~10–17 yd away (the owner's video, 09:36).
  Saved-view values are now used only after they are seen changing; until then GetCameraZoom and
  the tilt setting are used.
### Changed
- Fill levels even lighter: Light 2%, Medium 3%, High 4% (default), Very high 5%.
### Added (beta)
- Quiet automatic 120 s recording after each login or /reload (ground.autoRecord): totem distance,
  whether the player has the totem's buff, raw saved-view camera CVars, zoom – for calibration.

## 0.4.8 – 2026-12-12
### Fixed
- The live camera read the wrong CVar. Forever's SaveView(n) writes the current camera into
  cameraPitch/cameraYaw/cameraDistance + letter A..E (views 1..5) – found in config-cache.wtf, where the
  0.4.3 probe's SaveView(5) left cameraPitchE/cameraYawE/cameraDistanceE. cameraSavedPitch (used by
  0.4.4–0.4.7) is only written at logout: the 0.4.7 recording showed it stuck at 24.4° for 45 s.
- The area's shape now uses the real tilt and distance from SaveView(5) (camera view slot 5 holds the
  current camera; setting ground.liveView). Yaw is read and recorded but not used until its sign is confirmed.

## 0.4.7 – 2026-12-12
### Added
- `/aoe status` shows the live camera read with SaveView(1): tilt and distance, "(moving)" once the
  tilt has changed. Quick in-game test of whether Forever gives the real camera angle.

## 0.4.6 – 2026-12-12
### Changed
- Thinner outline (Media/ring.tga 512 px, line ~3 px) and a softer line outside the area.
- More transparent fill levels to avoid visual clutter: Light 4%, Medium 8%, High 10% (default),
  Very high 12% (was 10/15/20/30). Existing settings move to the nearest level.

## 0.4.5 – 2026-12-12
### Fixed
- "Nameplates at the feet" does not move friendly totem nameplates (screenshot: icon and timer on the
  plate above the Flametongue Totem). The area was centred on that plate, high above the ground.
  The option is now off by default (and turned off once): the area is placed below the plate by the
  plate height, with the real camera tilt from 0.4.4.

## 0.4.4 – 2026-12-12
### Fixed
- The area's shape used a fixed 35° tilt, so it did not lie flat when the camera was tilted.
  The field recording (0.4.3) showed the game keeps the real camera in cameraSavedPitch /
  cameraSavedDistance (view 1). The addon now calls SaveView(1) up to 10 times a second and uses
  that real tilt (and the distance, once it is seen changing) for the shape. Setting: ground.livePitch.

## 0.4.3 – 2026-12-12
### Changed
- Other Shamans' totems, enemy totems and manual marks are experimental: off by default (also for
  existing profiles, once) and labelled "(experimental)".
### Added
- `/aoe record <s> probe`: also calls SaveView(5) and keeps the camera CVars that change, to find out
  if Forever still writes the live camera pitch/distance (old LibCamera trick). Overwrites camera view 5.

## 0.4.2 – 2026-12-12
### Fixed (the real cause)
- On Forever the game refuses to measure nameplates: `NamePlate:GetCenter()` raises "Can't measure
  restricted regions" (found in the owner's error log). The update stopped mid-frame and the areas
  stayed where they were on the screen, so they followed the camera.
- Each area now lives in a box that is a child of its totem's nameplate (allowed): the game moves it
  with the totem. Measuring is tried once per plate under pcall and used only if the game allows it.
- Any error during an update hides every area (nothing can stay frozen on the screen).
- Areas are taken off a nameplate frame when it is removed (frames are reused).
- World-fixed marks are only drawn with a measured camera.
### Added
- "Nameplates at the feet" (nameplateOtherAtBase, on by default, restored when off): the area's center
  is exact for any camera angle. "Fine vertical correction" slider (px).

## 0.4.1 – 2026-12-12 (not released)
### Fixed
- Areas could stick to the screen and follow the camera instead of staying at the totem.
  Causes: (1) my totem's nameplate was not recognised (in a group the game may say I do not own
  my totems), so the addon fell back to an estimate from facing / an old calibration; (2) a nameplate
  pinned to the screen edge was used as an anchor.
- Plate identification: a plate is my totem if its GUID is already bound, if the game says I own it,
  or if it appeared within 2.5 s of my cast. Same-name totems of other players stay "other";
  unproven ones are chosen by where my totem should be.
- Nameplates are no longer pinned to the screen edges (inset CVars, restored when turned off).
- Indoors, with 2+ totems, the real camera distance is solved too (walls push the camera in).
- With no nameplate of mine: the last calibration is kept relative to facing (keyboard turning works)
  until the camera is dragged with the mouse; then areas are hidden, with one chat warning.
  The facing estimate (it follows the camera) is now off by default; test totems still use it.
### Added
- `/aoe record [seconds] | stop`: saves real measurements to SavedVariables for debugging.
- `/aoe plates` shows GUID, proof (spawn/owner/guid) and screen position; `/aoe status` shows the camera mode.

## 0.4.0 (2026-12-12)
- Fixed: the area was centered on the character. Totems spawn ~3 yd away at a fixed angle per
  element (Fire front-left, Earth front-right, Water back-right, Air back-left); AoE King now
  stores that spot (distance adjustable in Extras).
- The camera is calibrated from all of your totems' nameplates at once (least squares); a close
  totem (2-6 yd) still fixes the yaw, so the area stays fixed on the ground when the camera turns.
- Solo, a friendly totem with the same name as yours counts as yours (the owner check may fail).
- Each totem has its own area size (Totems tab sliders); the global radius adjustment is gone.
- Fill opacity is now Light, Medium, High or Extra high.
- New command: /aoe plates (what each nameplate on screen is).
- Profile export format is now AOEK2; v0.3 settings are migrated automatically.
- The whole project is now in English (code, comments, files, docs); the interface still comes
  in English, Portuguese, Spanish and German.

## 0.3.0 (2026-12-12)
- New name: AoE King (folder AoEKing, saved data AoEKingDB).
- Fixed: nothing showed on the ground. Forever has no `nameplateShowFriendlyTotems`; it uses
  `nameplateShowFriendlyPlayerTotems`, `nameplateShowFriends` and `nameplateShowAll`.
- Minimap button (addon compartment, LibDBIcon if present, or its own button).
- Center of each area: icon, time left and how many of the group are inside.
- Other Shamans' totems (own color, not in raids) and enemy totems (red).
- Circle around you and manual marks. Per-character profiles with export/import.
- Calibration wizard, key bindings, English slash commands, four interface languages.
- CurseForge-only publishing; all rights reserved.

## 0.2.0 (2026-12-11)
- First ground mode (nameplate anchor + camera projection with Texture:SetVertexOffset).

## 0.1.0 (2026-12-11)
- First version as "Area Radar": top-down radar with totem areas.
