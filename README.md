# LootLens PoE2

Found an item in Path of Exile 2 and not sure if it's an upgrade? Hover it, press **Ctrl+C**, and a pop-up tells you to equip it, keep it or skip it, and why.

LootLens is a free Windows app that sits beside the game, for example on a second monitor. It knows **the build you're following** and **the gear you're wearing**, and runs both through [Path of Building](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2)'s own calculator. It works with any class.

> This product isn't affiliated with or endorsed by Grinding Gear Games in any way.

## How it works

1. You load a guide. LootLens reads its passive tree, skills, support gems and gear.
2. You copy each piece of gear you're wearing, once.
3. When an item drops, you hover it and press Ctrl+C, the game's own copy shortcut.
4. The calculator tries the item in every slot it could go in, in place of what you have on.
5. A pop-up shows the verdict: the change in damage and survival, what you gain, what you lose, and the reason.

All of this happens on your own PC.

## Features

**Checking items**
- Weapons, off hands, armour, belts, amulets, rings and flasks, including two-handers, dual wielding and your second weapon set. Jewels are tried in an empty socket.
- Runes, soul cores and idols are tried in everything you wear that can hold them. You see the best place, what it adds there, and what a swap would destroy.
- Gems: what a skill gem's level does for your damage, which support to swap out, and what an uncut gem can make for your build.
- Charms, tablets and relics get a rule-of-thumb verdict.
- A new item without runes is also tested with the runes you use now, so the comparison is fair.
- Waystones get a risk check for your level and resistances.
- Anything else, such as currency, still gets a pop-up saying what it does.
- The pop-up doesn't take focus from the game. Its **I equipped this** button updates your saved gear, and **Pause** stops it for a while.

**Following a build**
- Guides are split into stages, from Act 1 to endgame.
- **Main skill** picks the skill that does your damage, and is remembered for each build.
- **Check my level** reads your level from the game's log.
- **Reset build** clears the guide so you can start another.

**Tabs**
- **My finds:** items worth keeping, best first, scored again whenever your gear, level or build changes.
- **Upgrade plan:** what to upgrade first and, for each slot, the guide's item, the stats you can realistically find at your level, and the best runes.
- **My gear:** what you're wearing, and the runes counted in each item.
- **History:** every item you checked.
- **How it decides + safety:** the rules, inside the app.

## Install (Windows 10 or 11, 64-bit)

1. Download **Path of Building (PoE2)** from its [releases page](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases): either the installer or the portable zip (extract it).
2. On this page, choose **Code > Download ZIP**, and extract it. Putting the folder next to the portable Path of Building folder lets LootLens find it by itself. Otherwise it asks you once.
3. Double-click **Start LootLens.bat**. Starting takes 5 to 20 seconds.

Windows may warn you because the file came from the internet and isn't signed. All the code is readable text in the `engine` folder, so you can check it before you run it.

## First-time setup

1. Set **My level** and click **Set**.
2. Load a build, using the table below.
3. Go to **My gear**, tick **Update my gear**, press Ctrl+C on each thing you're wearing (rings, flasks and charms too), then untick it.

| You have | Do this |
|---|---|
| A Path of Building link (pobb.in, poe.ninja, maxroll.gg, pob.codes, poe2db.tw, pastebin.com, rentry.co) | Paste it and click **Load** |
| A Path of Building export code | Paste it and click **Load** |
| A Mobalytics guide link | Paste it and click **Load**. The guide opens in your browser: click **Download Build File** in its **Build Planner Export** section, and LootLens loads it by itself |
| Another guide site | The same. Look for a `.build` download, or a Path of Building link or code to copy |
| A `.build` file or a `.zip` of them | **Open build file** |

If the pop-up hides behind the game, set the game's display mode to **Windowed Fullscreen**.

**For the most accurate numbers**, load your guide, then import your own character in Path of Building and export its code. Paste the code in the box at the top and press **Import my character** on the **My gear** tab. LootLens then uses your real passive tree, gems and gear, and keeps the guide as the target.

## As you play

- **You levelled up:** press **Check my level**, or type your level and press **Set**. Then see if a later stage in the **Build** list fits.
- **You want another build:** press **Reset build**. Your gear stays unless you tick **New character**, and **Bring back last reset** undoes it.

### Stages

