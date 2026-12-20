# Thumper Monitor

[<- Back to the InfoBucket README](../README.md)

New in 1.3. The Thumper Monitor shows the thumpers near you. Since 2.0.0 it is its own addon, **InfobucketThumper**, included in the InfoBucket zip, with its own entry in the Interface Options.

![InfoBucket 1.3 Thumper Monitor next to the stock Thumper Status](../screenshots/infobucket-1.3-thumper.png)

- Each thumper gets a short name: Personal, Squad, Other or Hostile, plus Stock, T1, T2 or T3 when the game tells us the tier. Other players' thumpers often have no tier in their name, so they show as just "Squad Thumper" and so on.
- Next to the name: how far away it is, and a circle with an arrow that points toward the thumper (up = ahead, right = to your right, down = behind you).
- A health bar with the health %, and a capacity bar with the capacity % and the time left.
- While a thumper is landing, packing or leaving, the capacity bar is hidden and the status is shown instead (for example "Packing 0:02").
- The nearest thumper is on top. When there is more than one, the panel grows downward, and it can show up to 3.
- The panel hides when no thumper is nearby, and a thumper that is too far away to get its health or time info is left out.
- You can move it in layout mode, like the other panels.

New in 1.5: the direction arrows follow the camera while you are in a vehicle or on a bike, instead of your aim. The Thumper Monitor starts on the right side of the screen, about a third of the way down.

The **Thumper** tab in the Interface Options has these options:

- Show Thumper Monitor (on or off).
- Show background
- Show distance
- Show other players' thumpers
- Show while in a vehicle
- Most thumpers to show (1 to 3)
- Reset position and scale: puts this panel back where it started, at 100% size. It is a tick box because this client has no option buttons: every click resets.

New in 2.0.0: your own thumpers show as P0-P3 and S0-S3 (0 = Stock). Heavy thumpers count as tier 3 and Improved thumpers as tier 2.
