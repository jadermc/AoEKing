AoE King for WoW Forever
========================

Created by Muumuuhummuh Bonebreaker.

You can see the estimated reach of your Shaman totems on the ground. The
drawing is private to your screen and works in the open world only; ground
circles hide automatically inside dungeons, raids, battlegrounds and arenas
(Blizzard blocks player positions there). Shaman is ready in 1.0.0, with more
class updates coming soon.

Getting started
---------------

1. Close the game before updating. Move the old AoEKing folder out of AddOns
   and keep it as a backup. Do not copy over it, files can get lost.
   Place the whole new AoEKing folder under
   World of Warcraft\_forever_\Interface\AddOns.
   The manifest should be at AddOns\AoEKing\AoEKing.toc. Disable any old
   Area Radar copy at character selection.
2. On first use, choose your language and read the notice. Click OK to
   acknowledge it for this account. Left-click the minimap button or use
   /aoe config for Welcome. Select Shaman to customize your areas.
   Right-click the button to switch ground areas on or off.
3. Try a totem on open, level ground. In Shaman, choose the element
   colors, outline, fill and labels. Scroll down the same
   tab for the optional radar, the map marker and the profile tools.
4. The cleansing warning suggests Tremor, Poison Cleansing or Disease
   Cleansing when it can read a relevant effect. Move it in Shaman. Sound
   starts off. You decide when to cast.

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

The addon reads each spell's radius from the game's tooltip by Spell ID, then
falls back to a learned buff distance or the built-in value. The game may hide
helpful information in combat and in instances. Circles disappear without
position data (with a short one-time chat notice when you enter an instance).
They can drift on slopes, for a moment when a wall pulls the camera in, or
after moving a totem with Totemic Projection. Shaman is ready in 1.0.0, and
upcoming updates will add more classes to this same addon.

While your totems are up, ground areas use the map waypoint a few yards in
front of you. The pin moves as you turn or run. When you stand still, the
pin stays still. The addon tries to restore your pin or quest
after the last totem. If the map is open, close it to allow cleanup. Another
map addon may keep an independent copy. Choose the option to use navigation
only when free if you prefer to keep your waypoint throughout. Automatic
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
  /aoe test                Toggle simulated totems.
  /aoe clear               Clear tracked totems.
  /aoe radar               Toggle the optional radar.
  /aoe unlock              Allow the radar to move. Use /aoe lock to finish.
  /aoe export              Open profile tools. /aoe import opens them too.
  /aoe status              Show local diagnostics.
  /aoe diag                Open a privacy-safe diagnostic report (Ctrl+C).
  /aoe record 60           Record one minute. Use /aoe record stop to finish early,
                           or /aoe record clear to delete saved recordings.
                           The pin blinks while recording. The chat then shows how
                           far the circles were off, in pixels.

A /reload or logout writes local diagnostics to the game's SavedVariables.
Automatic recording is off by default and other players' names are never saved.
Keep raw recordings private. No data is sent to the group. See LICENSE.txt.
