# InfoBucket

InfoBucket is a Firefall UI addon by **MadBuffoon** for the ARES-35 private-server client. It was first released on the Firefall forums in August 2014.
Original thread: [Addon] Info Bucket (archived) - https://web.archive.org/web/20170131150550/http://forums.firefall.com/community/threads/addon-info-bucket.4830121/

Current version: **2.2.0**

## What it shows

- Your glider flight: pitch ladder, speed, altitude and climb or sink rate
- Nearby missions and world events, including a World Boss badge
- Your deployables, with timers and health, plus 3D timer circles above them in the world
- Nameplates for players, creatures, vendors and objects
- Nearby thumpers

You can move each part (except the glider display, which stays locked to the center of the screen) and scale it, turn parts on or off, make them fade away, and change the options in the in-game Interface Options.

> **Every addon can be turned on or off individually.** Each of the five addons has its own entry in the Interface Options.

![InfoBucket General options](screenshots/infobucket-1.6.1-general-options.png)

## Screenshots

![Deployables list and 3D timer circles above deployables, with the Restock Station + badge](screenshots/infobucket-1.8.0-deployables.png)

![InfoBucket nameplate on a player](screenshots/infobucket-1.8.0-nameplates.png)

![InfoBucket nameplate on M00M, visible through a wall](screenshots/infobucket-1.8.0-nameplates-through-wall.png)

![InfoBucket 1.2 in game, daytime](screenshots/infobucket-1.2-1.png)

![InfoBucket 1.2 in game, dusk](screenshots/infobucket-1.2-2.png)

## Addons

Since 2.2.0, InfoBucket is 5 addons that are installed together from one zip. Each one has its own entry in the Interface Options, so one part can be turned off without the others.

| Addon | Folder | Pages |
| --- | --- | --- |
| InfoBucket Glider | `InfobucketGlider` | |
| InfoBucket Missions | `InfobucketMissions` | |
| InfoBucket Deployables | `InfobucketDeployables` | [Deployables](docs/deployables.md) |
| InfoBucket Nameplates | `InfobucketNameplates` | [Nameplates](docs/nameplates.md) |
| InfoBucket Thumper | `InfobucketThumper` | [Thumper Monitor](docs/thumper.md) |

**InfoBucket (hub / Action Bar)**, **Infobucket Chat**, **Infobucket Squads** and **Infobucket Shields** have been integrated into the game's core UI / base game. They are no longer needed as separate addons. Their source folders stay in this repository for reference only.

[Changelog](docs/changelog.md) - full version history

## Install / Update with Meldii

Install it with [Meldii](https://github.com/MadBuffoon/Meldii), the addon manager for Firefall.

1. Download the zip from the [Releases](https://github.com/MadBuffoon/InfoBucket/releases) page.
2. Drag the zip onto the Meldii window (or copy it into `%LOCALAPPDATA%\Melder\addons`).
3. Tick **Infobucket** in the list to install it.

The offline Meldii does not download updates by itself. To update, add the new zip the same way, untick the old version, tick the new one, and delete the old zip from the library if you like.

## Credits

- **MadBuffoon** - addon author
- **Afterfriday** - shield info code (http://forums.firefallthegame.com/community/threads/addon-shield-bar.4879521/)

*[Meldii](https://github.com/MadBuffoon/Meldii) Supported*
