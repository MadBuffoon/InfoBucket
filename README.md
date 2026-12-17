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

New in 1.5: the Squad frames start where the stock squad list sits (top left), and the direction arrows follow the camera while you are in a vehicle or on a bike.

![InfoBucket 1.5 squad list, you are leader](screenshots/infobucket-1.5-squad-list.png)

![InfoBucket 1.5 squad list with a low-health member and a downed member](screenshots/infobucket-1.5-squad-downed.png)

![InfoBucket 1.5 Squad Menu, Squad tab](screenshots/infobucket-1.5-squad-menu.png)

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

## Skill Slots

New in 1.5. The Skill Slots part (merged from the InfoActionBar addon) shows your abilities as 5 round slots.

![InfoBucket 1.5 skill slots: Multi Turret charges, cooldown ring and H.K.M. 46% charge](screenshots/infobucket-1.5-skill-slots.png)

- Slots 1-4 show your 4 battleframe abilities, with the key for each one under the slot. Slot 5 shows the calldown in your calldown slot (it only shows it, it never uses it).
- Each slot can be moved and scaled on its own in layout mode.
- Cooldown: an orange ring goes around the slot and the seconds left are shown in the middle, in white with a black outline.
- Slot 4 (H.K.M.): a ring fills up clockwise as the H.K.M. charges, over a dark background track, and the charge % is shown above the slot. When the H.K.M. is ready the ring and the % show 100%.
- Multi Turret: the number of charges left (up to 3) is shown above the slot. When no charges are left, the cooldown is shown in the middle instead. Used charges recharge one after another.
- By default the slots sit where the stock ability bar sits, a little above the bottom of the screen.

The **Skill Slots** tab in the Interface Options has these options:

- Show skill slots (on by default)
- Hide the stock bottom bar and charge bar (on by default): also hides the other things on the stock bottom bar, like health, ammo and energy
- Debug log (console.log)
- Slot 4 charge display: Charge Ring, Percent or Both (default Both)
- Charge ring color: color picker for the slot 4 charge ring (default green #5AE332). The Alpha slider makes it see-through.
- Charge ring brightness: 25% to 200% (default 100%). Below 100% the ring fades, above 100% it glows brighter.
- Reset position and scale: puts all 5 slots back to their default spot and size

If you used the separate InfoActionBar addon, remove it so you don't get two sets of slots.

## Other changes in 1.5

- Direction arrows (squadmates and thumpers) follow the camera while you are in a vehicle or on a bike, instead of your aim.
- **General** tab: new options "Hide the stock health bar" and "Hide the stock energy bar", both off by default. On this client your health is shown on the stock bottom bar, so hiding the stock health bar hides the whole bottom bar. The bottom bar stays hidden while either this option or the Skill Slots option "Hide the stock bottom bar and charge bar" is on.
- Every section tab has a "Reset position and scale" tick box that puts that section back to its default spot and size. The General tab has "Reset all positions and scales". These are tick boxes because this client has no option buttons: every click resets.
- New default spots: the Squad frames start where the stock squad list is (top left), the Skill Slots start where the stock ability bar is, and the Thumper Monitor starts on the right side of the screen, about a third of the way down.

## Install with Meldii

Install it with [Meldii](https://github.com/MadBuffoon/Meldii), the addon manager for Firefall.

1. Download the zip from the [Releases](https://github.com/MadBuffoon/InfoBucket/releases) page.
2. Drag the zip onto the Meldii window (or copy it into `%LOCALAPPDATA%\Melder\addons`).
3. Tick **Infobucket** in the list to install it.

The offline Meldii does not download updates by itself. To update, add the new zip the same way, untick the old version, tick the new one, and delete the old zip from the library if you like.

## Update log

```
V21/1.6 - Nearby tab lists only players, brighter thin selection circle, slot 4 charge ring made from chromeCircle with a dark background track, shows 100% when the H.K.M. is ready, Charge ring color and Charge ring brightness options
V20/1.5 - Merged the InfoActionBar skill slots as the Skill Slots section, options to hide the stock health and energy bars, Reset position and scale for each section, vehicle arrow fix, new default spots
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
