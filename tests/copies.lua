-- Everything you can copy that isn't worn: every rune, soul core and idol, every gem, every charm, plus tablets, relics and odd items.
-- Each must get an answer with a reason, none may fail, and none may change the build's own numbers.
local P=print LH_DIR=assert(os.getenv("TRACKER_ENGINE"), "set TRACKER_ENGINE to the engine folder, with a trailing slash") dofile(LH_DIR.."engine.lua") LH_boot() local json=require("dkjson")
local function id(n) for _,g in pairs(data.gems) do if g.name==n then return g.gameId end end error(n) end
local BUILDS={ {asc="Witch1",main="Essence Drain",sup={"Swift Affliction I"},weapon={"Wands","Withered Wand"}}, {asc="Warrior1",main="Rolling Slam",sup={"Heft"},weapon={"Two Hand Maces","Temple Maul"}} }
local function it(c,b,m,s) return "Item Class: "..c.."\nRarity: Rare\nTest Item\n"..b.."\n--------\n"..(s and "Sockets: "..s.." \n--------\n" or "").."Item Level: 60\n--------\n"..m end
local tot,calls,bad=0,{},{}
local function go(t,name) tot=tot+1 local v=json.decode(LH_judge(t)) calls[v.call]=(calls[v.call] or 0)+1 local n=table.concat(v.notes or {}," ")
	if n=="" or n:find("Something went wrong") or n:find("%f[%w]nil%f[%W]") or n:find("%f[%w]nan%f[%W]") or n:find("inf[%s%%]") then bad[#bad+1]=name..": ["..v.call.."] "..n end return v end
local function gem(c,n,l) return "Item Class: "..c.."\r\nRarity: Gem\r\n"..n.."\r\n--------\r\nTags\r\nLevel: "..l.."\r\n--------\r\nSkills can be managed in the Skills Panel." end
for _,b in ipairs(BUILDS) do
	local s={} for _,n in ipairs(b.sup) do local ok,x=pcall(id,n) if ok then s[#s+1]={id=x} end end
	LH_load("build",json.encode({ascendancy=b.asc,passives={},skills={{id=id(b.main),support_skills=s}}}),"70")
	LH_wear("Weapon 1",it(b.weapon[1],b.weapon[2],"+10 to Intelligence","S S")) LH_wear("Body Armour",it("Body Armours","Vile Robe","+18% to Fire Resistance (rune)\n--------\n+50 to maximum Life","S S")) LH_wear("Helmet",it("Helmets","Jade Tiara","+18% to Cold Resistance (rune)\n--------\n+50 to maximum Life","S")) LH_wear("Boots",it("Boots","Velour Shoes","+30 to maximum Life")) LH_wear("Belt",it("Belts","Fine Belt","+40 to maximum Life"))
	local start=LH_ready() local function same(w) if LH_info()~=start then bad[#bad+1]="numbers changed after "..w start=LH_info() end end
	for n in pairs(data.itemMods.Runes) do go("Item Class: Augment\nRarity: Currency\n"..n.."\n--------\nStack Size: 1/10",n) end same("runes")
	local seen={} for _,g in pairs(data.gems) do local e=g.grantedEffect if e and not e.hidden and not seen[g.name] then seen[g.name]=1 go(gem(e.support and "Support Gems" or "Skill Gems",g.name,e.support and 1 or 12),g.name) end end same("gems")
	for _,k in ipairs{"Skill","Spirit","Support"} do for l=1,k=="Support" and 5 or 20 do go(("Item Class: Uncut %s Gems\nRarity: Currency\nUncut %s Gem (Level %d)\n--------\nItem Level: 60"):format(k,k,l),"Uncut "..k.." "..l) end end same("uncut")
	for _,c in pairs(data.itemBases) do if c.type=="Charm" then go("Item Class: Charms\nRarity: Normal\n"..c.name.."\n--------\nItem Level: 60",c.name) end end same("charms")
end
for _,x in ipairs{ {"Tablet","Magic","Breach Precursor Tablet","Adds an Otherworldy Breach to a Map\n10 uses remaining\n14% increased Pack Size in Map"}, {"Tablet","Normal","Precursor Tablet","Adds Irradiated to a Map\n10 uses remaining"},
	{"Relics","Magic","Urn Relic","+12% to Honour Resistance"}, {"Relics","Magic","Vase Relic","20% chance to Avoid gaining an Affliction"}, {"Relics","Unique","The Burden of Leadership\nTapestry Relic","Rooms are unknown on the Trial Map"},
	{"Stackable Currency","Currency","Chaos Orb","Removes a random modifier and augments a Rare item"}, {"Omen","Currency","Omen of Whittling","Your next Chaos Orb removes the lowest level modifier"}, {"Quest Items","Quest","Ancient Seal","A seal."}, {"Trial Coins","Currency","Djinn Barya","Area Level: 60"}, {"Augment","Currency","A Rune From Next Patch","Armour: +5% to something"} } do
	go("Item Class: "..x[1].."\nRarity: "..x[2].."\n"..x[3].."\n--------\nItem Level: 70\n--------\n"..x[4],x[3]) end
P("copies",tot,"problems",#bad) for i=1,math.min(#bad,30) do P("  "..bad[i]) end for k,v in pairs(calls) do io.write(k,"=",v,"  ") end P()
-- runes read from an item must give exactly what the game printed, even in mixes Path of Building can't work out
LH_load("build",json.encode({ascendancy="Witch1",passives={},skills={{id=id("Essence Drain")}}}),"70")
local function cold(t) LH_wear("Boots",t) return json.decode(LH_ready()).now.res.Cold end
local none=cold(it("Boots","Velour Shoes","+30 to maximum Life","S S")) local two=cold(it("Boots","Velour Shoes","+18% to Cold Resistance (rune)\n+7% to an unheard-of stat (rune)\n--------\n+30 to maximum Life","S S")) local odd=cold(it("Boots","Velour Shoes","+97% to Cold Resistance (rune)\n--------\n+30 to maximum Life","S S"))
assert(two-none==18,"unknown neighbour: "..two-none) assert(odd-none==97 or odd==75,"unknown value: "..odd-none) P("rune lines ok")
