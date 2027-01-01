# AoE King 1.1.2.0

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
