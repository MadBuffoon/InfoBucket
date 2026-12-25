# Chat

[<- Back to the InfoBucket README](../README.md)

**Reference / legacy.** **InfobucketChat** is no longer bundled in InfoBucket releases, starting in v2.1.0 (it was also left out of v2.0.3), because it has been integrated into ARES-35's core UI. The source remains in GitHub for reference only.

InfoBucket Chat was the **InfobucketChat** addon. It is not included in the InfoBucket zip. It showed chat in its own window and had its own entry in the Interface Options (InfoBucket Chat). The details below are kept as historical reference.

## Features (reference / legacy)

- Tabs (up to 8). The **+** button adds a tab. Right-click a tab to choose which channels it shows, rename it, undock it into its own window, dock it back, or remove it.
- Undocked tabs get their own window that can be moved and resized.
- Its own input bar. Enter, /, slash commands, reply and right-click Whisper open it.
- Right-click a player name for **Whisper**, **Invite**, **Add Friend** or **Copy Name**.
- Type `/loc` (or `;loc` inside a message) to post your coordinates. Coordinates like `(x, y)` in chat are coloured and underlined; click them to set a waypoint and nav trail. As squad leader, right-click coordinates to set a squad waypoint.
- The mouse wheel scrolls older messages. **v Latest** jumps back to the newest message.
- Chat history is saved across `/reloadui`: up to 150 chat lines, plus a separate activity log (XP, loot, combat, awards) with XP capped at the last 20 lines.
- Move and resize the windows directly in cursor mode with the title bar and the bottom-right corner grip.

## Options (reference / legacy)

| Option | Default | What it does |
| --- | --- | --- |
| Show InfoBucket Chat | On | Turns the InfoBucket Chat window on or off |
| Show Base Game Chat (Compare Mode) | Off | Also shows the base game chat window |
| Tab Unread Highlights | Off | Highlights tabs that got new messages |
| Show Timestamps | On | Shows the time in front of each message |
| Font Size | 11 | Message text size |
| Background Opacity | 70% | How dark the window background is |
| Fade Delay / Fade To Opacity | 10 sec / 50% | Fades the window when chat is idle |
| Location Slash Command | `/loc` | Command that posts your coordinates (blank = off) |
| Inline Location Tag | `;loc` | Tag typed inside a message to post your coordinates (blank = off) |
| Save Chat History Across /reloadui | On | Keeps chat history after /reloadui |
| Reset Window Size & Position | Off | Tick to put the main chat window back to its default size and position |

![InfoBucket Chat main window and an undocked Whispers window](../screenshots/infobucket-2.0.0-chat-main-undocked-coords.png)

![Tab right-click menu](../screenshots/infobucket-2.0.0-chat-tab-menu.png)

![Player right-click menu](../screenshots/infobucket-2.0.0-chat-player-menu.png)

![Clicked coordinates set a waypoint](../screenshots/infobucket-2.0.0-chat-loc-waypoint.png)

![Scrolled back in the chat history, with the v Latest (22) button showing how many newer messages are below](../screenshots/infobucket-2.0.0-chat-scrollback-latest.png)
