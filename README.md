# EverBGStats

**Every battleground you play, saved. A weekly report card, personal records, honor and rank tracking, battleground reputation and the honor and mark gear you can buy, all in one War Table window built for WoW Forever.**

EverBGStats records each battleground automatically in the background. You don't need to set anything up. Play a match, and when it ends you get a one-line summary in chat. The full scoreboard, your stats, honor, Rank Points and reputation are saved to your history.

Type **/bgs**, or click the faction banner on your minimap, to open it.

By [Ctrl+Z Creations](https://github.com/Ctrl-Z-Creations).

## Install

Get it from CurseForge or Wago, or download the zip from [Releases](https://github.com/Ctrl-Z-Creations/EverBGStats/releases) and unzip it into your WoW: Forever `Interface\AddOns` folder. The zip has two folders, `EverBGStats` and `EverBGStats_Data` (the gear lists for Honor Gear); keep both.

## Screenshots

![EverBGStats overview](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverBGStats/main/media/EverBGStats_1.jpg)

![Weekly Report](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverBGStats/main/media/EverBGStats_2.jpg)

![Match History](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverBGStats/main/media/EverBGStats_3.jpg)

![Your Records](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverBGStats/main/media/EverBGStats_4.jpg)

![Honor, Rank & Rep](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverBGStats/main/media/EverBGStats_5.jpg)

---

![What It Tracks](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverBGStats/main/media/What_It_Tracks.png)

Every finished match saves:

- **Result**: win or loss, the battleground, the date, match length and how long you queued
- **Your numbers**: killing blows, honorable kills, deaths, damage, healing, honor earned, Rank Points earned (with any holiday-week bonus noted separately)
- **Objectives**: flag captures and returns, bases, graveyards and towers assaulted or defended. These are whatever columns the scoreboard shows, so new battlegrounds like Darkspear Islands work automatically.
- **Reputation**: rep earned with that battleground's faction, and your standing afterwards
- **Your spec**: read from your talents ("Restoration (5/0/26)"), so healer and damage matches are told apart
- **The full scoreboard**: every player on both teams, so you can open any recent match later

Some things are tracked outside battlegrounds too: honor and Rank Points earned elsewhere, and honor lost because you were at the honor cap.

**Safe to /reload.** A /reload or disconnect in the middle of a match won't lose it. If you leave a match early, it counts as "left" for the week, but no stats are saved for it.

---

## The window

![Weekly Report](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverBGStats/main/media/Weekly_Report.png)

Your report card for the week:
- Your most played character, with their spec, time in battlegrounds, win rate, and damage or healing
- Eight stat cards: **Rank Points, Honor per Hour, Matches Played, Win Rate, Longest Win Streak, Killing Blows : Deaths, Led Your Team** (matches where you had your side's most KBs, damage or healing) and **Honor Earned** (including honor from outside battlegrounds)
- Each card shows the week before and a green or red arrow for the change
- The season, season week and this week's Rank Point cap, with a rank seal you can hover
- Use **< >** to look back at any past week

On your first login after the weekly reset, last week's report card opens by itself (if you played that week).

![Match History](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverBGStats/main/media/Match_History.png)

Every match, newest first.
- **Sort** by any column: date, battleground, character, result, KB, HK, deaths, damage, healing, honor, rep, length
- **Filter** by battleground, and by wins or losses, with a live summary ("12 matches - 8-4 (67%)")
- **Click a match** to open its full scoreboard: both teams, healers marked, objective columns, your spec and the reputation you earned
- **Export** and **Reset Data** buttons (see below)

![Your Records](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverBGStats/main/media/Your_Records.png)

- **Favorites**: most played battleground, your best and worst battleground (by win rate), most played and best class, and the time of day you play most
- **Personal Bests**: your best single match for KBs, HKs, honor, damage, healing, Rank Points, flag captures and returns, plus your fastest win, longest match, longest win streak and the "Tilt Meter" (your longest losing streak). Click a card to open that match's scoreboard.
- **Lifetime**: your overall win-loss record, win rate, current streak, total time played and queued, and per-match averages
- **Objectives**: a record card for every objective the addon has seen (Most Flag Captures, Most Towers Defended, and so on), with your best match and lifetime totals

![Honor, Rank & Rep](https://raw.githubusercontent.com/Ctrl-Z-Creations/EverBGStats/main/media/Honor_Rep_Rank.png)

- **Overview**
  - Honor held against the cap, with a warning when you're close
  - Honor this week and last week, and honor per hour, both inside the match and including queue time
  - **Best Battleground to Farm**: your battlegrounds ranked by honor per hour
  - Your rank, with progress to the next one and the reward it unlocks
  - Rank Points this week and last week, this week's cap, a note when you're capped, and a projection of when you'd reach Rank 13 and 14 at your current pace
- **Rank Points Lab**: what your matches actually paid.
  - Average per win and per loss, how much extra a win is worth, and points per hour
  - **Rank Points by Battleground**, including any holiday-week bonus you've earned there
  - **How Rank Points Work**: the rules, filled in with your own numbers. You're paid once when a match ends. Kills and objectives don't change the amount. Holiday battlegrounds pay a bonus. Alterac Valley pays no Rank Points. The season's Field of Honor quests pay Rank Points too, and the Lab shows what you've earned outside battlegrounds this week.
  - Blizzard hasn't published the full Rank Points formula, so this section will grow as we learn more about how the system works.
- **Reputation**
  - Rep this week, the average per match, rep per hour, and your best battleground for rep
  - A standing bar for every battleground faction, with "about N matches to Honored" at your current pace
  - **Rewards** at each standing, with icons, item level brackets, prices and tooltips. Every battleground faction for both Alliance and Horde comes with a built-in list. For any quartermaster, just open their window once and the addon saves or updates that list, so it keeps up with patches.
- **Honor Gear**
  - Your honor held and your **Warsong Gulch, Arathi Basin, Alterac Valley and Darkspear Islands marks**, each out of 30. Marks stop at 30, so a capped one turns gold as a reminder to spend some.
  - Every Premier piece for your class and faction, with its price in honor and marks: your armor set (switch sets if your class has more than one), cloaks and insignias, the Rank 14 weapons and the seals that turn a piece Epic. Each row says **Can Buy**, what's still missing ("-3 WSG  -1,150 honor") or the rank it needs, and ticks the pieces you already own.
  - **Your Goal:** click any item to pin it. You see your marks and honor against its price, and how many battlegrounds it takes at your pace ("1,500 more honor: about 2 Arathi Basin matches"). A win gives 3 marks and a loss 1. Armor also shows your set bonus progress and which seal makes it Epic.

### Settings
Click the **gear** next to the character menu (or type `/bgs settings`) for your options: the minimap button, the weekly report popup, the chat summary after each match, window size, resetting the window's position, and the window's glow and ember effects. The same options are in the game's **Options → AddOns → EverBGStats**.

### Your characters
The character menu at the top right filters the window to one character or all of them. It starts on the character you're playing. Honor, Rank & Rep always shows the character you're on, because honor and rank are per character.

---

## Commands

| Command | What it does |
|---|---|
| `/bgs` or `/everbgstats` | Open or close the window |
| `/bgs week` · `history` · `records` · `honor` | Open a specific tab |
| `/bgs settings` | Open the Settings page |
| `/bgs export` | Open the export window |
| `/bgs reset` | Delete data for one character or everything (asks first) |
| `/bgs popup` | Turn the weekly report popup on or off |
| `/bgs chat` | Turn the end-of-match chat summary on or off |
| `/bgs minimap` | Show or hide the minimap button |
| `/bgs glow on` / `off` | Turn the window's glow and ember effects on or off (applies after /reload) |
| `/bgs season N` | Correct the season week if it's ever wrong |
| `/bgs status` | How many matches are saved, and whether one is in progress |

---

## Where your data is stored

Everything is saved in one file on your own computer:

```
World of Warcraft\_forever_\WTF\Account\<YOUR ACCOUNT>\SavedVariables\EverBGStats.lua
```

- **Account-wide.** All your characters share one history, and the character filter splits them apart.
- **Nothing is uploaded or shared.** EverBGStats doesn't talk to other players or any website.
- **Kept small on purpose.** Full scoreboards are kept for your newest 200 matches, plus any match that holds a personal best. Older matches keep all of your own stats, just not the other 19+ players. Long term, the file stays around 1–2 MB.
- **Updates keep your data.** Updating the addon only replaces `Interface\AddOns\EverBGStats`. Your history stays in the WTF folder, and if a new version changes how data is stored, it upgrades your file automatically the first time you log in.
- **Deleting your WTF folder deletes your history.** Use Export if you want a backup.

### Export to a spreadsheet
**History → Export** (or `/bgs export`) gives you every match in your current History view as tab-separated text. Click **Select All**, press **Ctrl+C**, and paste into Google Sheets or Excel. Each match becomes a row with these columns: date, season and week, battleground, character, class, level, faction, result, KBs, HKs, deaths, damage, healing, honor, Rank Points, holiday bonus, match and queue time, role, spec, talents, led team, reputation, and one column for each objective.

### Reset
**History → Reset Data** (or `/bgs reset`) lets you delete **This Character** or **Everything**. Everything asks a second time to be sure. Your settings are kept.

---

## Stays up to date without waiting for an addon update

**Reputation rewards: you can update them yourself.** EverBGStats ships with reward lists for every battleground faction, Alliance and Horde. Blizzard can add or change rewards at any time. Just open a battleground quartermaster's window in game, and the addon reads what they're selling and saves it. Do it once to check a list against the game, or anytime after a patch to bring a list up to date. Nothing to download, and no need to wait for a new version of the addon.

**Honor Gear prices: same idea.** The gear lists and prices ship in the `EverBGStats_Data` folder. Open a PvP vendor in your faction's capital (Champions' Hall or Hall of Legends) and EverBGStats saves what they charge right now, which then wins over the built-in list.

**Your rank and seasons come straight from the game.** Your rank, Rank Points, this week's cap, the season week and the rank rewards are all read live from Forever's own PvP data, so they always match what the game shows. When a new PvP season starts, EverBGStats notices and switches over on its own. New matches are tagged with the new season, and your history from earlier seasons is kept.

---

## Good to know

- **Both factions.** Alliance and Horde each get their own art, banners, rank titles and battleground factions.
- **Works with minimap addons.** The minimap button uses LibDBIcon, so SexyMap, square minimaps, button bags and broker bars can find, skin and place it.
- **Other players' specs aren't available.** The game only gives their class, so specs are shown for you only.
- **The Rank Points Lab leaves out capped matches.** Matches where you'd reached the weekly cap would drag the averages down, so they don't count. Holiday bonuses are picked up from the game's chat messages, so they're only split out on English clients.

---

## Feedback and bugs

Found a bug or have an idea? Open an issue at **https://github.com/Ctrl-Z-Creations/EverBGStats/issues**. A screenshot plus a description of what you were doing helps a lot. If you use BugSack, include its error text too.

## Support

EverBGStats is free and made by me, Sylverbenry of Ctrl+Z Creations. If it's earned a spot in your addon folder, you can support me at **https://ko-fi.com/ctrlzcreations**. Thank you!

## Credits

A big shout-out to **Hermann S Designs** for the **Goodmountain** font and its World of Warcraft-inspired icons, used in the images on this page: **https://github.com/Hermann-S-Designs/Goodmountain**

The minimap button uses **LibStub**, **CallbackHandler-1.0**, **LibDataBroker-1.1** and **LibDBIcon-1.0**, included in the `Libs` folder under their own licenses.

The Honor Gear lists and the Horde reputation reward lists in the `EverBGStats_Data` folder are built from **Lootwise** by **Jamiea** (GPL-2.0, https://www.curseforge.com/projects/1747991), whose PvP pages map Forever's honor vendors. That folder is licensed GPLv2 like its source. Thank you, Jamiea!

## Disclaimer

This addon was crafted with the assistance of AI. I am a designer by trade, not a programmer or coder. AI allows me to bring my ideas to life.
