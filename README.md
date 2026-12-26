# LootLens PoE2

Found an item in Path of Exile 2 and not sure if it's an upgrade? Hover it, press **Ctrl+C**, and a pop-up tells you: equip it, keep it, or skip it, and why.

The numbers come from [Path of Building](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2)'s own calculator, run on **your build** and **the gear you're wearing**. It's free, and works with any class.

> This product isn't affiliated with or endorsed by Grinding Gear Games in any way.

## What LootLens is

LootLens is a free Windows app that sits beside the game, for example on a second monitor. You give it two things: **the build you're following** and **the gear you're wearing**. From then on, every item you copy with Ctrl+C is put on your character inside Path of Building's calculator and compared with what you have on now. You get a plain answer in a small pop-up, so you don't have to work out whether 40 life beats 12% spell damage.

It's for anyone following a guide who keeps finding items that aren't quite what the guide says.

## How it works

1. **Your build.** LootLens reads a guide's passive tree, skills, support gems and gear from a link, a code or a file.
2. **Your gear.** You copy each piece you're wearing once. LootLens remembers it.
3. **An item drops.** You hover it and press Ctrl+C, the game's own copy shortcut.
4. **The calculation.** Path of Building's calculator runs with the new item in place of yours, for each slot it could go in.
5. **The verdict.** A pop-up shows the damage change, the survival change, what you gain, what you lose, and why.

Everything is calculated on your own PC. LootLens never presses a key in the game or changes it.

## Every feature

**Checking items**
- **Verdict pop-up**: EQUIP, SLIGHTLY BETTER, YOUR CALL, KEEP or SKIP, with the numbers and the reason. It doesn't take focus from the game.
- **All gear slots**: weapons, off hands, armour, belts, amulets, both rings, flasks, charms and jewels, including two-handers, dual wielding and your second weapon set.
- **Fair rune comparison**: a new item without runes is also tested with the runes you use now.
- **Waystone check**: GOOD TO RUN, RISKY or NOT YET, from your level, your resistances and the map's modifiers.
- **I equipped this**: one click in the pop-up updates your saved gear.
- **Pause**: ignore Ctrl+C for a while.

**Following a build**
- **Load almost any guide**: Path of Building links and codes, Mobalytics build files, `.build` files and `.zip` files.
- **Stages for every guide**: Act 1 to endgame. The author's own stages are used when there are any, and estimated when there aren't.
- **Main skill choice**: pick the skill that does your damage. LootLens remembers it for each build.
- **Check my level**: reads your level from the game's log when you press it.
- **Reset build**: clear the guide and start another, with a way to bring the old one back.

**The tabs**
- **My finds**: everything worth keeping, best first, re-scored whenever your gear, level or build changes.
- **Upgrade plan**: for each slot, the guide's version, which of its stats you already have, what you can realistically find at your level, and the best runes. The overview shows what to upgrade first.
- **My gear**: what you're wearing. Update it by copying, import your own character from Path of Building, or undo the last change.
- **History**: every item you checked.
- **How it decides + safety**: the exact rules, inside the app.

## Install (Windows 10 or 11, 64-bit)

