AoE King for WoW Forever
========================

Created by GiantCrab.

Each class has its own page. Markers, timers and group warnings appear
only on your screen. To use dynamite and other thrown items, turn them on
under Misc. They are off by default.

Ground circles appear in the open world and hide in dungeons, raids,
battlegrounds and arenas. The visual filter also works in dungeons.

Getting started
---------------

1. Close the game before updating. Move the old AoEKing folder out of AddOns
   and keep it as a backup. Do not copy over it, files can get lost.
   Place the whole new AoEKing folder under
   World of Warcraft\_forever_\Interface\AddOns.
   The manifest should be at AddOns\AoEKing\AoEKing.toc. Disable any old
   Area Radar copy at character selection.
2. On first use, choose your language and read the notice. Tick "Don't
   show this notice again" before you click OK, or it comes back at the
   next login. Left-click the minimap button or use /aoe config for
   Welcome. Select your class to customize your areas. Right-click the
   button to switch ground areas on or off.
3. Try a totem on open, level ground. In Shaman, choose the element
   colors, edge strength and labels. Scroll down the same
   tab for the optional radar and the profile tools.
4. The cleansing warning suggests Tremor, Poison Cleansing or Disease
   Cleansing when it can read a relevant effect. Move it in Shaman. Sound
   starts off. You decide when to cast.

Edges and ground targeting
--------------------------

The four edge settings are Light, Medium, High and Very High. Centers stay
clear. The outline uses finer segments near the camera.
The addon sets the radius for each effect. A dashed trap outline
shows the expected area of the effect, not the distance that triggers it.
The outline becomes solid when the game reports the effect. If it only
reports a placement cooldown, the waiting marker keeps its original timer.

For dynamite, enable thrown items under Misc. Aim on level ground and
click. The circle goes where you let go of the mouse button, the same spot
the game uses. It appears after the game confirms the throw and stays for
3 seconds after the blast.

Healing and Battle Shout notices measure distances when available. Healing
uses the relevant party, with pets counted separately. The counts do not
tell you who received a heal or a buff.

Experimental lighting
---------------------

On Welcome, click DO NOT CLICK HERE (experimental) to switch on the
purple campfire and a visual preset for this session. Try it in the open
world or a dungeon outside combat. It blends daylight, indoor and night colors and uses
available game settings for contrast, lighting, reflections and sharpness.
It may reduce frame rate. The effect depends on your client and hardware.

Click the same button to switch it off. Entering a non-dungeon instance, reloading
or logging out also ends the effect. The addon restores the values it
changed, keeps later manual edits and retries blocked restores after
combat or at the next login. Wait for the restore before removing the addon.

What to expect
--------------

The addon sets radii automatically using spell data, learned totem buff
distances and built-in values. The game may hide
helpful information in combat and in instances. Circles disappear without
position data (with a short one-time chat notice when you enter an instance).
They can drift on slopes, for a moment when a wall pulls the camera in, or
after moving a totem with Totemic Projection. After a cast on the run a circle
can still be off because the game does not say where it put the area.
Aimed spells use the cursor position and the measured camera. Aiming at
different heights or moving the camera during a quick cast can affect them.

While you aim or have an area up, the addon can use the map waypoint a few yards in
front of you. The pin moves as you turn or run. When you stand still, the
pin stays still. The addon tries to restore your pin or quest
after the last area. If the map is open, close it to allow cleanup. Another
map addon may keep an independent copy. Automatic
nameplates can change which plates are visible while areas are on.

Commands
--------

Use /aoe or /aoeking for help. Commands are always in English.

Open /aoe config and click Language below the three themes. Flags appear
when you open the menu. The interface starts
in English. Choose German, French, Russian, Brazilian Portuguese or Spanish.
Choose the US and UK flags to switch back to English. The change takes
effect immediately for this account and survives character profile resets.
The addon reads local translations. It needs no translation service.
Player names and the game's own tooltips stay in the game language.

  /aoe config shaman       Open the Shaman tab.
  /aoe ground              Toggle ground areas.
  /aoe clear               Clear tracked totems.
  /aoe radar               Toggle the optional radar.
  /aoe unlock              Allow the radar to move. Use /aoe lock to finish.
  /aoe export              Open profile tools. /aoe import opens them too.
  /aoe diag                Open a privacy-safe diagnostic report (Ctrl+C).
  /aoe reset               Restore defaults after confirmation.

A /reload or logout saves local diagnostics to the game's SavedVariables.
Keep these files private. No data is sent to the group. See LICENSE.txt.
