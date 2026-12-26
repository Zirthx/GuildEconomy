# Guild Economy

Guild addon for **WoW Forever**: professions, crafting orders, cooldowns and guild bank statistics, all in a window of its own.

Available in **English** and **Spanish**: it follows the language of your game.

## Installation

1. Close the game.
2. Unzip `GuildEconomy-vX.Y.Z-forever.zip` (or install it with WowUp, CurseForge or Wago) into `World of Warcraft\_forever_\Interface\AddOns\`, so you get `AddOns\GuildEconomy\GuildEconomy.toc`.
3. Start the game and make sure **Guild Economy** is enabled in the AddOns list on the character screen.
4. Type `/ge`, click the minimap button, or open the Guild window (J) and click the gold coin on its right side.

Every guild member who wants to share data needs the addon. Each member should open their profession windows once so their recipes are recorded.

## Features

**Professions**
- Professions, crafters and recipes of the whole guild, with search, online filter and categories.
- Camp workshops of each crafter.
- Recipe details: reagents (what you have and where they are sold) and who can craft it.
- "Missing": recipes nobody in the guild has learned yet.
- Favorite recipes: mark them with the star and show only them with the "Favorites" filter.
- Shift-click a crafter to link their profession.

**Orders**
- Order a recipe from a crafter (quantity, note, and whether you provide the materials).
- The crafter accepts, declines, crafts (opens the recipe ready to craft) and marks it as done; the customer then confirms they received it (or says they didn't).
- Crafter reputation: +1 rep for every order a customer confirms, shown in the "Crafted by" list of a recipe and when choosing the crafter of an order.
- "Clear" button on the Finished column to tidy up your list.
- Alerts with sound, plus an alert when the crafter or the customer comes online.
- Auction house: list of materials you are missing for your orders, with a "Search" button.
- Mail and trade: fills in the mail or the trade with the materials or the crafted items, and marks the order as delivered.

**Cooldowns**
- Transmutes, mooncloth, cured hide, salt shaker… for the whole guild, with an alert when yours are ready.

**Guild bank** ("Bank" page of the window)
- Gold per member (deposits, withdrawals, repairs, net) with a bar showing each member's contribution, items per member, items and activity.
- 7, 30 or 90 days or all history; link alts to their main character.
- The history is saved and completed with the history of other members who use Guild Economy.

## Commands

| Command | What it does |
|---|---|
| `/ge` | Opens or closes Guild Economy |
| `/geprofs` · `/georders` · `/gecd` · `/gebank` | Opens that page |
| `/gebankread` | Reads the bank logs (with the bank open) |
| `/gebanksync` | Compares the bank history with the guild |
| `/gebankreset` | Deletes the saved bank history |
| `/gesync` | Asks the guild for its data again |
| `/gestatus` | Data and messages |
| `/geoptions` | Options |
| `/gehelp` | Command list |

They also work with a space: `/ge orders` is the same as `/georders`.

Options in *Esc > Options > AddOns > Guild Economy*.

## Sync

Data travels over the guild addon channel, only between players who use Guild Economy. It is sent little by little so it never floods the chat, and it pauses in combat.

## Changes

**0.5.8**
- Members who leave the guild are no longer shown: not as crafters, in recipe and crafter lists, counters, professions, cooldowns or orders (the guild bank keeps their history). Their data is still kept for 30 days in case they come back. An open order of yours to a crafter who left stays on your board so you can cancel it.
- The guild roster only counts someone as gone when every row of the list could be read.

**0.5.7**
- Crafter reputation. When the crafter marks an order as done, the customer gets "Received" and "Not received" buttons on the card. "Received" closes the order and gives the crafter +1 rep; "Not received" sends it back to in progress. The rep is shown next to each crafter in the "Crafted by" list of a recipe and in the crafter list when placing an order. Each customer's confirmations travel only when they change (a short date goes with the usual hello), so it adds almost no traffic. Everyone needs this version to confirm orders.
- Orders: a "Clear" button on the Finished column hides the finished orders from your list (only yours; they are not sent back to you by the others).

**0.5.6**
- Favorite recipes: a star on each recipe of the Crafting page (or right-click > "Add to favorites"), and a "Favorites" filter that shows only them, still grouped by category. They are kept for your whole account and are not sent to anyone.

**0.5.5**
- Guild bank: buying a bank tab is counted once. The game writes two lines for it (the gold taken out to buy the tab, and the purchase), and both were subtracted, so a 100 gold tab showed as 200 gold gone.
- The button next to the guild bank window is gone: the bank page is opened from the window, `/gebank` or the gold coin on the Guild window.
- The gold coin on the Guild window only shows the addon's name when you point at it.

**0.5.4**
- Uses much less memory: only the few details the addon needs of each recipe are kept, instead of the game's whole description of every recipe in the guild.
- Lighter: opening a vendor no longer goes through every known recipe each time, and lists of crafters and recipes are sorted and built with less work.

**0.5.3**
- Mail and trade: the exact quantity of the order is attached. Before, when part of a stack was needed, the whole stack went in (an order of 1 potion attached all 5). The part is now split into a free bag slot first, so keep one slot free.

**0.5.2**
- Guild data now spreads from member to member in both directions: recipes, specialisations, profession links and alts of offline members, and the bank history (compared by content, not only by count).
- Vendors: several are kept per material and the closest one to you is shown, each NPC counted once whatever the game language, with its name in your language when you have seen it.
- Nothing is added to the game's item tooltips any more (the lists of crafters and vendors there could get endless). "Online first" moved to the General options.

**0.5.1**
- The window is now the only way the addon is shown: the old mode inside the Guild window is gone, which saves memory. The gold coin on the Guild window still opens it.

**0.5.0**
- New Home page: orders waiting for you, ready cooldowns, the guild's professions with who is online, recent activity and your net contribution to the guild bank.
- New look: the addon's own line icons in the menu and pages, and its own style for search fields, dropdowns, checkboxes and the panels next to the auction house, mailbox and trade window.
- Guild bank page redesigned: a clear balance card, gold in / out / net, a daily chart, and a member card when you search for or click someone.
- Money always shows gold, silver and copper.
- Recipes of members who are offline are passed on by other online members.
- Item names no longer show as numbers while the game loads them.
- Notice when a new version is out, a minimap button, a GitHub link and the version at the bottom of the menu.
- Lighter: the window does no work while it is closed (data is still received and saved).

**0.4.4**
- The order panels next to the auction house and the mailbox only appear when there is something to do: materials you are missing for your orders, or something to send.

**0.4.3**
- Lighter: almost no work in combat (crafting cooldowns are only checked when you cast one of those recipes), the guild roster is only re-read when something changes, and bank history sync compares only nearby dates.

**0.4.2**
- Now also published on CurseForge and Wago.

**0.4.1**
- Recipe details in the style of the profession window: big recipe icon with its quality border, and reagents in slots with what you have / what is needed over the icon and where they are sold.

**0.4.0**
- Spanish translation: the addon follows the language of your game (English otherwise). Dates use day/month in Spanish.
- Profession categories of other members now arrive reliably, and in your game's language when someone in the guild has them in it.
- Camp workshops (sharpening wheel, anvil, master forge…): icons next to each crafter, and who has each one in the profession tooltip.
- Vendor zones are shown in your game's language.

**0.3.2**
- First public release.

## License

MIT. Copyright (c) 2026 Zirthx. See [LICENSE](LICENSE).

Guild Economy is a fan-made add-on, free of charge, and is not affiliated with or endorsed by Blizzard Entertainment. World of Warcraft, WoW and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc.
