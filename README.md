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
- Your chat, in the InfoBucket Chat window with tabs

You can move each part anywhere and scale it, turn parts on or off, make them fade away, and change the options in the in-game Interface Options.

> **Every section can be turned on or off individually.** Health, Ammo, Energy, Target and Skill Slots can be turned on or off in one place under **General -> Show / Hide Sections**, or on each section's own tab. Thumper Monitor, Squads, Deployables, Nameplates, Shields and Chat are separate addons, and each one has its own entry in the Interface Options where it can be turned on or off. When you hide a section, its move box in the HUD Editor is hidden too.

![InfoBucket General options with the Show / Hide Sections group](screenshots/infobucket-1.6.1-general-options.png)

## Screenshots

![Deployables list and 3D timer circles above deployables, with the Restock Station + badge](screenshots/infobucket-1.8.0-deployables.png)

![InfoBucket nameplate on a player](screenshots/infobucket-1.8.0-nameplates.png)

![InfoBucket nameplate on M00M, visible through a wall](screenshots/infobucket-1.8.0-nameplates-through-wall.png)

![InfoBucket 1.2 in game, daytime](screenshots/infobucket-1.2-1.png)

![InfoBucket 1.2 in game, dusk](screenshots/infobucket-1.2-2.png)

### InfoBucket Chat

![InfoBucket Chat main window with tabs, and an undocked Whispers window with clickable coordinates](screenshots/infobucket-2.0.0-chat-main-undocked-coords.png)

![Right-click menu on a chat tab: choose the channels shown in the tab, Rename Tab, Dock to Main Chat, Remove Tab](screenshots/infobucket-2.0.0-chat-tab-menu.png)

![Right-click menu on a player name: Whisper, Invite, Add Friend, Copy Name](screenshots/infobucket-2.0.0-chat-player-menu.png)

![A ;loc coordinate posted in chat and clicked to set a waypoint, with the nav trail leading to it](screenshots/infobucket-2.0.0-chat-loc-waypoint.png)

![Scrolled back in the chat history, with the v Latest (22) button showing how many newer messages are below](screenshots/infobucket-2.0.0-chat-scrollback-latest.png)

## Addons

Since 2.0.0, InfoBucket is split into 7 addons that are installed together from one zip. Each one has its own entry in the Interface Options, so one part can be turned off without the others. Settings from older versions are moved over to the new addons automatically the first time they load.

| Addon | Folder | Pages |
| --- | --- | --- |
| InfoBucket (core) | `Infobucket` | [General](docs/general.md), [Health](docs/health.md), [Ammo](docs/ammo.md), [Energy](docs/energy.md), [Target](docs/target.md), [Skill Slots](docs/skill-slots.md) |
| InfoBucket Chat | `InfobucketChat` | [Chat](docs/chat.md) |
| InfoBucket Deployables | `InfobucketDeployables` | [Deployables](docs/deployables.md) |
| InfoBucket Nameplates | `InfobucketNameplates` | [Nameplates](docs/nameplates.md) |
| InfoBucket Shields | `InfobucketShields` | [Shields](docs/shields.md) |
| InfoBucket Squads | `InfobucketSquads` | [Squads](docs/squads.md) |
| InfoBucket Thumper | `InfobucketThumper` | [Thumper Monitor](docs/thumper.md) |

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
