# EverBGStats

## v1.2.1

- Logging in on an alt with fewer Rank Points no longer says "new PvP season detected" or restarts the season-week count. Rank Points are now tracked for each character on its own.
- Past weeks show the right season week again: the season's start is now taken from the game's own week count, which also repairs it if an alt login had moved it.

## v1.2.0

- **New: Honor Gear** (Honor, Rank & Rep > Honor Gear). Every Premier piece you can buy with honor and battleground marks, for your class and faction: armor sets, cloaks and insignias, Rank 14 weapons and the seals that turn a piece Epic. Each row shows the price and whether you can buy it, what's missing, or the rank it needs.
- **Your marks:** Warsong Gulch, Arathi Basin, Alterac Valley and Darkspear Islands marks, each out of 30. Marks stop at 30, so a full one turns gold as a reminder to spend some.
- **Your goal:** click an item to pin it and see how many wins (3 marks) or losses (1 mark) and how much honor it still takes, with the number of matches at your pace on your best honor battleground. Armor also shows your set bonus progress.
- **Horde reputation rewards built in:** Warsong Outriders, The Defilers, Frostwolf Clan and Darkspear Raiders now show their rewards under Honor, Rank & Rep > Reputation before you visit their quartermasters. Visiting one still updates the list.
- The **Reputation** reward prices are no longer cut off.
- **Settings** has a Thank You section.
- The gear lists come in a new `EverBGStats_Data` folder in the download (from Lootwise by Jamiea, GPLv2). Opening a PvP vendor updates the prices from the game.

## v1.1.2

- The window is a little wider (60 px), and every tab uses the extra room.
- History: wider **Date**, **Rep** and **Length** columns, so four-digit reputation gains (like +1,547 from Alterac Valley), full dates and long matches (35:12) are no longer cut off. The other number columns got a few pixels each.
- Match scoreboards: wider name, damage, healing and objective columns.
- History shows damage and healing of a million or more as "1.23M" so they fit. Scoreboards and Export still show the full number.

## v1.1.1

- **Darkspear Islands rewards (Alliance):** the Theramore Expeditionary Force quartermaster's full list (Bryanna Embreeze, The Barrens) is now built in, so Honor, Rank & Rep > Reputation shows all 53 rewards before you ever visit her. Visiting her still updates the list.
- The source line under the Rewards list no longer gets cut off for quartermasters with long names (the zone is dropped when it doesn't fit).

## v1.1.0

- **Settings page:** click the new gear next to the character menu, or type `/bgs settings`. You can change the minimap button, weekly report popup, chat summary, window size, window position and window effects there. The same options are also in Options → AddOns → EverBGStats.
- **Minimap button** now uses LibDBIcon, so SexyMap, square minimaps, button bags and broker bars can find and skin it. It stays where you had it.
- The History table's **Result** header is no longer cut off.
- On Horde, the History footer no longer hides behind the skull in the corner.
- The window's close button (X) now works in combat.

## v1.0.0

- First public release for WoW: Forever.
- Records every battleground automatically: result, your stats, objectives, honor, Rank Points, reputation, your spec and the full scoreboard. Safe to /reload mid-match.
- **Weekly** report card with week-over-week arrows, and a popup after the weekly reset.
- **History** of every match: sort by any column, filter by battleground and result, click a match for its full scoreboard.
- **Records**: Favorites, Personal Bests, Lifetime and Objectives.
- **Honor, Rank & Rep**: honor and the cap, best battleground to farm, rank progress and projection, the Rank Points Lab, and battleground reputation with standing bars and quartermaster rewards.
- Export your matches to a spreadsheet; reset one character or everything.
