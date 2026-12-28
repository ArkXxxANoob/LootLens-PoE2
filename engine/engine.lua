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

local bestRune = {} -- slot -> the best rune for that slot, filled in by the upgrade plan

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

-- What the socketed runes give, as the game shows it, without the "Bonded" lines (those need a special passive).
local function runeText(item)
	local out = {}
	for _, l in ipairs(item and item.runeModLines or {}) do
		if not l.line:find("^Bonded") then
			local t = l.displayValueScalar and itemLib.applyRange(l.line, 1, l.displayValueScalar) or l.line
			for part in (clean(t) .. "\n"):gmatch("(.-)\n") do if part ~= "" then table.insert(out, (part:gsub("^%s+", ""))) end end
		end
	end
	return out
end
-- Path of Building works out which runes are in an item from their stats. With some mixes it can't, and drops lines.
local function runesRead(item, text)
	local want, got = {}, runeText(item)
	for line in (text .. "\n"):gmatch("(.-)\n") do
		local l = line:match("^(.-) %(rune%)%s*$")
		if l and not l:find("^Bonded") then table.insert(want, l) end
	end
	if #want == 0 then return true end
	if #want ~= #got then return false end
	local function shape(l) return (l:gsub("%d+%.?%d*", "#")) end
	for _, w in ipairs(want) do
		local found
		for i, g in ipairs(got) do
			if shape(g) == shape(w) then
				local same, a, b = true, w:gmatch("%d+%.?%d*"), g:gmatch("%d+%.?%d*")
				for x in a do x = tonumber(x); local y = tonumber(b()); if math.abs(x - y) > math.max(1, x * 0.03) then same = false end end
				if same then found = i; break end
			end
		end
		if not found then return false end
		table.remove(got, found)
	end
	return true
end

local function parse(text)
	local clean_, locked = normalise(text)
	local function read(t)
		local ok, item = pcall(function() return new("Item"):Item(t) end)
		if not ok or not item or not item.base then return nil end
		item:NormaliseQuality()
		item:BuildModList()
		return item
	end
	local item = read(clean_)
	if item and not runesRead(item, clean_) then
		-- Count the lines exactly as the game printed them instead.
		local plain = {}
		for line in (clean_ .. "\n"):gmatch("(.-)\n") do
			if not line:find("^Bonded.*%(rune%)%s*$") then table.insert(plain, (line:gsub(" %(rune%)%s*$", " (enchant)"))) end
		end
		local again = read(table.concat(plain, "\n"))
		if again then again.unsureRunes = true; item = again end
	end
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
	for s in pairs(bestRune) do bestRune[s] = nil end
	return LH_info()
end
function LH_main(index)
	local b = B(); b.mainSocketGroup = tonumber(index); info.full = false; rebuild()
	pickMain(true)
	return LH_info()
end

