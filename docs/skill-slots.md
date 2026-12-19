# Skill Slots

[<- Back to the InfoBucket README](../README.md)

New in 1.5. The Skill Slots part (merged from the InfoActionBar addon) shows your abilities as 5 round slots.

![InfoBucket 1.5 skill slots: Multi Turret charges, cooldown ring and H.K.M. 46% charge](../screenshots/infobucket-1.5-skill-slots.png)

- Slots 1-4 show your 4 battleframe abilities, with the key for each one under the slot. Slot 5 shows the calldown in your calldown slot (it only shows it, it never uses it).
- Each slot can be moved and scaled on its own in layout mode.
- Cooldown: an orange ring goes around the slot and the seconds left are shown in the middle, in white with a black outline.
- Slot 4 (H.K.M.): a ring fills up clockwise as the H.K.M. charges, over a dark background track, and the charge % is shown above the slot. When the H.K.M. is ready the ring and the % show 100%.
- Multi Turret: the number of charges left (up to 3) is shown above the slot. When no charges are left, the cooldown is shown in the middle instead. Used charges recharge one after another.
- By default the slots sit where the stock ability bar sits, a little above the bottom of the screen.

## Changes in 1.6

- The slot 4 charge ring is made from the chromeCircle artwork and fills up smoothly, clockwise from the top.
- A dark background track sits behind the charge ring, so you can see the empty part of the track.
- Slot 4 shows 100% (a full ring and "100%") as soon as the H.K.M. is ready to use. Before, it could stop at around 93% even though the skill was ready.
- New option **Charge ring color**, and new option **Charge ring brightness**.
- The thin selection circle around the chosen slot is drawn brighter.

## Options

The **Skill Slots** tab in the Interface Options has these options:

- Show skill slots (on by default). You can also turn it on or off under [General -> Show / Hide Sections](general.md#show--hide-sections).
- Hide the stock bottom bar and charge bar (on by default): also hides the other things on the stock bottom bar, like health, ammo and energy
- Debug log (console.log)
- Slot 4 charge display: Charge Ring, Percent or Both (default Both)
- Charge ring color: color picker for the slot 4 charge ring (default green #5AE332). The Alpha slider makes it see-through.
- Charge ring brightness: 25% to 200% (default 100%). Below 100% the ring fades, above 100% it glows brighter.
- Reset position and scale: puts all 5 slots back to their default spot and size

If you used the separate InfoActionBar addon, remove it so you don't get two sets of slots.
