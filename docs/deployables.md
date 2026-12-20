# Deployables

[<- Back to the InfoBucket README](../README.md)

New in 1.8.0. Since 2.0.0 the Deployables part is its own addon, **InfobucketDeployables**, included in the InfoBucket zip. It has its own entry in the Interface Options (InfoBucket Deployables).

The Deployables list shows your own deployables, such as turrets, Restock Stations and Sentinel Pods, with a timer and a health bar for each one. In the world, your deployables get a small 3D timer circle above them, and friendly Restock Stations get a green **+** badge.

![Deployables list and 3D timer circles above deployables, with the Restock Station + badge](../screenshots/infobucket-1.8.0-deployables.png)

## Deployables list

- One row per deployable: name, time left, a health bar and a time bar.
- The time bar is grey while more than 50% of the time is left, yellow from 20% to 50%, and red below 20%.
- The list grows upward from the bottom of the box by default, and can be set to grow downward.
- In the HUD Editor the box shows 5 example rows. You can move and scale it there.
- If a deployable has no known time, the row counts up instead.

## 3D timer circles

- A small circle with the time left floats above each of your deployables in the world.
- Circle styles: **Both** (the outer ring drains during the first half of the time, then the inner ring drains during the second half), **Draining Ring**, or **Solid Ring**.
- Friendly Restock Stations show a green **+**.
- The normal deployable nameplate can be hidden while the 3D timer is shown, so the two don't overlap.

## Options

The InfoBucket Deployables options are split into three subtabs.

**General**

- Enable Deployables (on by default)
- Show Deployables List (on by default): when off, the list is hidden, but the 3D timer circles keep working
- Show Health Bar, Show Timer, Show Timer Bar (all on by default)
- Time Bar Color, Time Bar Warning Color, Time Bar Low Color
- Grow Direction: Up (default) or Down
- Width: 180 to 360 (default 260)
- Max Rows: 3 to 12 (default 8)
- Reset position and scale: puts the list back where it started, at 100% size. It is a tick box because this client has no option buttons: every click resets.

**3D Timers**

- Show Nameplate Timer Circles (on by default)
- Timer Circle Style: Both (default), Draining Ring or Solid Ring
- Hide Deployable Names (on by default)

**Durations**

- One slider per deployable type: Heavy Turret, Multi-Turret, Rocket Turret, Anti-Personnel Turret, Supply Station, Restock Station, Deployable Shield, Bulwark, Forcefield, Sentinel Pod and SIN Beacon.
- At the default (the stock duration, or 0s where the stock duration is not known) the game's own duration is used when the game reports one. If a deployable lasts longer than its timer, the longer time is learned and used next time.
- Move a slider to any other value to set that deployable's countdown yourself, for example for modded or perked deployables.
- Reset Durations to Default: sets every slider back to its default and forgets learned durations.
