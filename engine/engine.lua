-- Runs Path of Building's own calculator without its window.
-- LH_DIR is set by the host to this folder (with a trailing separator); the
-- working directory must be the Path of Building folder.
package.path = "./lua/?.lua;./lua/?/init.lua;./?.lua;" .. package.path
package.cpath = "./?.dll;" .. package.cpath
dofile(LH_DIR .. "pob_stubs.lua")
function ConPrintf() end
function GetVirtualScreenSize() return 1920, 1080 end
local callbacks = {}
function SetCallback(name, func) callbacks[name] = func end
function GetCallback(name) return callbacks[name] end
function SetMainObject(obj) LH_MAIN = obj end
local function run(name, ...)
	if callbacks[name] then return callbacks[name](...) end
	if LH_MAIN and LH_MAIN[name] then return LH_MAIN[name](LH_MAIN, ...) end
end
local realRequire = require
function require(name)
	if name == "lcurl.safe" then return end -- no networking from in here
	return realRequire(name)
end
local realPrint = print
print = function() end

local json, bp
local worn, info = {}, {}

function LH_boot()
	arg = arg or {}
	dofile("Launch.lua")
	run("OnInit"); run("OnFrame")
	if LH_MAIN.promptMsg then error(LH_MAIN.promptMsg) end
	json = require("dkjson")
	bp = LoadModule("Modules/BuildExportPoE2")
	return "ok"
end

