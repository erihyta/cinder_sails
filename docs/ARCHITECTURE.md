# 2D core, 3D client

Decision: the game rules run in 2D and the client draws them in 3D.

- Ships move on a plane. Heading, speed, broadside arcs, grounding and ramming are all 2D problems. Waves, heel, sails and recoil are cosmetic.
- `SimWorld` (`game/sim/`) is plain data and maths at 30 ticks/s: no nodes, no physics server, no rendering. Cannonballs carry a height value for their arc, which is the only third dimension.
- The client sends intent only (rudder, sail notch, guns free or not, volley, aim point, ability, ammo) through the `in_*` fields of `ShipState`. AI ships use the same fields.
- With no aim point the sim picks the target (`auto_target`) and shoots at where it is now, without leading it. An aim point lets the player lead. `client/aim_guide.gd` marks the automatic targets by asking the same sim functions.
- `ShipView` interpolates between ticks and reads one-off `events` (cannon, hit, splash, sink) for effects.
- Time of day and storms are sim state too, so all players would share the same weather; `client/atmosphere.gd` only draws them.
- Islands are one heightfield. The sim grounds ships on it, the terrain mesh is built from it, and the water shader colours its shallows from it.

Measured cost, headless, one thread, i9-14900HX: 0.3-0.5 ms per tick for 20 ships, 5-11 ms for 100 ships packed into one map (budget 33 ms).
Ship-to-ship checks are pairwise, so add a spatial grid before going past about 100 ships per world.

## Not built yet: networking

1. Run `SimWorld` in a headless Godot process; accept `in_*` over ENet (UDP), which desktop and phones both support.
   Input is state, not commands: each packet carries the current sail, rudder, "firing port / starboard" and, only while aiming, the aim point (angle and distance, 3 bytes). A lost packet is repaired by the next one. One-off presses (a broadside, an ability) are sent as a counter that goes up, so they cannot get lost either.
2. Send snapshots about 10-15 times a second: id, position, heading, speed, sail, HP, only for ships near the player, plus events.
3. Clients interpolate other ships and predict their own with the same `_move`.
4. Guns: the server alone runs reloads, aim and hits. For each gun that fires it sends one 6-byte record (ship, side and gun, direction, distance), all records of a tick in one packet, only to players near enough to see it. Clients fly the ball themselves with the formula in `_move_shots`, since nothing changes a ball after it is fired. Hits and splashes come from the server.
   Fire at will costs the same as broadsides, because the number of shots is the same: 100 tier 3 ships firing both sides are about 300 shots/s, or 1.8 kB/s to a player who can see all of them.
5. Port actions (`trade`, `repair`, `buy_ship`) already validate everything in the sim; they become server calls.
   The save file is local and trusts the player, so it has to move to the server too.
