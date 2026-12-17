# InfoBucket

A Firefall UI addon by **MadBuffoon**, first released on the Firefall forums in August 2014.
Original thread: [Addon] Info Bucket (archived) - https://web.archive.org/web/20170131150550/http://forums.firefall.com/community/threads/addon-info-bucket.4830121/

## Screenshots

![InfoBucket 1.2 in game, daytime](screenshots/infobucket-1.2-1.png)

![InfoBucket 1.2 in game, dusk](screenshots/infobucket-1.2-2.png)

![InfoBucket 1.3 Thumper Monitor next to the stock Thumper Status](screenshots/infobucket-1.3-thumper.png)

## What it shows

- Your own health and max health
- Your clip ammo and stored ammo
- Your target: health, max health, % of health, health bar, level, name and title
- Energy %
- Shield info and %

You can move each part anywhere and scale it, turn parts on or off, make them fade away, and change the options in the in-game Interface Options.

## Thumper Monitor

New in 1.3. The Thumper Monitor shows the thumpers near you.

- Each thumper gets a short name: Personal, Squad, Other or Hostile, plus Stock, T1, T2 or T3 when the game tells us the tier. Other players' thumpers often have no tier in their name, so they show as just "Squad Thumper" and so on.
- Next to the name: how far away it is, and a circle with an arrow that points toward the thumper (up = ahead, right = to your right, down = behind you).
- A health bar with the health %, and a capacity bar with the capacity % and the time left.
- While a thumper is landing, packing or leaving, the capacity bar is hidden and the status is shown instead (for example "Packing 0:02").
- The nearest thumper is on top. When there is more than one, the panel grows downward, and it can show up to 3.
- The panel hides when no thumper is nearby, and a thumper that is too far away to get its health or time info is left out.
- You can move it in layout mode, like the other panels.

The **Thumper** tab in the Interface Options has these options:

- Show Thumper Monitor (on or off)
- Show background
- Show distance
- Show other players' thumpers
- Show while in a vehicle
- Most thumpers to show (1 to 3)

## Install with Meldii

Install it with [Meldii](https://github.com/MadBuffoon/Meldii), the addon manager for Firefall.

1. Download the zip from the [Releases](https://github.com/MadBuffoon/InfoBucket/releases) page.
2. Drag the zip onto the Meldii window (or copy it into `%LOCALAPPDATA%\Melder\addons`).
3. Tick **Infobucket** in the list to install it.

The offline Meldii does not download updates by itself. To update, add the new zip the same way, untick the old version, tick the new one, and delete the old zip from the library if you like.

## Update log

```
V18/1.3 - Added the Thumper Monitor
V17/1.2 - Clean new look matching the stock HUD, new settings, target hold and fade fix, font options and Health2 panel removed
V16/1.1 - Moved to GitHub, Meldii update test
V15 - Add filter option for targets
V14 - Add Toggle BackGround, Add Elite Rank Level to Target to see
V13 - Fix the bastion Deployable Shield, now updates when it loses health
V12 - Fix some loading in errors and fix for the bastion Deployable Shield
V11 - Fix the target update way (I think but let me know)
v9  - Deployable Shield, Hacked Chosen Drone and Shielded Crater are supported
v8b - Fix shield % number
v8a - Fix Lag When Got Hit.
v8  - Add Shield info (Thx TO afterfriday)
v7  - Add More Options
v6  - Updates Health on target
v5  - Now for real Fix the loading Save Settings
v4  - Fix Not loading Save Settings, Add More Options, Add Health %
v3  - Made Target Hp more accurate when below 100k
v2  - Add Energy %, cleaned up, fix some bugs
V1  - release
```

## Credits

- **MadBuffoon** - addon author
- **Afterfriday** - shield info code (http://forums.firefallthegame.com/community/threads/addon-shield-bar.4879521/)

*[Meldii](https://github.com/MadBuffoon/Meldii) Supported*
