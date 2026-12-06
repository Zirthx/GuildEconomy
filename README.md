# Guild Economy

Guild addon for **WoW Forever**: professions, crafting orders, cooldowns and guild bank statistics, all in a tab of the Guild window.

## Installation

1. Close the game.
2. Unzip `GuildEconomy-x.y.z.zip` into `World of Warcraft\_forever_\Interface\AddOns\`, so you get `AddOns\GuildEconomy\GuildEconomy.toc`.
3. Start the game and make sure **Guild Economy** is enabled in the AddOns list on the character screen.
4. Open the Guild window (J) and click the gold coin tab on the right, or type `/ge`.

Every guild member who wants to share data needs the addon. Each member should open their profession windows once so their recipes are recorded.

## Features

**Professions** (side tab in the Guild window, or a large window with `/gelarge`)
- Professions, crafters and recipes of the whole guild, with search, online filter and categories.
- Recipe details: reagents (what you have and where they are sold) and who can craft it.
- "Missing": recipes nobody in the guild has learned yet.
- Shift-click a crafter to link their profession.
- In any item tooltip: who in the guild crafts it and who sells it.

**Orders**
- Order a recipe from a crafter (quantity, note, and whether you provide the materials).
- The crafter accepts, declines, crafts (opens the recipe ready to craft) and marks it as done.
- Alerts with sound, plus an alert when the crafter or the customer comes online.
- Auction house: list of materials you are missing for your orders, with a "Search" button.
- Mail and trade: fills in the mail or the trade with the materials or the crafted items, and marks the order as delivered.

**Cooldowns**
- Transmutes, mooncloth, cured hide, salt shaker… for the whole guild, with an alert when yours are ready.

**Guild bank** ("Guild Economy" tab in the guild bank)
- Gold per member (deposits, withdrawals, repairs, net) with a bar showing each member's contribution, items per member, items and activity.
- 7, 30 or 90 days or all history; link alts to their main character.
- The history is saved and completed with the history of other members who use Guild Economy.

## Commands

| Command | What it does |
|---|---|
| `/ge` | Opens or closes Guild Economy |
| `/gelarge` | Opens the large window |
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

**0.3.2**
- Recipe lists are organised as in the game's profession window: its categories and subcategories, in the game's order, collapsible. The categories are shared with the guild, so this also works for professions you don't have.
- The category filter shows the categories in the same order, with their subcategories.

**0.3.1** (security)
- Everything received from other members is validated and cleaned: no colour, texture or link codes, limited lengths, only known values.
- The "newer version" notice needs two different members to report it, and only accepts version numbers.
- New option in *Options > AddOns > Guild Economy* to accept shared bank history only from some guild ranks (default: anyone in the guild); `/gestatus` shows who sent the records you have.
- Limits: shared bank history only for the last 60 days and with size caps, at most 20 open orders per customer, 30 cooldowns per member, 20 vendors per message, and a per-member message rate limit.
- Unfinished multi-part messages expire and are capped.

**0.3.0**
- Interface fully in English.
- New look: flat dark style with a teal accent, in the Guild window and in the large window.
- Icon buttons for the large window, sync and options.
- Fixed the guild chat showing through the panel inside the Guild window, and the coin tab disappearing.
- "Place order" button in the recipe details; the order window grows with the materials list.
- Guild bank: green bar showing each member's contribution.
- Commands renamed to `/ge...`.

**0.2.0**
- First version: professions, orders, cooldowns, vendors, auction house / mail / trade helpers and guild bank statistics.

## License

MIT. Copyright (c) 2026 Zirthx. See [LICENSE](LICENSE).
