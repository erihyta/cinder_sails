# Plan: skills, ramming, gear and life outside fighting

Status: all seven steps are built (four barrels and Ramming Speed, slots by tier, chosen in port, used by AI; ramming by the bow; 19 items of gear, `sim/gear.gd`). Step 5 (`sim/market.gd`, `sim/contracts.gd`) has four kinds of contract: deliver, escort, hunt and help. Step 6 (`sim/towns.gd`, `sim/salvage.gd`) adds two sides, League patrols, the black flag on B for raiding, smuggling and raiding contracts, towns of three levels, bottles with sketches, treasure and wrecks. Step 7 (`sim/wonders.gd`) adds the whirlpool barrel, whirlpools in storms, fog banks at dawn, the ghost ship on storm nights, and a pirate who sinks you keeps half your cargo until you sink them. The rest is a proposal. All numbers are starting points to tune by playing.

## The idea in one paragraph

The guns fire by themselves, so the captain's work is **where the ship is** and **when to use a skill**. Skills change the water (fire, fog, repairs, later a whirlpool), ramming rewards bold steering, gear lets two captains of the same ship play differently, and ports give reasons to sail somewhere.

## What other games teach

| Seen in | What | What we do with it |
|---|---|---|
| Windward Horizon | Barrel skills with travel time, usable in any direction | Copy the pattern: barrels also cover the bow and stern, where guns cannot reach |
| Windward Horizon | Fog takes a ship out of combat at once | Softer: guns lose their target, but the fight goes on |
| Windward Horizon reviews | "Everything must have a trade-off": a better cannon that never hits | Gear has one clear benefit. Only the strongest items have a drawback |
| Windward Horizon reviews | Provinces fall apart unless you haul supplies yourself | Towns never decay. They only grow faster with help |
| Windward Horizon reviews | Enemies grow with you, so upgrades feel pointless; inventory is a chore | Danger depends on the place, not on you. Few slots, no random stat soup |
| Windward Horizon reviews | The end of the game needs three players | Everything can be done alone |
| World of Sea Battle | Burning kegs dropped behind the ship | Barrels thrown astern work against a chaser |
| Sid Meier's Pirates! | Every ship you meet is on an errand, and ports get richer when it arrives | Our merchants carry real goods, so protecting them matters |
| Bannerlord, World of Warships | Ram damage from closing speed and angle; a glancing hit does little | Same rule for our ramming |

## 1. Barrel skills

**Controls.** Slots on keys 1, 2, 3. Hold the key: a circle on the sea shows where the barrel lands. Let go: throw. Right click: call it off. A quick tap throws without aiming: at the clicked enemy (leading it), or at your own ship for repairs. The camera never moves by itself. On touch the buttons work like the tap.

**Slots by tier.** 1 at tier 1, 2 from tier 3, 3 from tier 5. The class ability on Shift stays as it is. Which barrels you carry is chosen in port. Siege ships throw farther (mortar range), which gives that class a second strength.

| Barrel | What it does | Radius | Lasts | Cooldown | Its catch |
|---|---|---|---|---|---|
| Explosive | About one and a half broadsides of damage, and shoves ships away from the middle | 9 m | - | 14 s | about 1 s of flight: a turning ship escapes |
| Fire (cocktail) | Burns hull and sails while inside and 3 s after | 11 m | 8 s | 18 s | burns you and your friends too |
| Repair | A patch of planks, tar and fresh water: about 4% hull a second for friends inside, and puts fires out | 12 m | 6 s | 25 s | you must stay in it, so you sail slowly or in circles while others know where you are |
| Fog | Nobody can target into, out of or through it, unless closer than 15 m | 22 m | 10 s | 25 s | your own guns are blind as well |

Range about 60 m in every direction.

**Our own twist: the patches live on the water and in the wind.**
- Fire and fog drift slowly downwind, so throwing from upwind is worth sailing for.
- Repair puts fire out. An explosion blows fog away. Fire burns fog off. A storm thins fog faster.
- Only these four rules; more would be noise.

**AI.** Pirates avoid fire, lose you in fog and sail to where they last saw you. From tier 2 some carry one barrel. Merchants throw fog when they flee.

## 2. Ramming

Today both ships take damage from closing speed and mass, whatever the angle.

- Damage counts only when the **bow** hits, scaled by closing speed (squared) and mass. Square into the side is full damage, a glancing touch almost none.
- The rammer takes a quarter of it, or half without a ram fitted.
- The ship that is hit is pushed sideways, loses speed and is knocked off course, so its guns stop bearing.
- The same two ships cannot ram again for 2 s.
- **Ramming Speed**, a skill that takes a slot like a barrel: 4 s of +50% speed with the rudder at 40%. Hit: double damage. Miss: sails shiver, slow for 3 s. You commit, and the enemy can dodge.
- Fits scouts (speed) and heavies (mass). The ship's stats make that happen; no class is barred.

## 3. Gear

Six places, the same on every ship: **Guns, Sails, Hull, Bow, Officer, Charm.** Gear belongs to the captain, fits any ship and is changed in port for free.