local function B() return LH_MAIN.main.modes["BUILD"] end
local function frame() run("OnFrame") end
local function rebuild() local b = B(); b.buildFlag = true; frame() end
local function clean(s) return (tostring(s or ""):gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", "")) end

local function skillList()
	local out = {}
	for i, g in ipairs(B().skillsTab.socketGroupList) do
		local names = {}
		for _, s in ipairs(g.displaySkillList or {}) do table.insert(names, s.activeEffect.grantedEffect.name) end
		local label = clean(g.label ~= "" and g.label or names[1] or g.displayLabel or "")
		if #names > 0 then table.insert(out, { index = i, name = label }) end
	end
	return out
end

-- Skills whose damage is a copy or a share of another skill's. No calculator gives them a number of their
-- own, so say what the game does say about them, at this gem's level, and what to pick instead.
local BORROWED = {
	["Bloodmoon Crystals"] = function(v) return ("each hit deals %s%% of the Bleeding damage left on the enemy, and nothing else raises it. Use the skill that causes the Bleeding as your main skill."):format(v / 10) end,
	["Fulmination"] = function(v) return ("it repeats your skills' hits on up to 8 Shocked enemies, for %d%% less damage. Use the skill you hit with as your main skill."):format(-v) end,
	["Briarpatch"] = function(v) return ("it stores 1%% of your Physical Attack damage, up to %d, and Thorns bonuses raise it. How often it hits isn't published. Use your Physical attack as your main skill."):format(v) end,
}
local function borrowed(onlyMain)
	local out, seen = {}, {}
	for i, g in ipairs(B().skillsTab.socketGroupList) do
		for _, s in ipairs((not onlyMain or i == B().mainSocketGroup) and g.displaySkillList or {}) do
			local e = s.activeEffect
			local name = e.grantedEffect.name
			local set = BORROWED[name] and not seen[name] and e.grantedEffect.statSets[1]
			local row = set and (set.levels[e.level] or set.levels[1])
			if row and row[1] then seen[name] = true; table.insert(out, name .. " has no damage number of its own: " .. BORROWED[name](row[1])) end
		end
	end
	return out
end

-- Damage of one skill, and whether it is "per hit" instead of per second.
-- Path of Building leaves burning and other damage over time out of its combined figure for some
-- skills (Incinerate, Soul Extraction), and gives only a per-hit figure for others (Thunderstorm).
local function single(o)
	local d = o.CombinedDPS or 0
	if o.Minion and (o.Minion.CombinedDPS or 0) > d then d = o.Minion.CombinedDPS end
	local avg = o.AverageDamage or 0
	if d > 0 and d >= avg / 100 then return d, false end
	local dot = (o.TotalDot or 0) + (o.IgniteDPS or 0) + (o.PoisonDPS or 0) + (o.BleedDPS or 0)
	if dot > 0 and dot >= avg / 100 then return dot, false end
	if avg > 0 then return avg, true end
	return d, false
end

-- Essence Drain and similar skills keep the hit and the damage over time in separate
-- "stat sets", and Path of Building shows one at a time. Returns the gem and set count if so.
local function dotSkill()
	if info.full then return end
	local g = B().skillsTab.socketGroupList[B().mainSocketGroup]
	local s = g and (g.displaySkillList or {})[g.mainActiveSkill or 1]
	local ge = s and s.activeEffect.grantedEffect
	if not ge or not ge.statSets or not ge.statSets[2] or ge.statSets[2].label ~= "Damage over Time" then return end
	return s.activeEffect.srcInstance, ge.id
end

-- calc(override) -> output, total dps
local function calculator()
	local b = B()
	local inst, id = dotSkill()
	if not inst then
		local calc, base = b.calcsTab:GetMiscCalculator()
		local function dps(o) return info.full and (o.FullDPS or 0) > 0 and o.FullDPS or single(o) end
		return function(ov) local o = ov and calc(ov) or base; return o, dps(o) end
	end
	inst.statSet = inst.statSet or {}
	local calc = b.calcsTab:GetMiscCalculator()
	return function(ov)
		local keep = inst.statSet[id]
		inst.statSet[id] = 2; local o2 = calc(ov or {}); local dot = single(o2)
		inst.statSet[id] = 1; local o1 = calc(ov or {}); local hit = single(o1)
		inst.statSet[id] = keep
		return o1, hit + dot, hit, dot
	end
end

local function pickMain(chosen)
	-- Keep the build's own choice when it does damage, otherwise the first skill that does.
	local b = B()
	local function works()
		local _, d = calculator()()
		if d > 0 then return true end
		-- Some skills keep their damage in a later part (an explosion, a cloud). Use the strongest part.
		local g = b.skillsTab.socketGroupList[b.mainSocketGroup]
		local s = g and (g.displaySkillList or {})[g.mainActiveSkill or 1]
		local ge, inst = s and s.activeEffect.grantedEffect, s and s.activeEffect.srcInstance
		if info.full or not (inst and ge and ge.statSets and ge.statSets[2]) then return false end
		inst.statSet = inst.statSet or {}
		local keep, best, bestDps = inst.statSet[ge.id], nil, 0
		for i = 1, #ge.statSets do
			inst.statSet[ge.id] = i; rebuild()
			local ok, _, d2 = pcall(calculator())
			if ok and d2 > bestDps then best, bestDps = i, d2 end
		end
		inst.statSet[ge.id] = best or keep; rebuild()
		return best ~= nil
	end
	if works() or chosen then return end
	local perHit
	for _, s in ipairs(skillList()) do
		b.mainSocketGroup = s.index; rebuild()
		if works() then
			local _, hitOnly = single(b.calcsTab.mainOutput)
			if not hitOnly then return end
			perHit = perHit or s.index
		end
	end
	b.mainSocketGroup = perHit or 1; rebuild(); works()
end

-- Campaign resistance penalty for a level, so a level 50 character is not judged as endgame.
local function penalty(level)
	for _, p in ipairs({ { 15, 0 }, { 30, -10 }, { 42, -20 }, { 54, -30 }, { 60, -40 }, { 65, -50 } }) do
		if level < p[1] then return p[2] end
	end
	return -60
end

-- kind: "xml" (Path of Building build) or "build" (in-game planner / Mobalytics file)
local guide = {}
local readGuide, readGuideXml
-- Act stages worked out from a guide that has none. Levels and quest points per act are Path of Building's own.
-- Ascendancy points and support sockets are typical for that part of the game. Keep in step with ACTS in Engine.cs.
local ACTS = {
	{ level = 16, points = 19, asc = 0, supports = 2 }, { level = 33, points = 40, asc = 2, supports = 2 }, { level = 46, points = 57, asc = 4, supports = 3 },
	{ level = 54, points = 69, asc = 4, supports = 3 }, { level = 65, points = 88, asc = 6, supports = 4 },
}

-- Keep only `budget` of the guide's passives: walk out from the start to the nearest notable or keystone, then the next one.
local function keepNearest(spec, start, budget, wanted)
	local kept, used = { [start.id] = true }, 0
	while used < budget do
		local from, queue, goal, last = {}, {}, nil, nil
		for id in pairs(kept) do table.insert(queue, spec.nodes[id]) end
		table.sort(queue, function(a, b) return a.id < b.id end)
		local i = 1
		while queue[i] and not goal do
			local near = {}
			for _, o in ipairs(queue[i].linked) do if wanted(o) and not kept[o.id] and not from[o.id] then table.insert(near, o) end end
			table.sort(near, function(a, b) return a.id < b.id end)
			for _, o in ipairs(near) do
				from[o.id] = queue[i]; table.insert(queue, o); last = o
				if o.type == "Notable" or o.type == "Keystone" then goal = o; break end
			end
			i = i + 1
		end
		goal = goal or last
		if not goal then break end
		local path = {}
		while goal and not kept[goal.id] do table.insert(path, 1, goal); goal = from[goal.id] end
		for _, n in ipairs(path) do
			if used < budget then kept[n.id] = true; if not n.isFreeAllocate then used = used + 1 end end
		end
	end
	return kept
end

local function trimToAct(index)
	local act, b = ACTS[tonumber(index)], B()
	if not act then return end
	local spec, tab, level = b.spec, b.skillsTab, math.min(act.level, b.characterLevel)
	local start, asc
	for _, n in pairs(spec.allocNodes) do
		if n.type == "ClassStart" then start = n
		elseif n.type == "AscendClassStart" and n.ascendancyName == spec.curAscendClassBaseName then asc = n end
	end
	if not start then return end
	local kept = keepNearest(spec, start, act.points, function(n) return n.alloc and not n.ascendancyName and n.type ~= "ClassStart" end)
	if asc then for id in pairs(keepNearest(spec, asc, act.asc, function(n) return n.alloc and n.ascendancyName == asc.ascendancyName end)) do kept[id] = true end end
	local drop = {}
	for id, n in pairs(spec.allocNodes) do if not kept[id] then table.insert(drop, n) end end
	for _, n in ipairs(drop) do spec:DeallocSingleNode(n) end
	spec:BuildAllDependsAndPaths()

	local main, keep = tab.socketGroupList[b.mainSocketGroup], {}
	for _, g in ipairs(tab.socketGroupList) do
		local gems, supports, ok = {}, 0, true
		for _, gem in ipairs(g.gemList) do
			local d = gem.gemData
			local e = d and d.grantedEffect
			if e and e.support then
				supports = supports + 1
				if supports <= act.supports then table.insert(gems, gem) end
			else
				if e then
					local first = e.levels[d.Tier or 1] or e.levels[1]
					if (first.levelRequirement or 0) > level then ok = false end
					while (gem.level or 1) > 1 and e.levels[gem.level] and (e.levels[gem.level].levelRequirement or 0) > level do gem.level = gem.level - 1 end
				end
				table.insert(gems, gem)
			end
		end
		if ok then g.gemList = gems; tab:ProcessSocketGroup(g); table.insert(keep, g) end
	end
	if #keep > 0 then
		b.mainSocketGroup = 1
		for i = #tab.socketGroupList, 1, -1 do table.remove(tab.socketGroupList, i) end
		for i, g in ipairs(keep) do tab.socketGroupList[i] = g; if g == main then b.mainSocketGroup = i end end
	end
	b.configTab.input.resistancePenalty = penalty(b.characterLevel)
	b.configTab:BuildModList()
	table.insert(info.warnings, "This act stage is an estimate worked out from the guide's later tree")
end

-- Mobalytics lists a passive twice when it is taken for both weapon sets, or as a normal point and a set point. Path of Building
-- keeps only the last one, which can cut most of the tree off, so merge them: anything not for one set alone is a normal passive.
local function mergePassives(list)
	local out, at = {}, {}
	for _, p in ipairs(type(list) == "table" and list or {}) do
		if type(p) == "string" then p = { id = p } end
		if type(p) == "table" and p.id then
			local old = at[p.id]
			if not old then
				local copy = {}
				for k, v in pairs(p) do copy[k] = v end
				at[p.id] = copy; table.insert(out, copy)
			else
				if (tonumber(old.weapon_set) or 0) ~= (tonumber(p.weapon_set) or 0) then old.weapon_set = nil end
				old.additional_text = old.additional_text or p.additional_text
			end
		end
	end
	return out
end

-- Some guides leave out a small passive that joins two parts of their tree, which would cut off everything beyond it.
-- Returns up to two ordinary passives that reach the nearest cut-off one, or nil if it is further away than that.
local function joinGap(spec, list)
	local wanted, queue, from, steps = {}, {}, {}, {}
	for _, p in ipairs(list) do wanted[p.id] = true end
	for _, n in pairs(spec.allocNodes) do if not n.ascendancyName and n.type ~= "AscendClassStart" then table.insert(queue, n); steps[n.id] = 0 end end
	table.sort(queue, function(a, b) return a.id < b.id end)
	local i = 1
	while queue[i] do
		local n = queue[i]; i = i + 1
		for _, o in ipairs(n.linked) do
			if not steps[o.id] and not o.ascendancyName and o.stringId then
				if wanted[o.stringId] then
					local out = {}
					while steps[n.id] > 0 do table.insert(out, n.stringId); n = from[n.id] end
					return #out > 0 and out or nil
				elseif o.type == "Normal" and not o.isOnlyWeaponSet and steps[n.id] < 2 then
					steps[o.id] = steps[n.id] + 1; from[o.id] = n; table.insert(queue, o)
				end
			end
		end
	end
end

function LH_load(kind, text, level, own, act)
	level = tonumber(level)
	info = { warnings = {} }
	local main = LH_MAIN.main
	if kind == "xml" then
		-- Some sites leave rune ID codes in the item text. Path of Building tries to read them as stats, which can take minutes.
		text = text:gsub("Rune ID: [^\n<]*", "")
		-- Given a damaged file, Path of Building quietly keeps the build it already had, so check it first.
		local parsed = common.xml.ParseXML(text)
		local root, parts = parsed and parsed[1], {}
		for _, e in ipairs(type(root) == "table" and root or {}) do if type(e) == "table" and e.elem then parts[e.elem] = e end end
		local spec
		for _, e in ipairs(parts.Tree or {}) do if type(e) == "table" and e.elem == "Spec" then spec = true end end
		if not parts.Build or not spec then error("That Path of Building file is damaged or incomplete. Copy the code or download the file again.") end
		main:SetMode("BUILD", false, "Tracker", text); frame()
		if not B().itemsTab then error("Path of Building could not open that build.") end
		if level then B().characterLevel = level; B().characterLevelAutoMode = false end
		for _, g in ipairs(B().skillsTab.socketGroupList) do if g.includeInFullDPS then info.full = true end end
		if own ~= "1" then guide = readGuideXml() end
	else
		local t, _, err = json.decode(text)
		if type(t) ~= "table" or not (t.passives or t.skills) then error("That .build file could not be read. " .. tostring(err or "")) end
		main:SetMode("BUILD", false, "Tracker"); frame()
		local b = B()
		b.characterLevel = level or 60; b.characterLevelAutoMode = false
		b.skillsTab.defaultGemLevel = "characterLevel"
		t.passives = mergePassives(t.passives)
		local unknown, disconnected = bp.ImportTree(b.spec, t)
		local joined = 0
		while disconnected > 0 and joined < 20 do
			local add = joinGap(b.spec, t.passives)
			if not add then break end
			for _, id in ipairs(add) do table.insert(t.passives, { id = id }); joined = joined + 1 end
			unknown, disconnected = bp.ImportTree(b.spec, t)
		end
		if joined > 0 then table.insert(info.warnings, joined == 1 and "the guide left out 1 small passive that joins up its tree, so I added it" or "the guide left out " .. joined .. " small passives that join up its tree, so I added them") end
		if #unknown > 0 then table.insert(info.warnings, #unknown .. " passives in the guide are not in the current tree") end
		if disconnected > 0 then table.insert(info.warnings, disconnected == 1 and "1 passive in the guide isn't joined to the rest of its tree, so it isn't counted" or disconnected .. " passives in the guide aren't joined to the rest of its tree, so they aren't counted") end
		local set = b.skillsTab:NewSkillSet(nil, "Guide")
		local bad = bp.ImportSkills(b.skillsTab, set, t)
		if #bad > 0 then table.insert(info.warnings, #bad .. " gems in the guide were not recognised: " .. table.concat(bad, ", ")) end
		b.skillsTab:SetActiveSkillSet(set.id)
		b.mainSocketGroup = 1
		b.configTab.input.resistancePenalty = penalty(b.characterLevel)
		b.configTab:BuildModList()
		info.name = t.name
		if own ~= "1" then guide = readGuide(t) end
	end
	if act and act ~= "" and act ~= "0" then trimToAct(act) end
	rebuild(); pickMain()
	return LH_info()
end

local SLOTS = { "Weapon 1", "Weapon 2", "Weapon 1 Swap", "Weapon 2 Swap", "Helmet", "Body Armour", "Gloves", "Boots", "Belt", "Amulet", "Ring 1", "Ring 2", "Flask 1", "Flask 2", "Charm 1", "Charm 2", "Charm 3" }

-- Tidy the game's copied text. Returns text, and whether the game says you can't use the item yet.
local function normalise(text)
	text = text:gsub("\r", "")
	local locked = false
	local out, skipRule = {}, false
	for line in (text .. "\n"):gmatch("(.-)\n") do
		if line:find("^Rune ID: ") then
			-- a site's ID code, not a stat
		elseif line:find("^You cannot use this item") then
			locked = true; skipRule = true -- this notice comes with its own divider line
		elseif skipRule and line:find("^%-%-%-%-") then
			skipRule = false
		else
			skipRule = false
			-- "(Max Level 14)" after a granted skill stops Path of Building reading the skill
			table.insert(out, (line:gsub("^(Grants Skill: .-) %(Max Level %d+%)", "%1")))
		end
	end
	return (table.concat(out, "\n"):gsub("%s+$", "")), locked
end

local function parse(text)
	local clean_, locked = normalise(text)
	local ok, item = pcall(function() return new("Item"):Item(clean_) end)
	if not ok or not item or not item.base then return nil end
	item:NormaliseQuality()
	item:BuildModList()
	return item, locked
end

-- Put one item on (empty text takes it off). Call LH_ready() after the last one.
function LH_wear(slot, text)
	local tab = B().itemsTab
	if text == "" then tab.slots[slot]:SetSelItemId(0); return "ok" end
	local item = parse(text)
	if not item then return "unreadable" end
	tab:AddItem(item, true)
	tab.slots[slot]:SetSelItemId(item.id)
	return "ok"
end
function LH_ready()
	B().itemsTab:PopulateSlots(); rebuild(); pickMain()
	return LH_info()
end
function LH_main(index)
	local b = B(); b.mainSocketGroup = tonumber(index); info.full = false; rebuild()
	pickMain(true)
	return LH_info()
end

local function gearList()
	local out, tab = {}, B().itemsTab
	for _, s in ipairs(SLOTS) do
		local it = tab.items[tab.slots[s] and tab.slots[s].selItemId or 0]
		if it then table.insert(out, { slot = s, name = clean(it.name) }) end
	end
	return out
end

local RES = { "Fire", "Cold", "Lightning", "Chaos" }
local function summary(o, dps)
	local t = { dps = dps, ehp = o.TotalEHP or 0, life = o.Life or 0, es = o.EnergyShield or 0, mana = o.Mana or 0,
		spirit = o.SpiritUnreserved or 0, move = (o.EffectiveMovementSpeedMod or 1) * 100, rarity = o.LootRarity or 0, spiritMax = o.Spirit or 0, have = {}, res = {}, attr = {} }
	for _, r in ipairs(RES) do t.res[r] = o[r .. "Resist"] or 0 end
	for _, a in ipairs({ "Str", "Dex", "Int" }) do t.have[a] = o[a] or 0; t.attr[a] = (o[a] or 0) - (o["Req" .. a] or 0) end
	return t
end

function LH_info()
	local b = B()
	local o, dps, hit, dot = calculator()()
	local notes = {}
	for _, w in ipairs(info.warnings) do table.insert(notes, w) end
	for _, w in ipairs(borrowed()) do table.insert(notes, w) end
	local _, perHit = single(o)
	return json.encode({
		perHit = perHit and not info.full and (hit or 0) == 0, name = info.name, class = b.spec.curAscendClassName ~= "None" and b.spec.curAscendClassName or b.spec.curClassName,
		level = b.characterLevel, now = summary(o, dps), hit = hit, dot = dot,
		full = info.full or false, main = b.mainSocketGroup, skills = skillList(), gear = gearList(), warnings = notes,
	})
end

-- The items in the loaded build, as text, for "this build is my own character".
function LH_export()
	local out, tab = {}, B().itemsTab
	for _, s in ipairs(SLOTS) do
		local it = tab.items[tab.slots[s] and tab.slots[s].selItemId or 0]
		if it then table.insert(out, { slot = s, text = it:BuildRaw() }) end
	end
	return json.encode(out)
end

local function slotsFor(item, placing)
	local out, tab = {}, B().itemsTab
	for _, s in ipairs(SLOTS) do
		local slot = tab.slots[s]
		if slot and not s:match("Swap") and tab:IsItemValidForSlot(item, s) then table.insert(out, s) end
	end
	-- When saving worn gear, an off-hand item still has a home even if a two-handed weapon is held now.
	if placing and #out == 0 and item.base.type and ({ Focus = 1, Sceptre = 1, Buckler = 1, Targe = 1, ["Crest Shield"] = 1, ["Tower Shield"] = 1 })[item.base.type] then out = { "Weapon 2" } end
	return out
end

local function pct(a, b) return a > 0 and (b / a - 1) * 100 or (b > 0 and 100 or 0) end
local function round(x) return math.floor(x + 0.5) end

-- One number to sort by: damage counts fully, survival at 40%, movement speed at 30%.
local function score(e) return e.dDps + 0.4 * e.dEhp + 0.3 * (e.dMove or 0) end

-- The rules, in one place. They are written out in plain words in the app's "How it decides" tab.
local function verdict(e)
	local d, h, sc = e.dDps, e.dEhp, score(e)
	if d < -1 and h < 1 and (e.dMove or 0) <= 0 then return "SKIP" end
	if d >= 2 and h < -10 then return "YOUR CALL", "More damage, but you become much easier to kill." end
	if h >= 10 and d < -3 and d >= -10 then return "YOUR CALL", "Much safer, but costs damage." end
	if d < -3 then return "SKIP" end
	if sc >= 3 then return "EQUIP" end
	if sc >= 0.75 then return "SLIGHTLY BETTER" end
	return "SKIP"
end

local function compare(now, base)
	local e = { now = now }
	e.dDps, e.dEhp, e.dMove = pct(base.dps, now.dps), pct(base.ehp, now.ehp), now.move - base.move
	e.call, e.why = verdict(e)
	return e
end

-- What changes, in words. "good" and "bad" are shown in green and red.
local function changes(e, base)
	local good, bad = {}, {}
	local function add(label, was, now, unit)
		local diff = round(now) - round(was)
		if diff ~= 0 then table.insert(diff > 0 and good or bad, ("%s %+d%s"):format(label, diff, unit or "")) end
	end
	add("life", base.life, e.now.life); add("energy shield", base.es, e.now.es); add("mana", base.mana, e.now.mana)
	for _, r in ipairs(RES) do add(r:lower() .. " res", base.res[r], e.now.res[r], "%") end
	add("movement speed", base.move, e.now.move, "%"); add("item rarity", base.rarity, e.now.rarity, "%")
	add("Spirit", base.spiritMax, e.now.spiritMax)
	for _, a in ipairs({ "Str", "Dex", "Int" }) do add(a, base.have[a], e.now.have[a]) end
	return good, bad
end

local function sameLines(a, b)
	local function key(it)
		local t = {}
		for _, l in ipairs(it.explicitModLines or {}) do table.insert(t, l.line) end
		table.sort(t); return table.concat(t, "|")
	end
	return key(a) == key(b)
end
local function isWorn(item, cur)
	if not cur or clean(cur.name) ~= clean(item.name) or cur.baseName ~= item.baseName then return false end
	return item.rarity == "RARE" or sameLines(item, cur) -- rare names are as good as unique
end

-- The same item with the runes (or amulet anoint) you have now, when it has none of its own.
local function withRunes(item, cur)
	if not cur or item.corrupted or item.mirrored then return end
	local add = {}
	if #(item.runeModLines or {}) == 0 and (item.base.socketLimit or 0) > 0 then
		for _, l in ipairs(cur.runeModLines or {}) do if not l.line:find("^Bonded") then table.insert(add, l.line) end end
	end
	if item.base.type == "Amulet" and #(item.enchantModLines or {}) == 0 then
		for _, l in ipairs(cur.enchantModLines or {}) do table.insert(add, l.line) end
	end
	if #add == 0 then return end
	return (parse(item:BuildRaw() .. "\n" .. table.concat(add, "\n")))
end

local guideFor, flask, charm
local function jewel(item, r)
	local b = B()
	local calc = calculator()
	local bo, bd = calc()
	local base, best = summary(bo, bd)
	for id, slot in pairs(b.itemsTab.sockets or {}) do
		if b.spec.allocNodes[id] and b.itemsTab:IsItemValidForSlot(item, slot.slotName) then
			local ok, o, d = pcall(calc, { repSlotName = slot.slotName, repItem = item })
			if ok then
				local e = compare(summary(o, d), base)
				if not best or score(e) > score(best) then best = e end
			end
		end
	end
	if not best then r.call = "CAN'T SCORE"; r.notes = { "This build has no jewel socket that fits it." }; return r end
	r.dDps, r.dEhp, r.now, r.base, r.slot = best.dDps, best.dEhp, best.now, base, ""
	r.replaces = "an empty jewel socket"
	r.good, r.bad = changes(best, base)
	r.call = score(best) >= 2 and "KEEP" or "SKIP"
	r.notes = { r.call == "KEEP" and "Worth a free jewel socket. I don't track the jewels you already use, so compare the two yourself." or "Adds almost nothing on this build." }
	return r
end

-- ---------- the guide's own gear ----------
local GUIDE_SLOT = { Weapon1 = "Weapon 1", Offhand1 = "Weapon 2", Weapon2 = "Weapon 1 Swap", Offhand2 = "Weapon 2 Swap", Helm1 = "Helmet", BodyArmour1 = "Body Armour", Gloves1 = "Gloves", Boots1 = "Boots", Belt1 = "Belt", Amulet1 = "Amulet", Ring1 = "Ring 1", Ring2 = "Ring 2" }
local function strip(t) return (tostring(t or ""):gsub("\r", ""):gsub("<[^<>{}]*>{", ""):gsub("[{}]", "")) end
readGuide = function(t)
	local out = {}
	for _, e in ipairs(type(t.inventory_slots) == "table" and t.inventory_slots or {}) do
		local slot = GUIDE_SLOT[e.inventory_id]
		if e.inventory_id == "Flask1" or e.inventory_id == "Charm1" then slot = (e.inventory_id == "Flask1" and "Flask " or "Charm ") .. ((tonumber(e.slot_x) or 0) + 1) end
		if slot then
			local g = { slot = slot, unique = type(e.unique_name) == "string" and e.unique_name or nil, lines = {}, from = type(e.level_interval) == "table" and tonumber(e.level_interval[1]) or 1 }
			for line in (strip(e.additional_text) .. "\n"):gmatch("(.-)\n") do
				local stat = line:match("^%s*%d+%.%s+(.+)$")
				if stat then table.insert(g.lines, stat) elseif not g.base and line:find("%S") then g.base = line:match("^%s*(.-)%s*$") end
			end
			table.insert(out, g)
		end
	end
	return out
end
readGuideXml = function()
	local out, tab = {}, B().itemsTab
	for _, s in ipairs(SLOTS) do
		local it = tab.items[tab.slots[s] and tab.slots[s].selItemId or 0]
		if it then
			local g = { slot = s, unique = (it.rarity == "UNIQUE" or it.rarity == "RELIC") and it.title or nil, base = it.baseName, lines = {}, from = 1, raw = it:BuildRaw() }
			for _, l in ipairs(it.explicitModLines or {}) do table.insert(g.lines, itemLib.formatModLine(l) and clean(itemLib.formatModLine(l)) or l.line) end
			table.insert(out, g)
		end
	end
	return out
end
function guideFor(slot)
	local first
	for _, g in ipairs(guide) do if g.slot == slot then
		if g.from <= B().characterLevel then return g end
		first = first or g
	end end
	return first
end
local function guideItem(g)
	if g.raw then return (parse(g.raw)) end
	if g.unique then
		for _, it in pairs(LH_MAIN.main.uniqueDB.list or {}) do
			if it.title == g.unique or (it.name or ""):find(g.unique .. ",", 1, true) == 1 then return (parse(it:BuildRaw())) end
		end
		return
	end
	if g.base and #g.lines > 0 then return (parse("Rarity: RARE\nGuide item\n" .. g.base .. "\n--------\n" .. table.concat(g.lines, "\n"))) end
end
-- "+5 to Level of all Chaos Spell Skills" and "+1 to Level..." are the same kind of stat
local function kind(line) return (line:lower():gsub("%([%d%.%-]+%)", "#"):gsub("[%+%-]?%d+%.?%d*", "#"):gsub("%smore%s", " increased "):gsub("maximum ", "")) end
local function num(line) return tonumber(line:gsub("%((%d+%.?%d*)%-%d+%.?%d*%)", "%1"):match("%d+%.?%d*") or "") end

function LH_guide()
	local out, tab = {}, B().itemsTab
	local calc = calculator()
	local bo, bd = calc()
	local base = summary(bo, bd)
	for _, s in ipairs(SLOTS) do
		local g = guideFor(s)
		if g then
			local cur = tab.items[tab.slots[s].selItemId]
			local e = { slot = s, wear = cur and clean(cur.name) or "(nothing saved)", guide = g.unique or g.base or "", from = g.from, unique = g.unique ~= nil, stats = {} }
			local mine = {}
			for _, list in ipairs({ cur and cur.implicitModLines, cur and cur.runeModLines, cur and cur.explicitModLines }) do
				for _, l in ipairs(list or {}) do local t = clean(itemLib.formatModLine(l) or l.line); mine[kind(t)] = (mine[kind(t)] or 0) + (num(t) or 0) end
			end
			for _, l in ipairs(g.lines) do table.insert(e.stats, { want = l, have = mine[kind(l)] or false, goal = num(l) }) end
			local it = not s:match("Swap") and not s:match("Flask") and not s:match("Charm") and guideItem(g)
			if it then
				local ok, o, d = pcall(calc, { repSlotName = s, repItem = it })
				if ok then local c = compare(summary(o, d), base); e.dDps, e.dEhp = c.dDps, c.dEhp end
			end
			table.insert(out, e)
		end
	end
	return json.encode(out)
end

-- ---------- flasks and charms ----------
local function flaskStats(it)
	local f, life = it.flaskData, it.base.subType == "Life"
	local total = life and f.lifeTotal or f.manaTotal
	return total or 0, math.max(1, math.floor((f.chargesMax or 0) / math.max(1, f.chargesUsed or 1))), f.duration or 0
end
function flask(item, r, locked)
	local tab, life = B().itemsTab, item.base.subType == "Life"
	r.slot = life and "Flask 1" or "Flask 2"
	local cur = tab.items[tab.slots[r.slot].selItemId]
	local what = life and "life" or "mana"
	local t, u, dur = flaskStats(item)
	r.good, r.bad = {}, {}
	if isWorn(item, cur) then r.call = "WEARING"; r.notes = { "This is the flask you use." }; return r end
	r.notes = { ("Restores %d %s over %.1fs, %d use%s when full."):format(round(t), what, dur, u, u == 1 and "" or "s") }
	if not cur then r.call = "YOUR CALL"; r.replaces = "nothing saved"; table.insert(r.notes, "I don't know your current flask yet. Click 'I equipped this' on the one you use."); return r end
	local t0, u0, d0 = flaskStats(cur)
	r.replaces = clean(cur.name)
	table.insert(r.notes, ("Yours restores %d over %.1fs, %d use%s."):format(round(t0), d0, u0, u0 == 1 and "" or "s"))
	local per, pool = pct(t0, t), pct(t0 * u0, t * u)
	if per >= 5 and pool >= -5 then r.call = "EQUIP" elseif per >= -5 and pool >= 5 then r.call = "EQUIP"
	elseif per >= 5 or pool >= 5 then r.call = "YOUR CALL"; table.insert(r.notes, per >= 5 and "Bigger sips, but fewer of them." or "More sips, but smaller.")
	else r.call = "SKIP" end
	local need = item.requirements and item.requirements.level or 0
	if r.call ~= "SKIP" and (locked or need > B().characterLevel) then r.call = "KEEP"; table.insert(r.notes, 1, ("For later: it needs level %d."):format(need)) end
	r.score = per / 2
	return r
end
function charm(item, r)
	local tab, wants, match = B().itemsTab, {}, false
	for i = 1, 3 do
		local g = guideFor("Charm " .. i)
		if g then
			local n = g.unique or g.base
			table.insert(wants, n); if r.name:find(n, 1, true) or item.baseName == n then match = true end
		end
		if not r.slot and isWorn(item, tab.items[tab.slots["Charm " .. i].selItemId]) then r.slot = "Charm " .. i end
	end
	if r.slot then r.call = "WEARING"; r.notes = { "You're using this charm." }; return r end
	r.notes = {}
	if match then r.call = "KEEP"; table.insert(r.notes, "The guide uses this charm.") else r.call = "YOUR CALL" end
	for _, l in ipairs(item.charmBuffLines or item.base.charm and item.base.charm.buff or {}) do table.insert(r.notes, "Effect: " .. clean(type(l) == "table" and l.line or l)) end
	table.insert(r.notes, "Charms protect you; they don't change damage, so there's no score." .. (#wants > 0 and " Guide's charms: " .. table.concat(wants, ", ") .. "." or ""))
	return r
end

local GEAR = { Wands = 1, Staves = 1, Sceptres = 1, Foci = 1, Shields = 1, Bucklers = 1, Quivers = 1, Helmets = 1, ["Body Armours"] = 1, Gloves = 1, Boots = 1, Belts = 1, Amulets = 1, Rings = 1, Jewels = 1, Charms = 1, ["Life Flasks"] = 1, ["Mana Flasks"] = 1,
	Bows = 1, Crossbows = 1, Spears = 1, Quarterstaves = 1, Talismans = 1, Traps = 1 }
local function isGearClass(c) return GEAR[c] or c:find("Swords") or c:find("Axes") or c:find("Maces") or c:find("Daggers") or c:find("Claws") or c:find("Flails") or c:find("Hammers") end

local RANK = { ["EQUIP"] = 5, ["SLIGHTLY BETTER"] = 4, ["YOUR CALL"] = 3, ["KEEP"] = 2, ["SKIP"] = 1 }

-- ---------- waystones ----------
-- Path of Building has no PoE2 map calculator, so this is a plain risk check against your own numbers.
-- Each entry: pattern, risk points, reason. Points can depend on you.
local function mapResists()
	local o, out = B().calcsTab.mainOutput, {}
	local now = B().configTab.input.resistancePenalty or -60
	for _, r in ipairs(RES) do
		local total = o[r .. "ResistTotal"] or o[r .. "Resist"] or 0
		if r ~= "Chaos" then total = total - 60 - now end -- maps use the full endgame penalty
		out[r] = math.min(total, o[r .. "ResistMax"] or 75)
	end
	return out
end
local function extraDamage(el)
	return function(res)
		local v = res[el]
		if v >= 75 then return 1, ("extra %s damage, but your %s resistance is capped"):format(el:lower(), el:lower()) end
		return (v < 40 or el == "Chaos" and v < 20) and 3 or 2, ("extra %s damage, and you'd have %d%% %s resistance"):format(el:lower(), round(v), el:lower())
	end
end
local DANGERS = {
	{ "damage as extra fire", extraDamage("Fire") }, { "damage as extra cold", extraDamage("Cold") },
	{ "damage as extra lightning", extraDamage("Lightning") }, { "damage as extra chaos", extraDamage("Chaos") },
	{ "penetrat", 2, "monsters ignore part of your resistances" },
	{ "maximum .-resistances", 2, "your resistance cap is lowered" },
	{ "critical hit chance", 2, "more critical hits, so sudden big damage" }, { "critical damage", 2, "critical hits hurt more" },
	{ "attack, cast and movement speed", 2, "faster monsters" }, { "movement speed", 1, "faster monsters" },
	{ "monster damage", 2, "monsters hit harder" }, { "additional projectile", 1, "more projectiles to dodge" },
	{ "elemental weakness", 2, "a curse lowers your resistances" }, { "vulnerability", 1, "a curse makes physical hits hurt more" },
	{ "temporal chains", 1, "a curse slows you" }, { "enfeeble", 1, "a curse lowers your damage" }, { "random hex", 1, "monsters curse you" },
	{ "less recovery", 2, "you heal more slowly" }, { "reduced flask charges", 1, "fewer flask uses" }, { "cannot regenerate", 2, "no regeneration" },
	{ "bleeding", 1, "bleeding" }, { "poison", 1, "poison" }, { "break armour", 1, "your armour gets broken" },
	{ "ignited ground", 1, "burning ground" }, { "burning ground", 1, "burning ground" }, { "chilled ground", 1, "ground that slows you" }, { "shocked ground", 1, "ground that makes you take more damage" }, { "mana siphon", 1, "ground that drains mana" },
	{ "stun buildup", 1, "you get stunned more" }, { "freeze buildup", 1, "you get frozen more" }, { "ailment application", 1, "burns, shocks and freezes hit harder" }, { "hits contribute", 1, "more burns, shocks or freezes" },
	{ "monster life", 1, "tougher monsters, slower map" }, { "energy shield", 1, "tougher monsters, slower map" }, { "monster .-resistance", 1, "monsters resist some damage" },
	{ "effect of curses", 1, "your curses work less well" }, { "hexproof", 1, "your curses don't work" },
	{ "armoured", 0, "" }, { "evasive", 0, "" }, { "threshold", 0, "" }, { "accuracy", 0, "" },
}
local REWARD = { "rarity", "pack size", "magic monsters", "rare monsters", "monster packs", "waystone", "quantity", "gold", "experience", "effectiveness" }

local function waystone(text, r)
	local clean_ = normalise(text)
	local tier = tonumber(clean_:match("Waystone Tier: (%d+)") or clean_:match("%(Tier (%d+)%)")) or 0
	if tier == 0 then r.call = "CAN'T READ"; r.notes = { "I can't find this waystone's tier." }; return r end
	local lvl, area, res = B().characterLevel, 64 + tier, mapResists() -- tier 1 is a level 65 area
	local risk, good, bad, unknown, mods, seen = 0, {}, {}, {}, 0, {}
	local revives = tonumber(clean_:match("Revives Available: (%d+)") or "")
	local advanced = clean_:find("\n{ ")
	local affix, seenItemLevel, header = false, false, true
	for line in (clean_ .. "\n"):gmatch("(.-)\n") do
		local plain = line:gsub("(%d)%([%d%.%-]+%)", "%1")
		local low = plain:lower()
		if line:find("^{") then affix = true; if line:find("Prefix") or line:find("Suffix") then mods = mods + 1 end
		elseif line:find("^%-%-%-%-") then affix = false; header = false
		elseif header then -- name lines
		elseif line:find("^Item Level:") then seenItemLevel = true
		elseif line:find("^[%w ]+: ") then -- a property line
			for _, w in ipairs(REWARD) do if low:find(w, 1, true) and not low:find("^waystone tier") then table.insert(good, (plain:gsub(" %(augmented%)", ""))); break end end
		elseif seenItemLevel and line ~= "" and not low:find("can be used in") and not low:find("^corrupted") and (affix or not advanced) then
			local hit
			for _, d in ipairs(DANGERS) do
				if low:find(d[1]) and not (d[1] == "movement speed" and low:find("attack, cast")) then
					local pts, why = d[2], d[3]
					if type(pts) == "function" then pts, why = pts(res) end
					hit = true
					if pts > 0 and not seen[why] then seen[why] = true; risk = risk + pts; table.insert(bad, { pts, why }) end
					break
				end
			end
			if not hit then
				for _, w in ipairs(REWARD) do if low:find(w, 1, true) then hit = true; table.insert(good, plain); break end end
			end
			if not hit then table.insert(unknown, plain) end
			if not advanced then mods = mods + 1 end
		end
	end
	local notes, gap = {}, area - lvl
	table.insert(notes, ("Opens one level %d map. You're level %d."):format(area, lvl))
	if gap >= 10 then risk = risk + 6 elseif gap >= 5 then risk = risk + 2 end
	if gap >= 5 then table.insert(notes, ("Monsters would be %d levels above you, so %s first."):format(gap, tier > 1 and "level up or use a lower tier" or "level up")) end
	local low = {}
	for _, e in ipairs({ "Fire", "Cold", "Lightning" }) do if res[e] < 50 then table.insert(low, ("%s %d%%"):format(e:lower(), round(res[e]))); risk = risk + (res[e] < 0 and 2 or 1) end end
	if #low > 0 then table.insert(notes, "Low resistance in maps: " .. table.concat(low, ", ") .. ". 75% is the usual target.") end
	table.sort(bad, function(a, b) return a[1] > b[1] end)
	r.bad = {}; for _, b in ipairs(bad) do table.insert(r.bad, b[2]) end
	r.good = good
	if revives and revives <= 1 and risk >= 3 then risk = risk + 2 end
	if revives then table.insert(notes, revives == 0 and "No revives: one death ends the map." or ("Revives: %d."):format(revives)) end
	r.call = risk <= 3 and "GOOD TO RUN" or risk <= 7 and "RISKY" or "NOT YET"
	if mods == 0 then table.insert(notes, "It has no modifiers: the easiest kind, with the least loot.") end
	r.unread, r.notes, r.score, r.risk, r.tier = unknown, notes, tier - risk, risk, tier
	return r
end

function LH_judge(text)
	local class = text:match("Item Class: ([^\r\n]+)") or ""
	local header = {}
	for line in (normalise(text) .. "\n"):gmatch("(.-)\n") do
		if line:find("^%-%-%-%-") then break end
		if not line:find("^Item Class:") and not line:find("^Rarity:") then table.insert(header, line) end
	end
	local shown = table.concat(header, ", ")
	if class == "Waystones" or shown:find("Waystone %(Tier") then
		local w = { name = shown, class = "Waystones", unread = {} }
		if text:find("\nUnidentified") then w.call = "IDENTIFY"; w.notes = { "Identify it before you use it, so you can see what it does to the map." }; return json.encode(w) end
		return json.encode(waystone(text, w))
	end
	if class:find("Tablet") then return json.encode({ call = "NOT GEAR", name = shown, notes = { "A tablet goes in the Map Device with a waystone and adds extra content to the map. It isn't scored." } }) end
	local item, locked = parse(text)
	if not item then
		if isGearClass(class) then
			return json.encode({ call = "CAN'T READ", name = shown, notes = { "Path of Building doesn't recognise this item, so I won't guess.", "It may be new in the latest patch. Judge this one yourself." } })
		end
		return json.encode({ call = "NOT GEAR", name = shown, notes = { class .. " aren't scored." } })
	end
	local r = { name = clean(item.name), class = class, unread = {} }
	if text:find("\nUnidentified") then r.call = "IDENTIFY"; r.notes = { "Identify it first, then copy it again." }; return json.encode(r) end
	for _, list in ipairs({ item.enchantModLines, item.runeModLines, item.implicitModLines, item.explicitModLines }) do
		for _, l in ipairs(list or {}) do if l.extra then table.insert(r.unread, clean(l.line)) end end
	end
	if item.type == "Jewel" then return json.encode(jewel(item, r)) end
	if item.type == "Flask" then return json.encode(flask(item, r, locked)) end
	if item.type == "Charm" or item.base.subType == "Charm" then return json.encode(charm(item, r)) end
	local b, tab = B(), B().itemsTab
	local slots = slotsFor(item)
	if #slots == 0 then
		local held = tab.items[tab.slots["Weapon 1"].selItemId]
		if #slotsFor(item, true) > 0 and held then r.call = "CAN'T SCORE"; r.notes = { "It can't be used together with " .. clean(held.name) .. ".", "It would only matter if you changed your main weapon too." }
		elseif isGearClass(class) then r.call = "SKIP"; r.notes = { "This type of weapon doesn't fit this build." }
		else r.call = "NOT GEAR"; r.notes = { class .. " aren't scored." } end
		return json.encode(r)
	end
	for _, s in ipairs(slots) do
		if isWorn(item, tab.items[tab.slots[s].selItemId]) then
			r.call = "WEARING"; r.slot = s; r.notes = { "This is what you have on. Its saved stats are up to date." }
			return json.encode(r)
		end
	end
	for _, s in ipairs(slots) do
		if s:match("^Weapon") and isWorn(item, tab.items[tab.slots[s .. " Swap"].selItemId]) then
			r.call = "WEARING"; r.slot = s .. " Swap"; r.notes = { "This is in your second weapon set." }
			return json.encode(r)
		end
	end
	local calc = calculator()
	local bo, bd = calc()
	local base = summary(bo, bd)
	local best
	for _, s in ipairs(slots) do
		local cur = tab.items[tab.slots[s].selItemId]
		local o, d = calc({ repSlotName = s, repItem = item })
		local e = compare(summary(o, d), base)
		e.slot, e.replaces = s, cur and clean(cur.name) or "an empty slot"
		local runed = withRunes(item, cur)
		if runed then
			local o2, d2 = calc({ repSlotName = s, repItem = runed })
			e.runed = compare(summary(o2, d2), base)
		end
		local function key(x) return RANK[x.call] * 1000 + score(x) end
		if not best or key(e) > key(best) then best = e end
	end
	r.notes, r.options = {}, {}
	for _, s in ipairs(slots) do local c = tab.items[tab.slots[s].selItemId]; table.insert(r.options, { slot = s, replaces = c and clean(c.title or c.name) or "empty slot" }) end
	for _, k in ipairs({ "call", "slot", "replaces", "dDps", "dEhp", "now" }) do r[k] = best[k] end
	r.base = base
	r.good, r.bad = changes(best, base)
	if best.why then table.insert(r.notes, best.why) end
	local why = base.dps <= 0 and best.now.dps <= 0 and borrowed(true)[1]
	if why then table.insert(r.notes, "Only survival was compared. " .. why)
	elseif base.dps <= 0 and best.now.dps <= 0 then table.insert(r.notes, "Your main skill shows no damage, so only survival was compared. Pick another main skill in the tracker.") end
	if r.call == "SKIP" then
		local d, h = best.dDps, best.dEhp
		table.insert(r.notes, d < -1 and h > 1 and "Why: the extra survival isn't worth the damage you'd lose." or d < -1 and "Why: you'd lose damage."
			or h < -1 and "Why: it doesn't raise damage, and you'd be easier to kill." or "Why: almost no difference from what you wear.")
	end
	if best.runed then
		r.rDps, r.rEhp = best.runed.dDps, best.runed.dEhp
		if RANK[best.runed.call] > RANK[r.call] then
			if r.call == "SKIP" then r.call = "KEEP"; r.notes = { "Better than yours once you put the same runes in it." } end
		end
	end
	local off = tab.items[tab.slots["Weapon 2"].selItemId]
	if r.slot == "Weapon 1" and item.base.tags and item.base.tags.twohand and off then
		table.insert(r.notes, "Two-handed: you'd also take off " .. clean(off.name) .. ". That is already counted.")
	end
	if r.call ~= "SKIP" then
		if best.now.spiritMax < base.spiritMax then
			table.insert(r.notes, "You lose Spirit. If a buff or minion turns off, switch back.")
			if r.call ~= "KEEP" then r.call = "YOUR CALL" end
		end
		for _, a in ipairs({ "Str", "Dex", "Int" }) do
			if best.now.have[a] < base.have[a] and best.now.attr[a] < 0 then
				table.insert(r.notes, ("You lose %s. Check nothing you wear turns red."):format(a)); break
			end
		end
	end
	local need = item.requirements and item.requirements.level or 0
	if r.call ~= "SKIP" and (locked or need > b.characterLevel) then
		r.call = "KEEP"
		table.insert(r.notes, 1, need > b.characterLevel and ("For later: it needs level %d and the tracker is set to %d."):format(need, b.characterLevel)
			or "For later: the game says you can't use it yet (level or attributes).")
	end
	local g = guideFor(r.slot)
	if g and g.unique and r.name:find(g.unique, 1, true) then table.insert(r.notes, "This is the item the guide uses here.") end
	r.score = score(best)
	local _, perHit = single(bo)
	r.perHit = perHit and not info.full
	return json.encode(r)
end

-- For "Update my gear": where a copied item is worn, and the level it proves you have.
function LH_place(text)
	local item = parse(text)
	if not item or item.type == "Jewel" then return json.encode({ slots = {}, name = item and clean(item.name) or "" }) end
	local tab, slots, worn = B().itemsTab, slotsFor(item, true), ""
	for _, s in ipairs(slots) do
		if isWorn(item, tab.items[tab.slots[s].selItemId]) then worn = s
		elseif s:match("^Weapon") and isWorn(item, tab.items[tab.slots[s .. " Swap"].selItemId]) then worn = s .. " Swap" end
	end
	return json.encode({ slots = slots, worn = worn, name = clean(item.name), level = item.requirements and item.requirements.level or 0 })
end

-- ---------- what to look for, and which runes ----------
-- Every modifier the game can roll on that kind of item, at the best tier your level can find,
-- added to what you wear now and measured.
local function describe(e, line, extra) local t = { line = line, dDps = e.dDps, dEhp = e.dEhp, dMove = e.dMove, score = score(e) }; for k, v in pairs(extra or {}) do t[k] = v end; return t end
local function top(rows, n) table.sort(rows, function(x, y) return x.score > y.score end); while #rows > n do table.remove(rows) end; return rows end

function LH_plan(s)
	local b, tab = B(), B().itemsTab
	local cur = tab.items[tab.slots[s] and tab.slots[s].selItemId or 0]
	if not cur then return json.encode({ slot = s, stats = {}, runes = {}, name = "" }) end
	local calc = calculator()
	local bo, bd = calc()
	local base, level = summary(bo, bd), b.characterLevel
	local raw = cur:BuildRaw()
	local function try(text)
		local it = parse(text); if not it then return end
		local ok, o, d = pcall(calc, { repSlotName = s, repItem = it })
		if ok then return compare(summary(o, d), base) end
	end
	-- stats
	local groups = {}
	for id, m in pairs(cur.affixes or {}) do
		if (m.type == "Prefix" or m.type == "Suffix") and (m.level or 0) <= level and cur:GetModSpawnWeight(m) > 0 then
			local key = m.type .. (m.group or id) .. kind(m[1] or "")
			if not groups[key] or m.level > groups[key].level then groups[key] = m end
		end
	end
	local stats = {}
	for _, m in pairs(groups) do
		local lines = {}
		for i = 1, #m do table.insert(lines, m[i]) end
		local e = try(raw .. "\n" .. table.concat(lines, "\n"))
		if e and score(e) >= 0.7 then table.insert(stats, describe(e, table.concat(lines, " and "), { where = m.type })) end
	end
	-- runes: compare against the same item with its sockets empty
	local runes, now, sockets = {}, {}, cur.itemSocketCount or 0
	for _, l in ipairs(cur.runeModLines or {}) do if not l.line:find("^Bonded") then table.insert(now, clean(l.line)) end end
	if (cur.base.socketLimit or 0) > 0 and not (cur.corrupted or cur.mirrored) then
		local bare = parse(raw)
		bare.runes, bare.sockets, bare.itemSocketCount, bare.runeModLines = {}, {}, 0, {}
		local bareRaw = bare:BuildRaw()
		local zero = try(bareRaw)
		if zero then
			for _, rune in ipairs(tab:GetValidRunesForItem(cur)) do
				if rune.name ~= "None" and rune.lines and #rune.lines > 0 and (rune.levelReq or rune.req or 0) <= level then
					local keep = {}
					for _, l in ipairs(rune.lines) do if not l:find("^Bonded") then table.insert(keep, l) end end
					local e = #keep > 0 and try(bareRaw .. "\n" .. table.concat(keep, "\n"))
					if e then
						local d = compare(e.now, zero.now)
						if score(d) >= 0.3 then table.insert(runes, describe(d, table.concat(keep, " and "), { name = rune.name, kind = rune.type })) end
					end
				end
			end
		end
	end
	return json.encode({ slot = s, name = clean(cur.name), stats = top(stats, 7), runes = top(runes, 6), runesNow = now, sockets = sockets, maxSockets = cur.base.socketLimit or 0 })
end
