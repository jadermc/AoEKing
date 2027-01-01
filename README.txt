AoE King for WoW Forever
========================

Created by GiantCrab.

Each class has its own page. Markers, timers and group warnings appear
only on your screen. To use dynamite and other thrown items, turn them on
under Misc. They are off by default.

Ground circles appear in the open world. In dungeons and raids your own
circles are experimental: they need the camera and your movement to be
tracked and can be off. Battlegrounds, arenas and scenarios remain off. The visual filter still works in dungeons.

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

Your own areas in dungeons and raids
------------------------------------

Try a cast on a flat floor. If the camera was measured before you
entered and the view is unchanged, the circle can appear right away.
The addon can also use permitted map measurements. It leaves your
personal waypoint and tracked quest alone inside the instance.

If the addon needs a reference, stand still with the camera behind you.
If it cannot tell you have stopped, take a step and stop first.

- With a green ground reticle, such as Blizzard or Rain of Fire, aim
  straight ahead until the near edge touches your feet. Press the
  AoE King camera alignment key without casting. Assign this key in
  the game's Key Bindings. You can then aim and cast normally.
- Without a reticle, put the cursor between your feet and type /aoe align.
  If the guide opens, click between your feet inside the two vertical
  lines. If a yellow bar appears, scroll until it touches your feet and
  click to confirm. Stay still and out of combat. Repeat after rotating
  the camera.
  If the guide offers a measured view, accept it only with the camera
  behind you. It uses existing navigation points without changing them.
- If a wall has pushed the camera closer, use /aoe align 2 with the
  cursor between your feet. Within 30 seconds, without moving, use the
  green reticle and the alignment key as above. This two-point estimate
  is valid only at that spot and zoom.

With no usable world position, the addon estimates movement from a local
origin. It needs a clear direction and a measured distance or speed.
One straight run can reach a 30-yard rim. The upper limit is 40 yards
or 6 seconds, whichever comes first. This requires a measured displacement
or uninterrupted movement signals and steady speed. Shorter steps share
a limit of 9 yards or 1.25 seconds. A turn without a heading, missing
data, a frozen position or a detected floor change can end tracking.

If an active totem loses its circle, stop and realign if needed. Point at
the base of your totem on the same flat floor. Use /aoe anchor or the
optional totem binding. If several are missing, choose one in the
guide or add the element number to the command. When prompted, click
between your feet first, then click the base of the selected totem.
Avoid action bars. Close the guide with the X to cancel.
Use 1 for Fire, 2 for Earth, 3 for Water or 4 for Air. This estimate keeps
the original radius and remaining time. It cannot bring back a removed
totem or relocate a circle that is still tracked.

For feedback, use /aoe diag before reloading. Its party and raid lines
show which readings worked during this session.

Edges and ground targeting
--------------------------

The four edge settings are Light, Medium, High and Very High. Centers stay
clear. The outline uses smaller segments where its curve would be visible
up close. The addon sets the radius for each effect. A dashed trap outline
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
helpful information in combat and in instances. Fixed ground circles
disappear if there is too little information to track them. They can
drift on slopes, for a moment when a wall pulls the camera in, or
after moving a totem with Totemic Projection. After a cast on the run a circle
can still be off because the game does not say where it put the area.
Aimed spells use the cursor position and the camera estimate. Aiming at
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
  /aoe align               Align the camera in a dungeon or raid.
  /aoe align 2             Start a two-point measurement near a wall.
  /aoe anchor [1-4]        Recover a lost totem circle at the cursor.
  /aoe diag                Open a privacy-safe diagnostic report (Ctrl+C).
  /aoe reset               Restore defaults after confirmation.

A /reload or logout saves local diagnostics to the game's SavedVariables.
Keep these files private. No data is sent to the group. See LICENSE.txt.