- Stages the author made are used as they are. They come from Path of Building guides with several sets, or from zips of `.build` files.
- If a guide starts after the campaign, LootLens adds **Act 1** to **Act 4** and **Before maps**, marked **(estimate)**. It keeps the passives you could have by then, nearest notable first, and only the skills, gem levels and support gems that fit. An author's own levelling guide is better when there is one, because many builds level with different skills.
- If a guide leaves out a small passive that joins two parts of its tree, LootLens adds it and tells you.

## What the verdicts mean

| Verdict | Meaning |
|---|---|
| EQUIP | A clear upgrade |
| SLIGHTLY BETTER | A small upgrade |
| YOUR CALL | A trade, such as more damage for less survival, or it costs you Spirit |
| KEEP | Useful later: you can't use it yet, it needs a socket or runes first, or it's a jewel the build wants |
| SKIP | No real gain |
| SOCKET IT / SWAP IN | A rune that helps: in an empty socket, or in place of one you have. Swapping destroys the old one |
| USE IT | A gem or tablet worth using |
| IN USE | Your build already has it. The numbers show what it adds |
| NOT GEAR | It doesn't change your build by itself |
| CAN'T READ / CAN'T SCORE | LootLens doesn't guess. Judge this one yourself |

**The rule:** score = damage change + 40% of the survival change + 30% of the movement speed change. A score of 3 or more is EQUIP; 0.75 or more is SLIGHTLY BETTER. Losing more than 10% survival, or more than 3% damage, is never an automatic EQUIP. To change it, edit `verdict` and `score` in `engine/engine.lua`.

### Runes and gems

- An empty socket is free, so a small gain is enough for SOCKET IT. A swap needs a score of 0.75.
- Skill gems are compared with the highest level you could normally use.
- Support gems are tried on every skill in the build, and in place of each support on your main skill.
- Effects Path of Building can't calculate are listed, not scored.

### Charms, tablets and relics

These are rules of thumb, not calculations. Charms are rated by what they protect you from, how much that matters for your character, and how often they work, because there's no number for being frozen or stunned. Tablets are judged on what they add to your maps, and relics on what helps in the Trial of the Sekhemas.

### Waystones

Copy a waystone and you get **GOOD TO RUN** (risk 0 to 3), **RISKY** (4 to 7) or **NOT YET** (8 or more). Risk adds up from how far the monsters' level is above yours, your resistances after the endgame penalty, and each dangerous modifier. It's a rule of thumb, not a calculation: Path of Building can't simulate PoE2 maps. Modifiers it doesn't know are listed as "Not counted".

## Which builds work

Path of Building covers every class, so LootLens does too. These are the tests, run with Path of Building 0.28.0:

| Tested | Result |
|---|---|
| All 27 ascendancies, one basic setup each | The better weapon got EQUIP and the worse one SKIP every time |
| 1,851 item bases and 507 unique items | All read without a crash |
| 3,222 copies of things you don't wear: every rune, soul core, idol, gem and charm, on two builds | Every one got an answer with a reason, and none changed the build's own numbers |
| 572 skills, each on its own | 381 show damage. Most of the other 191 are buffs, curses, auras and triggers, which do no damage themselves |
| Dual wielding, shields, quivers, two-handers, minions | Work |
| Act stages made for all 27 ascendancies (135 stages) | Points, connections and gem levels were all possible |
| Five full Mobalytics guides, 29 stages | Every skill, support gem and gear slot loaded. Passives did too, except a few, mostly jewel sockets, that sit far from the rest of the guide's own tree. The app tells you when that happens |
| Three players' shared characters (Deadeye, Infernalist, Stormweaver) | Damage and life for the Deadeye and Stormweaver matched the numbers saved in the build exactly. The Infernalist's life matched, and its energy shield was 1.5% lower than saved, which is also what Path of Building 0.28.0 itself gives |
| Damaged files and half-copied codes | Refused, and the build you had stays loaded |

Most of the class and skill tests use basic setups, not finished endgame builds, so treat close calls with care.

### About the damage figure

- It's for the **Main skill** you selected. If that shows 0 DPS, only survival is compared, and the pop-up says so.
- Triggered skills and a few others, such as Thunderstorm and Valako's Charge, are compared on damage **per hit**, because Path of Building has no DPS figure for them.
- Runic Tempering deals your Thorns damage, so it shows 0 until you wear something with Thorns. Its DPS counts one hit per 5-second cooldown. The real figure depends on how often enemies hit you.
- Spiralling Conspiracy makes Path of Building 0.28.0 report an error when tested alone. This is already fixed in its development version.