| Place | Examples |
|---|---|
| Guns | Long guns (+12% range) · Quick crews (+10% loading) · Heavy shot (+15% damage, -10% range) |
| Sails | Studding sails (+8% speed downwind) · Lateen cut (points higher into the wind) · Storm canvas (sails take half damage) |
| Hull | Copper bottom (+6% speed) · Oak ribs (+12% hull) · Wet hides (fire hurts half as much) |
| Bow | Iron ram (+50% ramming) · Spritsail (+10% turning) · Bow anchor (hold Space to swing round fast) |
| Officer | Master gunner · Carpenter (slow repairs even in a fight) · Quartermaster (+20% hold) · Alchemist (barrels last longer) |
| Charm | Odd ones that change a rule: fog follows your ship · fire barrels float in a line · your wake puts fires out |

- About 18 hand-written items to begin with. Three grades: common, fine, master. A grade only makes the number bigger.
- All gear together is worth at most about 20%, so tier and seamanship decide fights, and later PvP stays fair.
- Sources: port shops (each port has its speciality), named pirates, wrecks and treasure. No crafting at first.
- The strongest gear is a Charm because it changes how you play, not how hard you hit.

## 4. Life outside fighting

Now: three goods, and prices that **never change**, so one good route pays forever. That has to go first.

**a. Living prices.** Each port has a stock. Selling lowers the price there, buying raises it, and it recovers over some minutes. About 8 goods; each port makes two and wants three. NPC merchants really carry them. A storm between two ports pushes prices up.

**b. Contracts.** A board in each port with three at a time: deliver, escort a merchant, hunt a named pirate, smuggle past the patrol, bring fog or repair to a ship in trouble. This teaches every system by using it.

**c. Growing towns.** Deliveries and contracts raise a town through three levels: more houses on the island, better shop (ships no longer depend on it). It never falls back.

**d. Standing.** Two sides, Merchant League and Free Captains. Good standing opens shops and contracts. Raiding merchants, impossible today, becomes a choice with a price.

**e. Exploring.** Bottles hold a sketched piece of coast; find the place and stop there to dive for the chest. Ships you sink leave a wreck to dive on for a while. Both use one simple action: stop and hold.

**f. Events.** A named pirate who sinks you keeps part of your cargo and gets a bounty, so you can go and take it back. Fog banks at dawn. A ghost ship on storm nights.

Left out for now: fishing, crafting chains, owning provinces, raids.

## 5. Whirlpool, our own skill (after the above)

A barrel of lead and rope that opens a whirlpool for 7 s: ships are pulled in and turned, small ones much more than large ones. It also drags barrels' patches and floating crates along. Clever captains skirt the edge for a slingshot of speed. Natural ones appear in storms.

It comes late because it moves other ships, which is the hardest thing to predict smoothly in multiplayer.

## Order of work

Each step is playable and can be judged before the next.

| Step | Contents | Done when |
|---|---|---|
| 1 | Barrel slots, explosive and fire | a chaser can be burnt off by throwing astern, and AI steers round fire |
| 2 | Repair and fog, the four patch rules, AI uses barrels | a losing fight can be escaped with fog and won back with repair |
| 3 | Ramming and Ramming Speed | a scout wins some fights by ramming, and a dodged ram is punished |
| 4 | Gear: six places, 18 items, port screen, saving | two Resolves with different gear play differently |
| 5 | Living prices, 8 goods, contracts | no route stays best for more than a few trips |
| 6 | Towns, standing, treasure, wrecks | there is a reason to visit every port |
| 7 | Whirlpool and events | |

Gear comes after skills because several items only make sense once barrels and ramming exist.

## How it fits the code

- **Patches** are one new list in `SimWorld`, `zones`: kind, owner, position, radius, time left. All four rules live in one function. Barrels reuse the mortar's flight (`_shoot`, `_blast`) and its aiming circle.
- **Fog** is one question, `can_see(a, b)`, asked by `auto_target` and the AI.
- **Gear** goes through one function that works out a ship's final numbers when it is fitted, so the rest of the sim keeps reading plain values.
- **Drawing.** `Fx` skips effects when the paid pack is missing or too many are playing. A patch that burns you must always be visible, so its edge and colour are drawn by our own water shader; the pack's fire, fog and healing effects go on top.
- **Phones.** Fog is many see-through layers, the slowest thing for a phone. Check on the low setting in step 2.
- **Multiplayer.** A barrel is one small message (kind, target point) and a patch one more; drift can be computed by everyone from the wind. No extra traffic while they last.
- **Saves** gain gear, standing and town levels, with a version number so old captains still load.
- **Tests.** Each rule gets a headless check, as the guns have now.

## Decided

1. Fire hurts friends, explosions do not. Sinking a friend with fire pays nothing.
2. Barrels are limited by cooldown only.
3. Players may raid merchants, from step 6.

## Sources

[Windward Horizon wiki](https://windward-horizon.fandom.com/wiki/Support_Tree) · [trading and growth guide](https://steamcommunity.com/sharedfiles/filedetails/?id=3438425743) · [player reviews](https://steamcommunity.com/app/2665460/reviews/?browsefilter=toprated) · [World of Sea Battle guide](https://www.treyexgaming.com/world-of-sea-battle-guide/) · [Pirates! guide](https://gamefaqs.gamespot.com/pc/915017-sid-meiers-pirates/faqs/34143) · [Bannerlord naval guide](https://gamerofpassion.com/bannerlord-naval-combat/) · [World of Warships ramming](https://wiki.wargaming.net/en/Ship:Ramming)
