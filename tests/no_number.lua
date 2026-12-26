-- Skills with no damage number of their own must say why, and Runic Tempering must show damage with Thorns.
local P=print LH_DIR=assert(os.getenv("TRACKER_ENGINE"), "set TRACKER_ENGINE to the engine folder, with a trailing slash") dofile(LH_DIR.."engine.lua") LH_boot() local json=require("dkjson")
local function it(c,b,m) return "Item Class: "..c.."\nRarity: Rare\nTest Item\n"..b.."\n--------\nItem Level: 60\n--------\n"..m end
for _,n in ipairs{"Bloodmoon Crystals","Fulmination","Briarpatch","Runic Tempering"} do
	local id for _,g in pairs(data.gems) do if g.name==n then id=g.gameId end end
	LH_load("build",json.encode({ascendancy="Warrior1",passives={},skills={{id=id}}}),"60")
	LH_wear("Body Armour",it("Body Armours","Ironclad Vestments","20 to 30 Physical Thorns damage")) LH_ready() LH_main(1)
	local x=json.decode(LH_info())
	if n=="Runic Tempering" then assert(x.now.dps>0,n) else
		assert(x.now.dps==0 and x.warnings[1]:find(n,1,true),n)
		assert(json.decode(LH_judge(it("Rings","Ruby Ring","+80 to maximum Life"))).notes[1]:find(n,1,true),n) end
	P("ok",n)
end
