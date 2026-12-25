# General

[<- Back to the InfoBucket README](../README.md)

The **General** tab in the Interface Options has the settings that apply to all of InfoBucket, plus the **Show / Hide Sections** group.

![InfoBucket General options with the Show / Hide Sections group](../screenshots/infobucket-1.6.1-general-options.png)

## General options

- Shorten big numbers (12.3K, 1.2M) (on by default)
- Background darkness: 10% to 100% (default 100%)
- Hide the stock health bar (off by default): hides the base game's health number on the bottom bar (and the stock Health Bar, if you turned that on). The bottom bar also holds the abilities, so they hide with it.
- Hide the stock energy bar (off by default): hides the base game's energy bar (the arc beside your crosshair).
- Reset all positions and scales: puts every InfoBucket frame back where it started, at 100% size. It is a tick box because this client has no option buttons: every click resets.
- Show Reload UI button on ESC menu (on by default): shows a Reload UI button near the bottom center of the screen while the ESC / Dashboard menu is open. Clicking it reloads the UI, same as /reloadui.

InfoBucket itself is always on. There is no master on/off checkbox; each section is turned on or off with the Show / Hide Sections tick boxes below.

The bottom bar stays hidden while either "Hide the stock health bar" or the Skill Slots option "Hide the stock bottom bar and charge bar" is on.

## Show / Hide Sections

New in 1.6.1. The **Show / Hide Sections** group is a bordered box under the General options, with one tick box for each of the core InfoBucket sections:

- Show health
- Show ammo
- Show energy
- Show target info
- Show skill slots

Since v2.1.0, InfoBucket is 6 addons installed together from one zip: `Infobucket`, `InfobucketGlider`, `InfobucketMissions`, `InfobucketDeployables`, `InfobucketNameplates` and `InfobucketThumper`. Each one has its own entry in the Interface Options, where it can be turned on or off. `InfobucketChat` and `InfobucketSquads` have been integrated into ARES-35's core UI and are no longer bundled. `InfobucketShields` is not included in the v2.1.0 release.

Each tick box does the same as the "Show ..." tick box on that section's own tab, and the two stay in sync. A change made in one place is saved as that section's own setting, so it stays after `/reloadui`.

## HUD Editor boxes

When a section is turned off, from General or from its own tab, its move box in the HUD Editor (layout mode) is hidden too. When you turn the section back on, the box comes back at your saved position and scale. For Skill Slots, all 5 slot boxes are hidden together.

## Reset position and scale

Every section tab has a "Reset position and scale" tick box that puts that section back to its default spot and size. The General tab has "Reset all positions and scales".

## Other changes in 1.5

- Direction arrows (squadmates and thumpers) follow the camera while you are in a vehicle or on a bike, instead of your aim.
- **General** tab: new options "Hide the stock health bar" and "Hide the stock energy bar", both off by default. On this client your health is shown on the stock bottom bar, so hiding the stock health bar hides the whole bottom bar. The bottom bar stays hidden while either this option or the Skill Slots option "Hide the stock bottom bar and charge bar" is on.
- Every section tab has a "Reset position and scale" tick box that puts that section back to its default spot and size. The General tab has "Reset all positions and scales". These are tick boxes because this client has no option buttons: every click resets.
- New default spots: the Squad frames start where the stock squad list is (top left), the Skill Slots start where the stock ability bar is, and the Thumper Monitor starts on the right side of the screen, about a third of the way down.
