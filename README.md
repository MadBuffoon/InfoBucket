# InfoBucket

InfoBucket is a Firefall UI addon by **MadBuffoon** for the ARES-35 private-server client. It was first released on the Firefall forums in August 2014.
Original thread: [Addon] Info Bucket (archived) - https://web.archive.org/web/20170131150550/http://forums.firefall.com/community/threads/addon-info-bucket.4830121/

## What it shows

- Your own health and max health
- Your clip ammo and stored ammo
- Your target: health, max health, % of health, health bar, level, name and title
- Energy %
- Shield info and %
- Your deployables, with timers and health, plus 3D timer circles above them in the world
- Nameplates for players, creatures, vendors and objects

You can move each part anywhere and scale it, turn parts on or off, make them fade away, and change the options in the in-game Interface Options.

> **Every section can be turned on or off individually.** You can do it all in one place under **General -> Show / Hide Sections**, or on each section's own tab. When you hide a section, its move box in the HUD Editor is hidden too.

![InfoBucket General options with the Show / Hide Sections group](screenshots/infobucket-1.6.1-general-options.png)

## Screenshots

![Deployables list and 3D timer circles above deployables, with the Restock Station + badge](screenshots/infobucket-1.8.0-deployables.png)

![InfoBucket nameplate on a player](screenshots/infobucket-1.8.0-nameplates.png)

![InfoBucket nameplate on M00M, visible through a wall](screenshots/infobucket-1.8.0-nameplates-through-wall.png)

![InfoBucket 1.2 in game, daytime](screenshots/infobucket-1.2-1.png)

![InfoBucket 1.2 in game, dusk](screenshots/infobucket-1.2-2.png)

## Sections

| Section | What it does |
| --- | --- |
| [General](docs/general.md) | Turn InfoBucket on or off, Show / Hide Sections, HUD Editor boxes, short numbers, background darkness, stock health and energy bars, reset all |
| [Health](docs/health.md) | Your own health and max health |
| [Ammo](docs/ammo.md) | Your clip ammo and stored ammo |
| [Energy](docs/energy.md) | Your energy % |
| [Target](docs/target.md) | Your target: health, max health, % of health, health bar, level, name and title |
| [Thumper Monitor](docs/thumper.md) | The thumpers near you, with distance, direction, health and capacity |
| [Squads](docs/squads.md) | Squad frames on the HUD and the Squad Menu window |
| [Skill Slots](docs/skill-slots.md) | Your abilities as 5 round slots, cooldowns, Multi Turret charges and the slot 4 H.K.M. charge ring |
| [Deployables](docs/changelog.md) | Your own deployables with name, timer and health, 3D timer circles above them, and Restock Station + badges |
| Nameplates | Nameplates for players, creatures, vendors and objects, with all nameplate settings on the Nameplates tab |
| [Shields](docs/shields.md) | Shield info and %, from the InfobucketShields part |
| [Changelog](docs/changelog.md) | Full version history |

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