local function freeSockets(it)
	local n = 0
	if it.unsureRunes or (#(it.runes or {}) == 0 and #(it.runeModLines or {}) > 0) then return 0 end
	for i = 1, it.itemSocketCount or 0 do if not it.runes[i] or it.runes[i] == "None" then n = n + 1 end end
	return n
end
local function gearList()
	local out, tab = {}, B().itemsTab
	for _, s in ipairs(SLOTS) do
		local it = tab.items[tab.slots[s] and tab.slots[s].selItemId or 0]
		if it then table.insert(out, { slot = s, name = clean(it.name), runes = table.concat(runeText(it), ", "), sockets = it.itemSocketCount or 0, free = freeSockets(it) }) end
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

-- The item with one socket filled (or refilled), worked out by Path of Building from the rune itself,
-- so effects like "increased effect of Socketed Augment Items" are included.
local function socketWith(cur, i, name)
	local it = parse(cur:BuildRaw())
	if not it then return end
	it.itemSocketCount = math.max(it.itemSocketCount or 0, i)
	for n = 1, it.itemSocketCount do
		it.sockets[n] = it.sockets[n] or { group = n - 1 }
		it.runes[n] = n == i and name or it.runes[n] or "None"
	end
	it:UpdateRunes()
	return (parse(it:BuildRaw()))
end

-- The same item with the runes (or amulet anoint) you have now, when it has none of its own.
local function withRunes(item, cur)
	if not cur or item.corrupted or item.mirrored then return end
	local add, room = {}, math.max(item.itemSocketCount or 0, item.base.socketLimit or 0)
	if #(item.runeModLines or {}) == 0 and room > 0 and not cur.unsureRunes and #(cur.runes or {}) > 0 and item.base.type ~= "Amulet" then
		-- The real runes, so each gives what it gives on this kind of item.
		local out, i = item, 0
		for _, n in ipairs(cur.runes) do
			local ok
			for _, v in ipairs(B().itemsTab:GetValidRunesForItem(item)) do if v.name == n and n ~= "None" then ok = true end end
			if ok and i < room then i = i + 1; out = socketWith(out, i, n) or out end
		end
		return i > 0 and out or nil
	end
	if #(item.runeModLines or {}) == 0 and room > 0 then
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
-- What each charm protects against, and how bad that is without one. These points are a judgement, not a calculation:
-- Path of Building has no number for being frozen or stunned. Resistance charms are measured on your character instead.
local CHARMS = {
	["Thawing Charm"] = { 9, "Freeze", "being frozen, when you can't move at all" }, ["Stone Charm"] = { 6, "Stun", "being stunned" },
	["Silver Charm"] = { 5, nil, "being slowed" }, ["Staunching Charm"] = { 5, "Bleed", "bleeding" }, ["Cleansing Charm"] = { 5, "Curse", "curses, which are common in maps" },
	["Grounding Charm"] = { 5, "Shock", "shock, which makes every hit bigger" }, ["Antidote Charm"] = { 4, "Poison", "poison" }, ["Dousing Charm"] = { 4, "Ignite", "burning" },
	["Golden Charm"] = { 1, nil, "nothing; it only adds loot" },
}
local ELEMENT = { ["Ruby Charm"] = "Fire", ["Sapphire Charm"] = "Cold", ["Topaz Charm"] = "Lightning", ["Amethyst Charm"] = "Chaos" }
local function wantedCharm(item)
	local wants, match = {}, false
	for i = 1, 3 do
		local g = guideFor("Charm " .. i)
		if g then
			local n = g.unique or g.base
			table.insert(wants, n); if clean(item.name):find(n, 1, true) or item.baseName == n then match = true end
		end
	end
	return match, wants
end
local function charmUse(item)
	local c = item.charmData or {}
	return math.max(1, math.floor((c.chargesMax or 0) / math.max(1, c.chargesUsed or 1))), c.duration or 0
end
-- Points, and the reason in words.
local function charmWorth(item, calc, base, slot)
	local uses, pts, why = charmUse(item), 2, nil
	local el, row = ELEMENT[item.baseName], CHARMS[item.baseName]
	if el then
		local ok, o = pcall(calc, { repSlotName = slot, repItem = item, toggleCharm = item })
		local up = ok and pct(base[el .. "MaximumHitTaken"] or 0, o[el .. "MaximumHitTaken"] or 0) or 0
		pts = math.min(9, up / 5)
		why = up < 1 and ("Your %s resistance is already capped, so it does nothing for you."):format(el:lower())
			or ("While it lasts you can take a %d%% bigger %s hit. Your %s resistance goes from %d%% to %d%%."):format(round(up), el:lower(), el:lower(), base[el .. "Resist"] or 0, o[el .. "Resist"] or 0)
	elseif row then
		pts, why = row[1], "It protects you from " .. row[3] .. "."
		if row[2] and ((base[row[2] .. "AvoidChance"] or 0) >= 100 or B().calcsTab.mainEnv.modDB:Flag(nil, row[2] .. "Immune")) then pts, why = 0, "You're already immune to that, so it does nothing for you." end
	end
	if pts > 1 then pts = pts + math.min(1, (uses - 1) * 0.5) end
	local match = wantedCharm(item)
	if match and pts > 0 then pts = pts + 4 end
	return pts, why, match
end
function charm(item, r)
	local tab, calc = B().itemsTab, calculator()
	local base = (calc())
	local limit = base.CharmLimit or 0
	r.notes, r.kind = {}, "charm"
	-- Lines like "Lasts 5 Seconds" are read below, not missed.
	local left = {}
	for _, l in ipairs(r.unread) do if not (l:find("^Used ") or l:find("^Lasts ") or l:find("^Consumes ") or l:find("^Currently ")) then table.insert(left, l) end end
	r.unread = left
	for i = 1, 3 do if not r.slot and isWorn(item, tab.items[tab.slots["Charm " .. i].selItemId]) then r.slot = "Charm " .. i end end
	local pts, why, match = charmWorth(item, calc, base, "Charm 1")
	local uses, dur = charmUse(item)
	for _, l in ipairs(item.charmBuffLines or item.base.charm and item.base.charm.buff or {}) do table.insert(r.notes, ("Effect: %s for %.1fs, %d use%s when full."):format(clean(type(l) == "table" and l.line or l), dur, uses, uses == 1 and "" or "s")) end
	if why then table.insert(r.notes, why) end
	if match then table.insert(r.notes, "The guide uses this charm.") end
	if r.slot then
		r.call = "WEARING"; table.insert(r.notes, 1, "You're using this charm.")
		if tonumber(r.slot:match("%d")) > limit then table.insert(r.notes, ("Your belt has %d charm slot%s, so I don't think this one is active. If that's old, copy your belt and charms again."):format(limit, limit == 1 and "" or "s")) end
		return r
	end
	if limit < 1 then r.call = "KEEP"; table.insert(r.notes, "The belt you have saved has no charm slot."); return r end
	local empty, same, worst
	r.options = {}
	for i = 1, math.min(3, limit) do
		local s = "Charm " .. i
		local cur = tab.items[tab.slots[s].selItemId]
		table.insert(r.options, { slot = s, replaces = cur and clean(cur.name) or "empty slot" })
		if not cur then empty = empty or s
		else
			local p = charmWorth(cur, calc, base, s)
			if cur.baseName == item.baseName then same = { slot = s, item = cur, pts = p } end
			if not worst or p < worst.pts then worst = { slot = s, item = cur, pts = p } end
		end
	end
	if same then
		-- Two of the same kind don't add up, so it can only replace that one.
		local u0, d0 = charmUse(same.item)
		r.slot, r.replaces = same.slot, clean(same.item.name)
		table.insert(r.notes, ("Yours lasts %.1fs with %d use%s."):format(d0, u0, u0 == 1 and "" or "s"))
		local a, b = uses * dur, u0 * d0
		if uses >= u0 and dur >= d0 and a > b * 1.03 then r.call = "EQUIP" elseif a > b * 1.03 then r.call = "YOUR CALL"; table.insert(r.notes, dur > d0 and "It lasts longer, but has fewer uses." or "More uses, but each is shorter.")
		else r.call = "SKIP"; table.insert(r.notes, "No better than the one you have, and two of the same kind don't add up.") end
	elseif empty then
		r.slot, r.replaces = empty, "an empty charm slot"
		r.call = pts > 0 and "EQUIP" or "SKIP"
	else
		r.slot, r.replaces = worst.slot, clean(worst.item.name)
		local gap = pts - worst.pts
		r.call = gap > 1 and "EQUIP" or gap >= -1 and pts > 0 and "YOUR CALL" or "SKIP"
		local _, w = charmWorth(worst.item, calc, base, worst.slot)
		table.insert(r.notes, ("Against your %s: %s"):format(clean(worst.item.name), w and w:sub(1, 1):lower() .. w:sub(2) or "I can't rate that one."))
	end
	if item.rarity == "UNIQUE" and r.call ~= "SKIP" and not match then r.call = "YOUR CALL" end
	r.score = pts / 2
	local need = item.requirements and item.requirements.level or 0
	if r.call ~= "SKIP" and need > B().characterLevel then r.call = "KEEP"; table.insert(r.notes, 1, ("For later: it needs level %d."):format(need)) end
	table.insert(r.notes, "Charm verdicts are a rule of thumb: they protect you for moments, so they aren't in the survival number.")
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

-- ---------- runes, soul cores, idols and anything else that goes in a socket ----------

local function fits(item, name)
	for _, v in ipairs(B().itemsTab:GetValidRunesForItem(item)) do if v.name == name then return v end end
end
local function plainLines(v)
	local out = {}
	for _, l in ipairs(v.lines or {}) do if not l:find("^Bonded") then table.insert(out, (l:gsub("\n", " "))) end end
	return out
end
local function gains(e)
	local out = {}
	if math.abs(e.dDps) >= 0.1 then table.insert(out, ("%+.1f%% damage"):format(e.dDps)) end
	if math.abs(e.dEhp) >= 0.1 then table.insert(out, ("%+.1f%% survival"):format(e.dEhp)) end
	return table.concat(out, ", ")
end
local function fill(r, e, base)
	r.dDps, r.dEhp, r.now, r.base, r.score = e.dDps, e.dEhp, e.now, base, score(e)
	r.good, r.bad = changes(e, base)
end

local function rune(name, r)
	local tab, level, kinds = B().itemsTab, B().characterLevel, data.itemMods.Runes[name]
	local need, corruptOk, where = 999, false, {}
	for k, m in pairs(kinds) do need = math.min(need, m.levelReq or 0); corruptOk = corruptOk or m.canSocketInCorruptedSanctified; table.insert(where, k) end
	table.sort(where)
	local calc = calculator()
	local base = summary(calc())
	local worn, rows, blocked, notes, unread = 0, {}, {}, {}, {}
	for _, s in ipairs(SLOTS) do
		local it = tab.items[tab.slots[s].selItemId]
		for _, n in ipairs(it and it.runes or {}) do if n == name then worn = worn + 1 end end
	end
	local limited
	for _, s in ipairs(SLOTS) do
		local cur = not s:match("Swap") and not s:match("Flask") and not s:match("Charm") and tab.items[tab.slots[s].selItemId]
		local v = cur and fits(cur, name)
		if v then
			local count, title = cur.itemSocketCount or 0, clean(cur.title or cur.name)
			local at = s:gsub("Weapon 1", "Main weapon"):gsub("Weapon 2", "Off hand")
			local function add(i, how, old)
				local it = socketWith(cur, i, name)
				local ok, o, d = pcall(calc, { repSlotName = s, repItem = it })
				if it and ok then
					local e = compare(summary(o, d), base)
					e.slot, e.at, e.how, e.old, e.title, e.lines = s, at, how, old, title, {}
					for _, l in ipairs(it.runeModLines or {}) do if l.extra and not l.bonded then unread[clean(l.line)] = true end end
					local bare = plainLines(v)
					e.lines = bare
					table.insert(rows, e)
				end
			end
			if v.limit and worn >= v.limit then limited = v.limit
			elseif cur.unsureRunes or (#(cur.runeModLines or {}) > 0 and #(cur.runes or {}) == 0) then table.insert(blocked, at .. " (I can't tell which runes are in it)")
			elseif count == 0 then
				if (cur.base.socketLimit or 0) > 0 and not cur.corrupted and not cur.mirrored then add(1, "new") end
			elseif (cur.corrupted or cur.mirrored) and not corruptOk then table.insert(blocked, at .. " (it's corrupted)")
			else
				local empty
				for i = 1, count do if not cur.runes[i] or cur.runes[i] == "None" then empty = empty or i end end
				if empty then add(empty, "empty")
				else
					local seen = {}
					for i = 1, count do
						local old = cur.runes[i]
						local was = fits(cur, old)
						if old ~= name and not seen[old] and not (was and was.isSocketBound) then seen[old] = true; add(i, "swap", old) end
					end
				end
			end
		end
	end
	-- An empty socket is free, so a small gain is worth it there. A swap destroys the old one, so it has to earn it.
	local function rate(e)
		local s = score(e)
		local good = changes(e, base)
		if e.how == "empty" then return (s >= 0.1 or s >= 0 and #good > 0) and 3 or 0 end
		if e.how == "swap" then return s >= 0.75 and 2 or 0 end
		return (s >= 0.3 or s >= 0 and #good > 0) and 1 or 0
	end
	table.sort(rows, function(a, b)
		local x, y = rate(a), rate(b)
		if (x > 1) ~= (y > 1) then return x > 1 end
		if x ~= y and (x == 0 or y == 0) then return x > y end
		return score(a) > score(b)
	end)
	r.kind, r.notes, r.unread = "rune", notes, {}
	for l in pairs(unread) do table.insert(r.unread, l) end
	table.sort(r.unread)
	local best = rows[1]
	if not best then
		r.call = "SKIP"
		if limited then r.notes = { ("You already use this one, and only %d can be worn."):format(limited) }
		elseif worn > 0 then r.call = "IN USE"; r.notes = { "It's already in every place it helps on what you wear." }
		elseif #blocked > 0 then r.call = "YOUR CALL"; r.notes = { "It could go in: " .. table.concat(blocked, ", ") .. "." }
		else r.notes = { "Nothing you wear can hold it. It fits: " .. table.concat(where, ", ") .. "." } end
		return r
	end
	fill(r, best, base)
	r.slot = best.slot
	local place = best.at .. " (" .. best.title .. ")"
	r.replaces = best.how == "empty" and "an empty socket in your " .. place or best.how == "swap" and best.old .. " in your " .. place or "your " .. place .. " as it is, with no socket"
	table.insert(notes, "There it gives: " .. table.concat(best.lines, ", ") .. ".")
	local rank = rate(best)
	if rank == 3 then r.call = "SOCKET IT"; table.insert(notes, "Put it in the empty socket on your " .. best.at:lower() .. ".")
	elseif rank == 2 then r.call = "SWAP IN"; table.insert(notes, "Swapping destroys the " .. best.old .. " that's in there now.")
	elseif rank == 1 then r.call = "KEEP"; table.insert(notes, "Your " .. best.at:lower() .. " needs a socket added first.")
	elseif #r.unread > 0 then r.call = "YOUR CALL"; table.insert(notes, "Its effect can't be measured, so read it and decide yourself.")
	else r.call = "SKIP"; table.insert(notes, best.how == "swap" and "What you have in there now is as good or better." or "Almost no difference for this build.") end
	if need > level and r.call ~= "SKIP" then r.call = "KEEP"; table.insert(notes, 1, ("For later: it needs level %d."):format(need)) end
	for i = 2, math.min(#rows, 4) do
		local e = rows[i]
		local g = gains(e)
		table.insert(notes, ("Or %s%s: %s"):format(e.at:lower(), e.how == "swap" and ", replacing " .. e.old or e.how == "new" and ", once it has a socket" or "", g ~= "" and g or "almost no change"))
	end
	local top1 = bestRune[best.slot]
	if top1 and top1.name ~= name then table.insert(notes, ("Best I know of for that slot: %s (%s)."):format(top1.name, gains(top1))) end
	if #blocked > 0 then table.insert(notes, "Not checked: " .. table.concat(blocked, ", ") .. ".") end
	return r
end

-- ---------- gems ----------
-- The tracker knows the guide's gems (or yours, if you imported your character), not which gems are in your bag.
local function gemNamed(name)
	for id, g in pairs(data.gems) do if g.name == name and g.grantedEffect and not g.grantedEffect.hidden then return g, id end end
end
local function instance(id, level, quality)
	return { gemId = id, level = level or 1, quality = quality or 0, enabled = true, enableGlobal1 = true, enableGlobal2 = true, count = 1, statSet = {}, statSetCalcs = {}, skillPart = 1 }
end
local function effect(gem) return gem.gemData and gem.gemData.grantedEffect or gem.grantedEffect end
local function groupName(g) for _, gem in ipairs(g.gemList) do local e = effect(gem); if e and not e.support then return gem.gemData and gem.gemData.name or e.name end end return "?" end
-- Your numbers with another list of gems in one group. The group is put back afterwards.
local function withGems(g, gems)
	local tab, keep = B().skillsTab, g.gemList
	g.gemList = gems; tab:ProcessSocketGroup(g)
	local ok, o, d = pcall(function() return calculator()() end)
	g.gemList = keep; tab:ProcessSocketGroup(g)
	return ok and summary(o, d) or nil
end
local function swapped(list, i, gem) local out = {}; for n, x in ipairs(list) do if n ~= i then table.insert(out, x) elseif gem then table.insert(out, gem) end end; if i > #list and gem then table.insert(out, gem) end; return out end
local function supports(e, g)
	for _, s in ipairs(g.displaySkillList or {}) do if calcLib.canGrantedEffectSupportActiveSkill(e, s) then return true end end
	return false
end
local function sameFamily(a, b)
	if a.gemFamily and a.gemFamily ~= "" and a.gemFamily == b.gemFamily then return true end
	return a.name == b.name
end
local function skillGroups() return B().skillsTab.socketGroupList, B().skillsTab.socketGroupList[B().mainSocketGroup] end

local function supportGem(gd, id, r)
	local groups, main = skillGroups()
	local base = summary(calculator()())
	r.kind, r.notes = "gem", {}
	local e, best, inUse, fitsAny = gd.grantedEffect, nil, nil, {}
	for _, g in ipairs(groups) do
		local at, same
		for i, gem in ipairs(g.gemList) do
			if gem.gemData and gem.gemData.name == gd.name then at = i elseif gem.gemData and effect(gem).support and sameFamily(gem.gemData, gd) then same = i end
		end
		if at then
			local without = withGems(g, swapped(g.gemList, at))
			if without then
				local u = compare(base, without); u.group = groupName(g)
				if not inUse or score(u) > score(inUse) then inUse = u; inUse.without = without end
			end
		elseif supports(e, g) then
			table.insert(fitsAny, groupName(g))
			local function try(i, how, old)
				local now = withGems(g, swapped(g.gemList, i, instance(id)))
				if now then
					local c = compare(now, base); c.group, c.how, c.old = groupName(g), how, old
					if how == "extra" then if not g.extra or score(c) > score(g.extra) then g.extra = c end
					elseif not best or score(c) > score(best) then best = c end
				end
			end
			if same then try(same, "swap", g.gemList[same].gemData.name)
			else
				try(#g.gemList + 1, "extra")
				if g == main then for i, gem in ipairs(g.gemList) do local ge = effect(gem); if ge and ge.support then try(i, "swap", gem.gemData.name) end end end
			end
		end
	end
	local extra
	for _, g in ipairs(groups) do if g.extra then if not extra or score(g.extra) > score(extra) then extra = g.extra end; g.extra = nil end end
	if inUse then
		r.call = "IN USE"; r.replaces = inUse.group .. " without it"
		fill(r, inUse, inUse.without)
		table.insert(r.notes, "Your build uses it with " .. inUse.group .. ". The numbers show what it adds there.")
		if score(inUse) < 0.3 then table.insert(r.notes, "Its effect isn't in the damage of your main skill, or can't be measured.") end
		if extra and score(extra) >= 3 then table.insert(r.notes, ("Another copy on %s, if it has a spare support socket: %s."):format(extra.group, gains(extra))) end
		return r
	end
	if not best and not extra then
		r.call = "SKIP"; r.notes = { "It doesn't work with any skill in this build." }; return r
	end
	local e1 = best and score(best) >= 0.75 and best or extra or best
	fill(r, e1, base)
	if e1.how == "swap" then r.replaces = e1.old .. " on " .. e1.group else r.replaces = e1.group .. " as it is" end
	local sc = score(e1)
	if e1.how == "swap" and sc >= 0.75 then r.call = sc >= 3 and "USE IT" or "SLIGHTLY BETTER"; table.insert(r.notes, ("Put it on %s instead of %s."):format(e1.group, e1.old))
		if extra and extra ~= e1 and score(extra) > sc then table.insert(r.notes, ("With a spare support socket it adds more: %s."):format(gains(extra))) end
	elseif sc >= 1 then r.call = "KEEP"; table.insert(r.notes, ("Good for %s if you have a spare support socket. Every support the build already uses there is better."):format(e1.group))
	else r.call = "SKIP"; table.insert(r.notes, "It works with " .. table.concat(fitsAny, ", ") .. ", but adds almost nothing I can measure.") end
	if best and e1 ~= best and score(best) < 0 then table.insert(r.notes, ("On %s it would replace %s: %s."):format(best.group, best.old, gains(best) ~= "" and gains(best) or "no change")) end
	return r
end

local function levelNeed(e, n) return e.levels[n] and e.levels[n].levelRequirement or 0 end
-- Where the build has this skill: its group and gem.
local function find(name)
	for _, g in ipairs((skillGroups())) do for _, gem in ipairs(g.source and {} or g.gemList) do if gem.gemData and gem.gemData.name == name then return g, gem end end end
end
local function atLevel(g, gem, n, q)
	local keep, kq = gem.level, gem.quality
	gem.level, gem.quality = n, q or kq
	local now = withGems(g, g.gemList)
	gem.level, gem.quality = keep, kq
	B().skillsTab:ProcessSocketGroup(g)
	return now
end
local function isSpirit(gd) return gd.tags and gd.tags.persistent and true or false end

local function skillGem(gd, id, r, level, quality)
	r.kind, r.notes = "gem", {}
	local e, char = gd.grantedEffect, B().characterLevel
	local g, gem = find(gd.name)
	local need = levelNeed(e, level)
	if g then
		local has = gem.level or 1
		local now, base = atLevel(g, gem, level, quality), atLevel(g, gem, has, 0)
		local c = compare(now, base)
		fill(r, c, base)
		r.replaces = ("level %d %s, the usual level for you"):format(has, gd.name)
		r.call = level > has and "USE IT" or level == has and "USE IT" or "SKIP"
		table.insert(r.notes, "Your build uses this skill." .. (quality > 0 and (" Its %d%% quality is counted."):format(quality) or ""))
		if level == has then table.insert(r.notes, "That's the level the tracker already counts for you, so use it if yours is lower.") end
		if level < has then table.insert(r.notes, ("At your level you can use level %d. Keep this one only if yours is lower than %d."):format(has, level)) end
		if math.abs(c.dDps) < 0.1 and math.abs(c.dEhp) < 0.1 and level ~= has then table.insert(r.notes, "Its level doesn't change the damage of your main skill.") end
	else
		local tab, b = B().skillsTab, B()
		local groups, main = skillGroups()
		local base = summary(calculator()())
		local function tryGroup(gems, asMain)
			local ng = { label = "", enabled = true, mainActiveSkill = 1, gemList = gems }
			local keep, full = b.mainSocketGroup, info.full
			tab:ProcessSocketGroup(ng); table.insert(groups, ng)
			if asMain then b.mainSocketGroup = #groups; info.full = false end
			local ok, o, d, hit = pcall(function() rebuild(); if asMain then pickMain(true) end; return calculator()() end)
			local s, per = ok and summary(o, d), nil
			if ok and asMain then local _, p = single(o); per = p and (hit or 0) == 0 end
			-- Some skills bring extra groups along, so take this one out by name, not by place.
			for i = #groups, 1, -1 do if groups[i] == ng then table.remove(groups, i) end end
			b.mainSocketGroup, info.full = keep, full; rebuild()
			return s, per
		end
		local now = tryGroup({ instance(id, level, quality) })
		local c = now and compare(now, base)
		if c then fill(r, c, base); r.replaces = "your build without it" end
		if isSpirit(gd) then
			local cost = c and base.spirit - now.spirit or 0
			if c and score(c) >= 2 then r.call = now.spirit < 0 and "YOUR CALL" or "USE IT" else r.call = "SKIP" end
			if cost > 0 then table.insert(r.notes, ("It reserves %d Spirit. You have %d free."):format(round(cost), round(base.spirit))) end
			if now and now.spirit < 0 then table.insert(r.notes, "You'd have to turn something else off for it.") end
			table.insert(r.notes, "The guide doesn't use it.")
		else
			local list = { instance(id, level, quality) }
			for _, x in ipairs(main and main.gemList or {}) do local ge = effect(x); if ge and ge.support then table.insert(list, x) end end
			local alone, per = tryGroup(list, true)
			r.call = c and score(c) >= 3 and "YOUR CALL" or "SKIP"
			table.insert(r.notes, "The guide doesn't use this skill.")
			if alone and alone.dps > 1 then
				table.insert(r.notes, ("As your main skill, with the same supports and passives: about %d %s, against %d now."):format(round(alone.dps), per and "per hit" or "DPS", round(base.dps)))
				if not per and base.dps > 0 and alone.dps > base.dps * 1.2 then r.call = "YOUR CALL"; table.insert(r.notes, "That's higher, but the guide's tree is made for its own skill, so test it before you change.") end
			else table.insert(r.notes, "It shows no damage with your weapon and gear.") end
		end
	end
	if need > char and r.call ~= "SKIP" then r.call = "KEEP"; table.insert(r.notes, 1, ("For later: level %d needs character level %d."):format(level, need)) end
	return r
end

local function uncut(what, level, r)
	r.kind, r.notes = "gem", {}
	local groups, main = skillGroups()
	local char = B().characterLevel
	if what == "Support" then
		local base, rows, uses = summary(calculator()()), {}, {}
		-- The build's own supports: all of the main skill's, and for other skills those that need a gem of this level.
		for _, g in ipairs(groups) do
			local list = {}
			for _, gem in ipairs(g.gemList) do
				local e, t = effect(gem), gem.gemData and gem.gemData.Tier or 1
				if e and e.support and gem.gemData and not e.isLineage and (t == level or g == main and t < level) then table.insert(list, gem.gemData.name) end
			end
			if #list > 0 then table.insert(uses, g == main and 1 or #uses + 1, groupName(g) .. ": " .. table.concat(list, ", ")) end
		end
		for id, gd in pairs(data.gems) do
			local e = gd.grantedEffect
			if e and e.support and not e.isLineage and not e.hidden and (gd.Tier or 1) >= 1 and (gd.Tier or 1) <= level and main and supports(e, main) then
				local clash
				for _, gem in ipairs(main.gemList) do if gem.gemData and sameFamily(gem.gemData, gd) then clash = true end end
				if not clash then
					local now = withGems(main, swapped(main.gemList, #main.gemList + 1, instance(id)))
					if now then local c = compare(now, base); c.name, c.id = gd.name, id; if score(c) >= 0.75 then table.insert(rows, c) end end
				end
			end
		end
		table.sort(rows, function(a, b) return score(a) > score(b) end)
		if #uses > 0 then table.insert(r.notes, "First, any of these you're missing. The build uses them:") end
		for i = 1, math.min(5, #uses) do table.insert(r.notes, "   " .. uses[i]) end
		if rows[1] then
			fill(r, rows[1], base); r.replaces = groupName(main) .. " as it is"
			r.call = "USE IT"
			table.insert(r.notes, ("If you have them all and a spare support socket, the numbers above are for %s on %s."):format(rows[1].name, groupName(main)))
			for i = 2, math.min(4, #rows) do table.insert(r.notes, ("Next best: %s, %s"):format(rows[i].name, gains(rows[i]))) end
		else r.call = #uses > 0 and "USE IT" or "SKIP"; if #uses == 0 then table.insert(r.notes, "No support at this level adds anything I can measure to " .. (main and groupName(main) or "your main skill") .. ".") end end
		return r
	end
	local spirit, made, better, close_, mg, mgem = what == "Spirit", {}, {}, false, nil, nil
	for _, g in ipairs(groups) do
		for _, gem in ipairs(g.source and {} or g.gemList) do -- a skill that comes with an item isn't made from a gem
			local e, gd = effect(gem), gem.gemData
			if gd and e and not e.support and isSpirit(gd) == spirit then
				if (gd.Tier or 1) <= level then
					table.insert(made, gd.name)
					if g == main then mg, mgem = g, gem end
					if level >= (gem.level or 1) then table.insert(better, gd.name) elseif level >= gem.level - 3 then close_ = true end
				end
			end
		end
	end
	if #made == 0 then r.call = "SKIP"; r.notes = { "None of the build's " .. (spirit and "Spirit " or "") .. "skills can be made from it." }; return r end
	table.insert(r.notes, "It can make or raise these skills in your build: " .. table.concat(made, ", ") .. ".")
	r.call = #better > 0 and "USE IT" or close_ and "YOUR CALL" or "SKIP"
	if mg then
		local has, n = mgem.level or 1, math.min(level, #mgem.gemData.grantedEffect.levels)
		if n ~= has then
			local base = atLevel(mg, mgem, has)
			fill(r, compare(atLevel(mg, mgem, n), base), base)
			r.replaces = ("level %d %s, the usual level for you"):format(has, mgem.gemData.name)
		end
		local one, two = atLevel(mg, mgem, math.max(1, n - 1)), atLevel(mg, mgem, n)
		if n > 1 then table.insert(r.notes, ("Each level of %s is about %+.0f%% damage."):format(mgem.gemData.name, pct(one.dps, two.dps))) end
		local need = levelNeed(mgem.gemData.grantedEffect, n)
		if need > char then r.call = "KEEP"; table.insert(r.notes, 1, ("For later: level %d needs character level %d."):format(n, need)) end
	end
	if #better == 0 then table.insert(r.notes, ("At your level your gems can be higher than %d. Use it only on a skill that's still below that."):format(level)) end
	return r
end

local function gem(text, shown, class, r)
	local what = shown:match("Uncut (%a+) Gem") or class:match("Uncut (%a+) Gem")
	local level = tonumber(shown:match("%(Level (%d+)%)") or text:match("\nLevel: (%d+)") or text:match("[Ll]evel (%d+)") or "") or 1
	if what then r.name = ("Uncut %s Gem, level %d"):format(what, level); return uncut(what, level, r) end
	local gd, id
	for part in (shown .. ", "):gmatch("(.-), ") do if not gd then gd, id = gemNamed(part) end end
	if not gd then gd, id = gemNamed(shown) end
	if not gd then r.call = "CAN'T READ"; r.notes = { "Path of Building doesn't know this gem, so I won't guess." }; return r end
	if gd.grantedEffect.support then return supportGem(gd, id, r) end
	return skillGem(gd, id, r, math.max(1, math.min(level, #gd.grantedEffect.levels)), tonumber(text:match("\nQuality: %+(%d+)%%") or "") or 0)
end

-- ---------- tablets, relics and everything else ----------
-- The stat lines of an item that isn't worn: no headings, numbers without their possible range.
local function statLines(text)
	local out, header = {}, true
	for line in (normalise(text) .. "\n"):gmatch("(.-)\n") do
		if line:find("^%-%-%-%-") then header = false
		elseif not header and line ~= "" and not line:find("^{") and not line:find("^%u[%w ]+: ") and not line:find("^%(") and not line:find("^Corrupted") and not line:find("^Note:") then
			table.insert(out, (line:gsub("(%d)%([%d%.%-]+%)", "%1"):gsub(" %(%l+%)$", ""):gsub(" — Unscalable Value$", "")))
		end
	end
	return out
end
local HELP = { "^place ", "^right click", "^can be used", "^shift click", "^this is a", "^use this", "^use at", "^take this" }
local function isHelp(l) for _, p in ipairs(HELP) do if l:lower():find(p) then return true end end end

local function tablet(text, r)
	r.kind, r.notes, r.good = "tablet", {}, {}
	local uses, loot = nil, 0
	for _, l in ipairs(statLines(text)) do
		local low = l:lower()
		uses = uses or tonumber(low:match("(%d+) uses? remaining"))
		if low:find("uses? remaining") or isHelp(l) then -- not an effect
		elseif low:find("^adds ") or low:find("^empowers ") then table.insert(r.notes, 1, l .. ".")
		else table.insert(r.good, l); loot = loot + 1 end
	end
	r.call = loot > 0 and "USE IT" or "YOUR CALL"
	table.insert(r.notes, loot > 0 and "All of that is extra content or loot in your maps." or "It has no extra modifiers yet. Adding some first gets more from each use.")
	if uses then table.insert(r.notes, uses == 1 and "Good for 1 more map." or ("Good for %d maps."):format(uses)) end
	table.insert(r.notes, "It goes in the Map Device with a waystone. It doesn't change your character's damage or survival.")
	return r
end

-- Trial of the Sekhemas. You fail when Honour runs out, so resistance to losing it comes first, up to its 75% cap.
local RELIC = {
	{ "maximum honour resistance", 2, "only helps once you have 75% Honour Resistance" },
	{ "honour resistance", 5, "the best relic stat, until you reach 75% in total" },
	{ "maximum honour", 4, "more Honour to lose before you fail" },
	{ "honour", 2, "gives Honour back" },
	{ "deal .*reduced damage", 3, "you lose less Honour" }, { "maximum life", 2 }, { "maximum energy shield", 2 }, { "defences", 2 },
	{ "take .*increased damage", 2, "faster rooms" }, { "movement speed", 2, "easier to dodge" }, { "avoid gaining an affliction", 2, "fewer penalties" },
	{ "sacred water", 1 }, { "merchant", 1 }, { "key", 1 }, { "boon", 1 }, { "revealed", 1 }, { "relics", 1 },
}
local function relic(text, r)
	r.kind, r.notes, r.good = "relic", {}, {}
	local pts, odd = 0, false
	for _, l in ipairs(statLines(text)) do
		if not isHelp(l) and not l:find("destroyed when") then
			local low, hit = l:lower(), false
			for _, k in ipairs(RELIC) do
				if low:find(k[1]) then hit = true; pts = pts + k[2]; table.insert(r.good, l); if k[3] then table.insert(r.notes, l .. ": " .. k[3] .. ".") end; break end
			end
			if not hit then odd = true; table.insert(r.good, l) end
		end
	end
	r.call = text:find("Rarity: Unique") and "YOUR CALL" or pts >= 4 and "KEEP" or (pts >= 2 or odd) and "YOUR CALL" or "SKIP"
	table.insert(r.notes, "Relics only work inside the Trial of the Sekhemas. They don't change your build anywhere else. This is a rule of thumb, not a calculation.")
	return r
end

local function anything(text, class, r)
	r.call, r.kind, r.notes = "NOT GEAR", "other", {}
	for _, l in ipairs(statLines(text)) do if #r.notes < 4 and not isHelp(l) then table.insert(r.notes, l) end end
	if #r.notes == 0 then for _, l in ipairs(statLines(text)) do if #r.notes < 2 then table.insert(r.notes, l) end end end
	table.insert(r.notes, "It adds nothing to your build by itself, so there's no score.")
	return r
end

local function wornNotes(item)
	local n, runes, free = { "This is what you have on. Its saved stats are up to date." }, runeText(item), freeSockets(item)
	if #runes > 0 then table.insert(n, "From its runes, and counted: " .. table.concat(runes, ", ") .. ".") end
	if free > 0 then table.insert(n, free == 1 and "It has 1 empty socket." or ("It has %d empty sockets."):format(free)) end
	return n
end

local function judge(text)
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
	local q = { name = shown, class = class, unread = {} }
	local raw = normalise(text)
	for _, h in ipairs(header) do if data.itemMods.Runes[h] and not isGearClass(class) then q.name = h; return json.encode(rune(h, q)) end end
	if class:find("Gem") or text:find("Rarity: Gem") or shown:find("^Uncut %a+ Gem") then return json.encode(gem(raw, shown, class, q)) end
	if class:find("Tablet") or class:find("Relic") then
		if text:find("\nUnidentified") then q.call = "IDENTIFY"; q.notes = { "Identify it first, then copy it again." }; return json.encode(q) end
		return json.encode(class:find("Relic") and relic(text, q) or tablet(text, q))
	end
	if class == "Augment" or class == "Socketable" or class:find("Runes?$") or class:find("Soul Core") or class:find("Idol") then
		anything(text, class, q); q.call = "CAN'T READ"
		q.notes[#q.notes] = "Path of Building doesn't know this one yet, so I can't measure it."
		return json.encode(q)
	end
	local item, locked = parse(text)
	if not item then
		if isGearClass(class) then
			return json.encode({ call = "CAN'T READ", name = shown, notes = { "Path of Building doesn't recognise this item, so I won't guess.", "It may be new in the latest patch. Judge this one yourself." } })
		end
		return json.encode(anything(text, class, q))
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
		else anything(text, class, r) end
		return json.encode(r)
	end
	for _, s in ipairs(slots) do
		if isWorn(item, tab.items[tab.slots[s].selItemId]) then
			r.call = "WEARING"; r.slot = s; r.notes = wornNotes(item)
			return json.encode(r)
		end
	end
	for _, s in ipairs(slots) do
		if s:match("^Weapon") and isWorn(item, tab.items[tab.slots[s .. " Swap"].selItemId]) then
			r.call = "WEARING"; r.slot = s .. " Swap"; r.notes = wornNotes(item); r.notes[1] = "This is in your second weapon set."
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

-- Every copy gets an answer, even if something goes wrong on the way.
function LH_judge(text)
	local ok, out = pcall(judge, text)
	if ok then return out end
	pcall(rebuild)
	return json.encode({ call = "CAN'T READ", name = text:match("Rarity: [^\n]*\n([^\r\n]*)") or "This item", unread = {}, notes = { "Something went wrong while I worked this one out, so I won't guess.", "Details: " .. clean(out):gsub("^.-:%d+: ", ""):sub(1, 140) } })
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
		local it = type(text) == "string" and parse(text) or text; if type(it) ~= "table" then return end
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
	local runes, now, sockets = {}, runeText(cur), cur.itemSocketCount or 0
	local room = math.max(sockets, cur.base.socketLimit or 0)
	if room > 0 and not (cur.corrupted or cur.mirrored) then
		local bare = parse(raw)
		bare.runes = {}
		for i = 1, bare.itemSocketCount or 0 do bare.runes[i] = "None" end
		bare:UpdateRunes()
		bare = parse(bare:BuildRaw())
		local zero = bare and try(bare)
		if zero then
			for _, v in ipairs(tab:GetValidRunesForItem(cur)) do
				if v.name ~= "None" and v.lines and #v.lines > 0 and not v.isSocketBound and (v.levelReq or v.req or 0) <= level then
					local e = try(socketWith(bare, 1, v.name))
					if e then
						local d = compare(e.now, zero.now)
						if score(d) >= 0.3 then table.insert(runes, describe(d, table.concat(plainLines(v), " and "), { name = v.name, kind = v.type })) end
					end
				end
			end
		end
	end
	top(runes, 6); bestRune[s] = runes[1]
	return json.encode({ slot = s, name = clean(cur.name), stats = top(stats, 7), runes = runes, runesNow = now, sockets = sockets, maxSockets = room })
end
