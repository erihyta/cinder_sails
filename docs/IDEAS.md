# Ideas to come back to

Not planned, not rejected: things to rethink later.

- **Lead marker.** A small mark on the water ahead of a moving enemy, showing where to aim so the balls meet it. `SimWorld.auto_aim` already works the point out for AI gunners. Only useful while the player aims the guns by hand. Left out on 2026-12-31 to feel automatic guns first.
- **Sticky aim.** The aim pulls gently towards that mark when the cursor is close.
- **Separate armour on each side.** Port and starboard armour wear down on their own, so a captain turns the fresh side to the enemy. Gives steering more purpose now that the guns fire by themselves. Wanted, not scheduled (2026-12-31). If it comes, repair barrels and hull gear should restore or add to the armour as well.
- **Fleets and armadas (the endgame).** Players join a fleet (guild), fleets ally in an armada. Fleets fight over islands, build forts on them and develop them, and storm the forts of others to take them. Wanted by the user (2026-12-31); needs multiplayer first. The League and the Free Captains would stay as the computer's sides unless decided otherwise.
- **Ship upgrades and dying.** Decided 2026-12-31:
  - A captain has one ship. Buying another gives up the old one and its upgrades. Only a tier 7 ship comes on top; it is lost when it sinks and is meant for big events such as island conquests. Ships up to tier 6 are never lost by sinking.
  - Four upgrades of the ship: Hull, Cannons, Crew, Sails, each moving two numbers. No cap on the total; each level costs more, so that late gold is better spent on the fleet's treasury (forts, siege weapons).
  - Shield bars on each side, port and starboard.
  - Built (`sim/upgrades.gd`): the bank, half the gold aboard lost, ships that no longer depend on town level, the four upgrades (as many levels as the tier, at most 6), shield bars, a third of each upgrade lost by sinking from tier 3 on, the ship back with a third of its hull, slow free repair in port, gear with smaller plain numbers.
  - Open: tier 7 beside the ordinary ship, the fleet treasury, upgrades for computer captains.
- **Cosmetic shop.** How the game earns money is undecided (2026-12-31); selling ship models and materials is likely. The groundwork is in `client/ship_parts.gd`: looks are parts on mounts, apart from the rules. Open: the shop itself, saving a captain's look and sending it to other players, sail patterns and emblems, keeping ships recognisable.
- **Rampage.** A skill that throws an explosive at up to three enemies nearby. Left out of the skills plan for now.
