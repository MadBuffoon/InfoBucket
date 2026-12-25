# Squads

[<- Back to the InfoBucket README](../README.md)

**Reference / legacy.** **InfobucketSquads** is no longer bundled in InfoBucket releases, starting in v2.1.0 (it was also left out of v2.0.3), because it has been integrated into ARES-35's core UI. The source remains in GitHub for reference only.

New in 1.4. The Squads part (merged from the InfoSquads addon) adds squad frames to the HUD and a Squad Menu window. Since 2.0.0 it was its own addon, **InfobucketSquads**, with its own entry in the Interface Options. It is not included in the InfoBucket zip. The details below are kept as historical reference.

![InfoBucket 1.4 squad frames on the HUD](../screenshots/infobucket-1.4-squads.png)

![InfoBucket 1.4 Squad Menu, Squad tab](../screenshots/infobucket-1.4-squad-menu.png)

New in 1.5: the Squad frames start where the stock squad list sits (top left), and the direction arrows follow the camera while you are in a vehicle or on a bike.

![InfoBucket 1.5 squad list, you are leader](../screenshots/infobucket-1.5-squad-list.png)

![InfoBucket 1.5 squad list with a low-health member and a downed member](../screenshots/infobucket-1.5-squad-downed.png)

![InfoBucket 1.5 Squad Menu, Squad tab](../screenshots/infobucket-1.5-squad-menu.png)

## Squad frames on the HUD (reference / legacy)

- One row per squad member: battleframe icon, leader star, name, voice icon, a slim health bar and the health numbers under the bar.
- Your own name is green and squadmates are blue. Downed members turn orange and dead members turn red.
- Every squadmate gets a turning arrow circle that points at them, with the distance next to it (metres up to 999 m, then km with one decimal, like 1.5km).
- If you are the squad leader, a "You are leader" line is shown on top.
- Only shows while you are in a squad. By default your own row is left out. You can move it in layout mode.

## Squad Menu (press P) (reference / legacy)

- A window that looks like the stock Friends List. The mouse cursor shows while it is open. Close it with the X, Esc, or P again.
- **Squad tab:** members with frame, name, leader star, health and state. Buttons: Leave Squad, Join Leader, and Kick (leader only, after clicking a member).
- **Nearby tab:** other players near you, nearest first, with level (or battleframe) and distance, and an Invite button. NPCs and objects are left out.
- A **Friends** button opens the stock Friends List, the same as the wheel menu's "View Friends List".
- Buttons for Auto Accept, Auto Decline and Allow friends' invites.

## Options (reference / legacy)

The **Squads** tab in the Interface Options has these options:

- Show squad (master switch for all squad features, on by default).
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
- Reset position and scale: puts the squad frames back where they started, at 100% size. It is a tick box because this client has no option buttons: every click resets.

If you used the separate InfoSquads addon, remove it so the two don't run together.

New in 2.0.0: incoming squad invites are answered by name.