1. Download **Path of Building (PoE2)** from its [releases page](https://github.com/PathOfBuildingCommunity/PathOfBuilding-PoE2/releases): either the installer or the portable zip (extract it).
2. On this page, choose **Code > Download ZIP**, and extract it. Putting the folder next to the portable Path of Building folder lets the tracker find it by itself. Otherwise it asks you once.
3. Double-click **Start LootLens.bat**. Starting takes 5 to 20 seconds.

Windows may warn you because the file came from the internet and isn't signed. All the code is readable text in the `engine` folder, so you can check it before you run it.

## First-time setup

1. Set **My level** and click **Set**.
2. Load a build:

   | You have | Do this |
   |---|---|
   | A Path of Building link (pobb.in, poe.ninja, maxroll.gg, pob.codes, poe2db.tw, pastebin.com, rentry.co) | Paste it and click **Load** |
   | A Path of Building export code | Paste it and click **Load** |
   | A Mobalytics guide link | Paste it and click **Load**. The guide opens in your browser: click **Download Build File** in its **Build Planner Export** section, and the tracker loads it by itself |
   | Another guide site | The same. Look for a `.build` download, or a Path of Building link or code to copy |
   | A `.build` file or a `.zip` of them | **Open build file** |

**Changing builds?** Press **Reset build**. It removes the guide and all its stages, and keeps your gear unless you tick **New character**. If you change your mind, open it again and press **Bring back last reset**.

**Levelled up?** Press **Check my level**, or type your level and press **Set**.

**Every guide is split into stages** in the **Build** list, and the tracker picks the closest for your level. Switch as you level up.

- Stages the author made (Act 1, Early maps, Endgame and so on) are used as they are. This works for Path of Building guides with several sets, and for zips of `.build` files.
- If a guide leaves out a small passive that joins two parts of its tree, the tracker adds it and tells you.
- If a guide starts after the campaign, the tracker adds **Act 1, Act 2, Act 3, Act 4** and **Before maps**, marked **(estimate)**. It keeps the passives you could have by then, nearest notable first, and only the skills, gem levels and support gems that fit. An author's own levelling guide is better when there is one, because many builds level with different skills.

3. Go to **My gear**, tick **Update my gear**, press Ctrl+C on each thing you're wearing (rings, flasks and charms too), then untick it.

**For the most accurate numbers**, load your guide first. Then import your own character in Path of Building, export its code, paste it in the box at the top, and press **Import my character** on the **My gear** tab. The tracker then uses your real passive tree, gems and gear, and keeps the guide as the target. Loading a guide never changes My gear.

If the pop-up hides behind the game, set the game's display mode to **Windowed Fullscreen**.

## What the verdicts mean

| Verdict | Meaning |
|---|---|
| EQUIP | A clear upgrade |
| SLIGHTLY BETTER | A small upgrade |
| YOUR CALL | A trade, such as more damage for less survival, or it costs you Spirit |
| KEEP | Useful later: you can't use it yet, it needs runes first, or it's a jewel or charm the build wants |
| SKIP | No real gain |
| CAN'T READ / CAN'T SCORE | The tracker doesn't guess. Judge this one yourself |

**The rule:** score = damage change + 40% of the survival change + 30% of the movement speed change. A score of 3 or more is EQUIP; 0.75 or more is SLIGHTLY BETTER. Losing more than 10% survival, or more than 3% damage, is never an automatic EQUIP. To change it, edit `verdict` and `score` in `engine/engine.lua`.

### Waystones

Copy a waystone and you get **GOOD TO RUN** (risk 0 to 3), **RISKY** (4 to 7) or **NOT YET** (8 or more). Risk adds up from how far the monsters' level is above yours, your resistances after the endgame penalty, and each dangerous modifier. It's a rule of thumb, not a calculation: Path of Building can't simulate PoE2 maps. Modifiers it doesn't know are listed as "Not counted".

## Which builds work

The tracker isn't written for one build. It asks Path of Building, which covers every class. Automated tests with Path of Building 0.28.0 found:

| Tested | Result |
|---|---|
| All 27 ascendancies, one basic setup each | The better weapon got EQUIP and the worse one SKIP every time |
| 1,851 item bases and 507 unique items | All read without a crash |
| 572 skills, each on its own | 381 show damage. Most of the other 191 are buffs, curses, auras and triggers, which do no damage themselves |
| Dual wielding, shields, quivers, two-handers, minions | Work |
| Act stages made for all 27 ascendancies (135 stages) | Points, connections and gem levels were all possible |
| Five full Mobalytics guides, 29 stages | Every skill, support gem and gear slot loaded. Passives did too, except a few, mostly jewel sockets, that sit far from the rest of the guide's own tree. The app tells you when that happens |
| Three players' shared characters (Deadeye, Infernalist, Stormweaver) | Damage and life for the Deadeye and Stormweaver matched the numbers saved in the build exactly. The Infernalist's life matched, and its energy shield was 1.5% lower than saved, which is also what Path of Building 0.28.0 itself gives |
| Damaged files and half-copied codes | Refused, and the build you had stays loaded |

Most of these are basic setups, not finished endgame builds, so treat close calls with care.

- Damage means the **Main skill** selected at the top. If that isn't what you kill things with, change it. The tracker remembers your choice for each build.
- If the main skill shows 0 DPS, only survival is compared, and the pop-up says so. Pick the skill that does your damage.
- Triggered skills and a few others, such as Thunderstorm and Valako's Charge, are compared on **damage per hit**, because Path of Building has no DPS figure for them. The app says "per hit" when it does this.
- **Bloodmoon Crystals, Fulmination and Briarpatch have no damage number**, because no calculator can give them one. The app says so and explains what to pick instead. See [the table](#skills-without-a-damage-number).
- Runic Tempering deals your Thorns damage, so it shows 0 until you wear something with Thorns. Its DPS counts one hit per 5-second cooldown. The real figure depends on how often enemies hit you.
- Spiralling Conspiracy makes Path of Building 0.28.0 itself report an error when tested alone. Path of Building has already fixed this in its development version.

## Skills without a damage number

These deal a share of another skill's damage. The figures are from the game's own data, for gem levels 1 to 20.

| Skill | What is known | Main skill to choose |
|---|---|---|
| Bloodmoon Crystals | Each hit deals 7.1% to 9% of the highest expected Bleeding damage left on the target. Nothing else raises it. Fires 4 projectiles, up to 3 uses stored, 0.33-second cooldown | The skill that causes the Bleeding |
| Fulmination | The first time a skill hits a Shocked enemy near you, it also hits up to 8 other Shocked enemies, for 90% to 71% less damage, as Lightning | The skill you hit with |
| Briarpatch | Stores 1% of your Physical Attack damage, up to 9 (level 1) or 256 (level 20). Your next Spell turns it into Thorny Ground: 3-metre radius, 6 seconds, once every 8 seconds, 10% critical hit chance. Thorns bonuses apply. **How often it hits isn't published** | Your Physical attack |

## Known limits

- Without your own character loaded, it uses the guide's passives and gems, with gem levels guessed from your level.
- Precursor Tablets aren't scored.
- Charms and unusual unique effects are listed, not scored. Item rarity is shown, not scored.
- It doesn't track the jewels you already use.
- Items added in a new patch show CAN'T READ until Path of Building updates.
- It understands English item text only.

## Safety and GGG's rules

**What it does:** reads the clipboard once each time something is copied, and uses the text only if it starts like a Path of Exile item. It reads the Path of Building folder and saves files only in its own folder.

**Check my level:** each press reads the game's own log file (`Client.txt`) once and uses only the lines saying a character levelled up. It asks which character is yours, and never watches the log. [GGG's rules](https://www.pathofexile.com/developer/docs) allow reading the log when you know what it's used for.

**What it never does:** press keys or click for you, read the game's screen or memory, change the game or its files, or do anything in the game on a timer.

**Internet:** it goes online only when you press **Load** on a build link. No accounts, no tracking.

**Guide pages:** the tracker doesn't read Mobalytics or other guide pages itself, because Mobalytics' [terms](https://mobalytics.gg/terms/) don't allow tools to do that. It opens the page in your browser and you download the file. For up to 10 minutes it then watches your Downloads folder for a new `.build` or `.zip` file, and your clipboard for a build code.

GGG's [third-party policy](https://www.pathofexile.com/developer/docs) permits tools that run separately from the game, but doesn't encourage them, and allows one clipboard read per key press. This tool is built to fit that. Only GGG decides, though, so nobody can promise you zero risk. Use it at your own discretion.

If you change the code, please don't add automatic key presses, repeated clicks, screen watching, or anything that reads the game itself. That can get users' accounts terminated.

## Problems

| Problem | Try |
|---|---|
| "Could not start" | Check Path of Building opens by itself, and that both folders are fully extracted |
| No pop-up | Untick **Pause**, load a build, and use Windowed Fullscreen |
| My gear shows items you don't own | Someone's guide was imported as your character. Press **Undo last change**, or update My gear by copying what you wear |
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
| `tests/` | Class, setup, guide and act-stage checks. Run from the Path of Building folder with LuaJIT, with `TRACKER_ENGINE` set to the engine folder |

Your `gear`, `builds` and `data` folders are created on first run and ignored by git. Don't commit other people's guide files.

## Licence

MIT, see [LICENSE](LICENSE). `engine/pob_stubs.lua` comes from Path of Building Community, also MIT; its notices are in `engine/Path of Building LICENSE.md`.
