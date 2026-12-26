LH_DIR=assert(os.getenv("TRACKER_ENGINE"), "set TRACKER_ENGINE to the engine folder, with a trailing slash")
local P=print dofile(LH_DIR.."engine.lua") LH_boot() local json=require("dkjson")
local function gem(n) for id,g in pairs(data.gems) do if g.name==n and not g.grantedEffect.support then return g.gameId end end P("NO GEM",n) end
local function it(c,n,b,m) return "Item Class: "..c.."\nRarity: Rare\n"..n.."\n"..b.."\n--------\nItem Level: 60\n--------\n"..m end
local function build(a,g) return json.decode(LH_load("build",json.encode({ascendancy=a,passives={},skills={{id=gem(g)}}}),"60")) end
local function J(n,t,want) local v=json.decode(LH_judge(t)) local o={} for _,x in ipairs(v.options or {}) do o[#o+1]=x.slot end local ok=v.call==want P((ok and "ok   " or "CHECK ")..n,v.call,v.slot,v.dDps and ("%.0f%%/%.0f%%"):format(v.dDps,v.dEhp) or "",table.concat(o,"+"),table.concat(v.notes or {}," | ")) end
local function wear(t) for s,x in pairs(t) do local r=LH_wear(s,x) if r~="ok" then P("BAD",s) end end return json.decode(LH_ready()) end
P("-- warrior, no gear at all") build("Warrior1","Boneshatter") LH_ready()
J("first mace",it("Two Hand Maces","A B","Snakewood Greathammer","40% increased Physical Damage"),"EQUIP")
J("wand on warrior",it("Wands","A B","Frigid Wand","90% increased Spell Damage"),"SKIP")
P("-- mace+shield") wear{["Weapon 1"]=it("One Hand Maces","M A","Wooden Club","40% increased Physical Damage"),["Weapon 2"]=it("Shields","S A","Splintered Tower Shield","+20 to maximum Life")}
J("better shield",it("Shields","S B","Splintered Tower Shield","+120 to maximum Life\n+40% to Fire Resistance"),"EQUIP")
J("2h mace replaces both",it("Two Hand Maces","A B","Snakewood Greathammer","100% increased Physical Damage"),"YOUR CALL")
J("second mace dual",it("One Hand Maces","M B","Wooden Club","150% increased Physical Damage"),"EQUIP")
P(LH_place(it("One Hand Maces","M B","Wooden Club","150% increased Physical Damage")))
P("-- ranger bow+quiver") build("Ranger1","Lightning Arrow") wear{["Weapon 1"]=it("Bows","B A","Snakewood Shortbow","40% increased Physical Damage"),["Weapon 2"]=it("Quivers","Q A","Broadhead Quiver","+20 to maximum Life")}
J("quiver",it("Quivers","Q B","Broadhead Quiver","20% increased Attack Speed\nAdds 5 to 10 Physical Damage to Attacks"),"EQUIP")
J("shield on bow",it("Shields","S B","Splintered Tower Shield","+120 to maximum Life"),"CAN'T SCORE")
local p=json.decode(LH_plan("Weapon 2")) P("quiver plan",#p.stats,p.stats[1] and p.stats[1].line)
P("-- minions") local i=build("Witch1","Skeletal Arsonist") i=wear{["Weapon 1"]=it("Sceptres","S A","Rattling Sceptre","10% increased Spirit")} P("dps",i.now.dps,"main",i.main)
J("minion sceptre",it("Sceptres","S B","Rattling Sceptre","+3 to Level of all Minion Skills\nMinions deal 60% increased Damage"),"YOUR CALL")
P("-- broken input") for _,x in ipairs{"","{}","not json",'{"passives":["nope1"],"skills":[{"id":"nope"}]}'} do local ok,e=pcall(LH_load,"build",x,"60") P(ok, tostring(e):sub(1,140), ok and e:match('"warnings":.*')) end
J("garbled item","Item Class: Rings\nRarity: Rare\n\n--------","CAN'T READ")
J("unknown class","Item Class: Stackable Currency\nRarity: Currency\nExalted Orb","NOT GEAR")
P("-- waystones")
local function ws(t,props,mods,rar) return "Item Class: Waystones\nRarity: "..(rar or "Rare").."\n"..(rar=="Normal" and "" or "Dread Route\n").."Waystone (Tier "..t..")\n--------\nWaystone Tier: "..t.."\n"..props.."\n--------\nItem Level: 65\n--------\n"..mods.."--------\nCan be used in a Map Device, allowing you to enter a Map. Waystones can only be used once.\n" end
local function W(n,t,want) local v=json.decode(LH_judge(t)) P((v.call==want and "ok   " or "CHECK ")..n,v.call,"risk",v.risk,"| reward:",table.concat(v.good or {},", "),"| danger:",table.concat(v.bad or {},"; "),"|",table.concat(v.notes or {}," "),"| unread:",table.concat(v.unread or {},"; ")) end
build("Witch1","Spark") LH_ready()
W("plain tier 1, but no resistances at all",ws(1,"","","Normal"),"NOT YET")
W("tier 8 far too early",ws(8,"","","Normal"),"NOT YET")
W("bad modifiers",ws(1,"Revives Available: 4 (augmented)\nItem Rarity: +14% (augmented)","{ Prefix Modifier \"A\" (Tier: 1) }\nMonsters deal 17(15-19)% of Damage as Extra Cold\n{ Suffix Modifier \"B\" (Tier: 1) }\nMonsters have 210(200-240)% increased Critical Hit Chance\n"),"NOT YET")
W("unidentified",ws(1,"","Unidentified\n"),"IDENTIFY")
P("-- burning damage") build("Sorceress1","Incinerate") wear{["Weapon 1"]=it("Wands","O A","Frigid Wand","20% increased Spell Damage")}
J("fire wand for Incinerate",it("Wands","F A","Frigid Wand","90% increased Fire Damage"),"EQUIP")
J("cold wand for Incinerate",it("Wands","C A","Frigid Wand","90% increased Cold Damage"),"SKIP")