### Skills without a damage number

These deal a share of another skill's damage, so no calculator can give them a number of their own. The figures are from the game's own data, for gem levels 1 to 20.

| Skill | What is known | Main skill to choose |
|---|---|---|
| Bloodmoon Crystals | Each hit deals 7.1% to 9% of the highest expected Bleeding damage left on the target. Nothing else raises it. Fires 4 projectiles, up to 3 uses stored, 0.33-second cooldown | The skill that causes the Bleeding |
| Fulmination | The first time a skill hits a Shocked enemy near you, it also hits up to 8 other Shocked enemies, for 90% to 71% less damage, as Lightning | The skill you hit with |
| Briarpatch | Stores 1% of your Physical Attack damage, up to 9 (level 1) or 256 (level 20). Your next Spell turns it into Thorny Ground: 3-metre radius, 6 seconds, once every 8 seconds, 10% critical hit chance. Thorns bonuses apply. **How often it hits isn't published** | Your Physical attack |

## Known limits

- Without your own character loaded, it uses the guide's passives and gems, with gem levels guessed from your level.
- It knows the build's gems, not the ones you own, and it doesn't know which jewels you already use.
- Item rarity and unusual unique effects aren't scored.
- Items added in a new patch show CAN'T READ until Path of Building updates.
- It understands English item text only.
- Loading straight from a link hasn't been tested on every site. If a link fails, paste the build's export code instead.

## Safety and GGG's rules

**What it reads**
- **The clipboard:** once each time something is copied. The text is used only if it starts like a Path of Exile item, or is a build code while LootLens is waiting for one.
- **The game's log** (`Client.txt`): once each time you press **Check my level**, and only the lines saying a character levelled up.
- **Your Downloads folder:** for up to 10 minutes after you open a guide page from LootLens, to pick up a new `.build` or `.zip` file.
- **The Path of Building folder.** It saves files only in its own folder.

**What it never does:** press keys or click for you, read the game's screen or memory, change the game or its files, or do anything in the game on a timer.

**Internet:** only when you press **Load** on a build link. No accounts, no tracking. Guide pages open in your own browser, because Mobalytics' [terms](https://mobalytics.gg/terms/) don't allow tools to read them.

GGG's [third-party policy](https://www.pathofexile.com/developer/docs) permits tools that run separately from the game, but doesn't encourage them. It allows one clipboard read per key press, and reading the log when you know what it's used for. LootLens is built to fit that. Only GGG decides, though, so nobody can promise you zero risk. Use it at your own discretion.

If you change the code, please don't add automatic key presses, repeated clicks, screen watching, or anything that reads the game itself. That can get users' accounts terminated.

## Problems

| Problem | Try |
|---|---|
| "Could not start" | Check Path of Building opens by itself, and that both folders are fully extracted |
| Nothing opens | Close any copy that's already running. Only one can run at a time |
| No pop-up | Untick **Pause**, load a build, and use Windowed Fullscreen |
| My gear shows items you don't own | Someone's guide was imported as your character. Press **Undo last change** |
| Verdicts look wrong | Check **My level**, **Main skill**, and that **My gear** matches what you wear |
| Everything says CAN'T READ | Set the game's language to English, and update Path of Building |

Still stuck? Open an issue with the item's copied text and the last lines of `data/errors.txt`, if that file exists.

## For developers

No build step: `run.ps1` compiles the C# with Windows PowerShell when it starts, so stick to C# 5.

| File | Purpose |
|---|---|
| `engine/App.cs` | The window, pop-up, saved gear and finds |
| `engine/Engine.cs` | Runs Lua inside the app, and reads build links |
| `engine/engine.lua` | Loads builds and scores items with Path of Building |
| `engine/pob_stubs.lua` | Path of Building's file that lets it run without its window |
| `tests/` | Class, setup, guide, act-stage, rune, gem and charm checks. Run from the Path of Building folder with LuaJIT, with `TRACKER_ENGINE` set to the engine folder |

Your `gear`, `builds` and `data` folders are created on first run and ignored by git. Don't commit other people's guide files.

## Licence

MIT, see [LICENSE](LICENSE). `engine/pob_stubs.lua` comes from Path of Building Community, also MIT; its notices are in `engine/Path of Building LICENSE.md`.
