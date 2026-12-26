LH_DIR=assert(os.getenv("TRACKER_ENGINE"), "set TRACKER_ENGINE to the engine folder, with a trailing slash") local P=print dofile(LH_DIR.."engine.lua") LH_boot() local json=require("dkjson")
local function it(c,n,b,m) return "Item Class: "..c.."\nRarity: Rare\n"..n.."\n"..b.."\n--------\nItem Level: 60\n--------\n"..m end
local CLS={["One Hand Mace"]="One Hand Maces",["Two Hand Mace"]="Two Hand Maces",["One Hand Sword"]="One Hand Swords",["Two Hand Sword"]="Two Hand Swords",["One Hand Axe"]="One Hand Axes",["Two Hand Axe"]="Two Hand Axes",Bow="Bows",Crossbow="Crossbows",Spear="Spears",Quarterstaff="Quarterstaves",Staff="Staves",Wand="Wands",Sceptre="Sceptres",Dagger="Daggers",Claw="Claws",Flail="Flails",Talisman="Talismans",Trap="Traps"}
local pick={} for _,b in pairs(data.itemBases) do if CLS[b.type] and b.req and (b.req.level or 0)<=45 and not b.name:find("Runeforged") then local o=pick[b.type] if not o or (b.req.level or 0)>(o.req.level or 0) then pick[b.type]=b end end end
local names={} for t in pairs(pick) do names[#names+1]=t end table.sort(names)
local seen,n,ok_,zero,err,wrong={},0,0,{},{},{}
local gems={} for id,g in pairs(data.gems) do local e=g.grantedEffect if e and not e.support and g.gameId and not seen[g.name] then seen[g.name]=1 gems[#gems+1]=g end end
table.sort(gems,function(a,b) return a.name<b.name end)
for _,g in ipairs(gems) do n=n+1 local e=g.grantedEffect
 local best,bt=0 local fail
 local order={"Wand"} if e.weaponTypes or (e.skillTypes and e.skillTypes[SkillType.Attack]) then order=names elseif e.skillTypes and e.skillTypes[SkillType.Minion] then order={"Sceptre"} end
 for _,t in ipairs(order) do local good,i=pcall(function() LH_load("build",json.encode({ascendancy="Witch1",passives={},skills={{id=g.gameId}}}),"60") LH_wear("Weapon 1",it(CLS[t],"Old One",pick[t].name,"10% increased Rarity of Items found")) local x=json.decode(LH_ready()) LH_judge(it("Rings","R R","Ruby Ring","+80 to maximum Life")) return x end)
  if not good then fail=i elseif i.now.dps>1.5 and i.skills[1] then if i.now.dps>best then best=i.now.dps bt=t end break end end
 if fail then err[#err+1]=g.name..": "..tostring(fail):sub(1,150) elseif best<=1.5 then zero[#zero+1]=g.name..(e.skillTypes[SkillType.Damage or -1] and "*" or "") else ok_=ok_+1 end end
P("skills",n,"scored",ok_,"no damage",#zero,"errors",#err) for _,x in ipairs(err) do P("ERR",x) end P(table.concat(zero,", "))
-- every base item through the judge
LH_load("build",json.encode({ascendancy="Witch1",passives={},skills={{id=gems[1].gameId}}}),"100") LH_ready()
local C={Helmet="Helmets",["Body Armour"]="Body Armours",Gloves="Gloves",Boots="Boots",Belt="Belts",Amulet="Amulets",Ring="Rings",Focus="Foci",Quiver="Quivers",["Tower Shield"]="Shields",["Crest Shield"]="Shields",Targe="Shields",Buckler="Bucklers",Flask="Life Flasks",Charm="Charms",Jewel="Jewels"} for k,v in pairs(CLS) do C[k]=v end
local tot,bad,calls,done=0,{}, {},{} for _,b in pairs(data.itemBases) do if C[b.type] and not done[b.name] then done[b.name]=1 tot=tot+1 local g,r=pcall(LH_judge,it(C[b.type],"X Y",b.name,"+10 to maximum Life")) if g then local v=json.decode(r) calls[v.call]=(calls[v.call] or 0)+1 if v.call=="CAN'T READ" then bad[#bad+1]=b.name end else bad[#bad+1]=b.name.." CRASH "..tostring(r):sub(1,120) end end end
P("bases",tot,"problems",#bad) for i=1,math.min(#bad,25) do P("  ",bad[i]) end for k,v in pairs(calls) do io.write(k,"=",v,"  ") end P()
local ut,ub=0,{} for _,u in pairs(LH_MAIN.main.uniqueDB.list) do ut=ut+1 local g,r=pcall(LH_judge,"Item Class: "..(C[u.base and u.base.type or ""] or "Rings").."\n"..u:BuildRaw()) if not g then ub[#ub+1]=u.name.." "..tostring(r):sub(1,150) end end P("uniques",ut,"crashes",#ub) for i=1,math.min(#ub,15) do P("  ",ub[i]) end
