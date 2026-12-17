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

## Squads

New in 1.4. The Squads part (merged from the InfoSquads addon) adds squad frames to the HUD and a Squad Menu window.

![InfoBucket 1.4 squad frames on the HUD](screenshots/infobucket-1.4-squads.png)

![InfoBucket 1.4 Squad Menu, Squad tab](screenshots/infobucket-1.4-squad-menu.png)

**Squad frames on the HUD**

- One row per squad member: battleframe icon, leader star, name, voice icon, a slim health bar and the health numbers under the bar.
- Your own name is green and squadmates are blue. Downed members turn orange and dead members turn red.
- Every squadmate gets a turning arrow circle that points at them, with the distance next to it (metres up to 999 m, then km with one decimal, like 1.5km).
- If you are the squad leader, a "You are leader" line is shown on top.
- Only shows while you are in a squad. By default your own row is left out. You can move it in layout mode.

**Squad Menu (press P)**

- A window that looks like the stock Friends List. The mouse cursor shows while it is open. Close it with the X, Esc, or P again.
- **Squad tab:** members with frame, name, leader star, health and state. Buttons: Leave Squad, Join Leader, and Kick (leader only, after clicking a member).
- **Nearby tab:** other players near you, nearest first, with level (or battleframe) and distance, and an Invite button. NPCs and objects are left out.
- A **Friends** button opens the stock Friends List, the same as the wheel menu's "View Friends List".
- Buttons for Auto Accept, Auto Decline and Allow friends' invites.

The **Squads** tab in the Interface Options has these options:

- Show squad (master switch for all squad features, on by default)
- Show squad frames on the HUD
- Show health numbers
- Health text: Cur/Max, Cur, % or % Cur/Max
- Show direction arrows and distance
- Show background
- Show yourself (off by default)
- Hide stock squad frame (on by default): hides the base game's squad frame without changing its saved setting
- Auto Accept squad invites (only while not in a squad)
- Auto Decline squad invites
- Allow friends' invites (Auto Decline never declines friends, on by default)
- Squad Menu key (one letter, number or F1-F12; default P)

If you used the separate InfoSquads addon, remove it so the two don't run together.

## Install with Meldii

Install it with [Meldii](https://github.com/MadBuffoon/Meldii), the addon manager for Firefall.

1. Download the zip from the [Releases](https://github.com/MadBuffoon/InfoBucket/releases) page.
2. Drag the zip onto the Meldii window (or copy it into `%LOCALAPPDATA%\Melder\addons`).
3. Tick **Infobucket** in the list to install it.

The offline Meldii does not download updates by itself. To update, add the new zip the same way, untick the old version, tick the new one, and delete the old zip from the library if you like.

## Update log

```
V19/1.4 - Merged the InfoSquads addon as the Squads module (Squads tab, master "Show squad" option)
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
