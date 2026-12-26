LH_DIR=assert(os.getenv("TRACKER_ENGINE"), "set TRACKER_ENGINE to the engine folder, with a trailing slash")
local P=print dofile(LH_DIR.."engine.lua")
LH_boot() local json=require("dkjson")
LH_load("build",'{"passives":[],"skills":[]}',"60")
local tree=LH_MAIN.main.modes.BUILD.spec.tree
local asc={} for id,a in pairs(tree.internalAscendNameMap) do table.insert(asc,{id=id,name=a.ascendClass and a.ascendClass.name or "?",cls=tree.classes[a.classId] and tree.classes[a.classId].name or "?"}) end
table.sort(asc,function(a,b) return a.cls..a.name<b.cls..b.name end)
local function gem(n) for id,g in pairs(data.gems) do if g.name==n and not (g.grantedEffect and g.grantedEffect.support) then return g.gameId end end end
local function it(c,n,b,m) return "Item Class: "..c.."\nRarity: Rare\n"..n.."\n"..b.."\n--------\nItem Level: 60\n--------\n"..m end
local function base(t,sub) local best for n,b in pairs(data.itemBases) do if b.type==t and (not sub or b.subType==sub) and not n:find("Runeforged") and (b.req and (b.req.level or 0)<=45) and not b.hidden and (not best or (b.req.level or 0)>(data.itemBases[best].req.level or 0) or ((b.req.level or 0)==(data.itemBases[best].req.level or 0) and n<best)) then best=n end end return best and data.itemBases[best].name end
local K={ Warrior={"Boneshatter","Two Hand Mace","Two Hand Maces"},Mercenary={"Galvanic Shards","Crossbow","Crossbows"},Ranger={"Lightning Arrow","Bow","Bows"},Huntress={"Whirling Slash","Spear","Spears"},Monk={"Ice Strike","Quarterstaff","Quarterstaves"},Sorceress={"Spark","Wand","Wands"},Witch={"Essence Drain","Wand","Wands"},Druid={"Volcano","Staff","Staves"},Shadow={"Ethereal Knives","Dagger","Daggers"} }
K.Duelist={"","Two Hand Sword","Two Hand Swords"}
for id,g in pairs(data.gems) do local e=g.grantedEffect if e and not e.support and e.weaponTypes and e.weaponTypes["Two Handed Sword"] and g.naturalMaxLevel and g.naturalMaxLevel>1 then local ok=e.skillTypes[SkillType.Attack] and e.skillTypes[SkillType.Damage or SkillType.Attack] if ok and (K.Duelist[1]=="" or g.name<K.Duelist[1]) then K.Duelist[1]=g.name end end end P("duelist skill",K.Duelist[1])
for t in pairs({}) do local ts={} for n,b in pairs(data.itemBases) do ts[b.type..(b.subType and "/"..b.subType or "")]=1 end local l={} for k in pairs(ts) do l[#l+1]=k end table.sort(l) P(table.concat(l,", ")) end
for _,a in ipairs(asc) do local k=K[a.cls] if not k then P("?? class",a.cls,a.name,a.id) else
 local g=gem(k[1]); local b=base(k[2],k[4]) or base(k[2])
 local ok,e=pcall(function()
 local i=json.decode(LH_load("build",json.encode({ascendancy=a.id,passives={},skills={{id=g}}}),"60"))
 local spell=k[3]=="Wands" or k[3]=="Staves"
 local low=spell and "20% increased Spell Damage" or "40% increased Physical Damage"
 local r1=LH_wear("Weapon 1",it(k[3],"Old One",b or "?",low)) i=json.decode(LH_ready())
 local v=json.decode(LH_judge(it(k[3],"New One",b,spell and "90% increased Spell Damage\n15% increased Cast Speed" or "120% increased Physical Damage\n15% increased Attack Speed")))
 local w=json.decode(LH_judge(it(k[3],"Bad One",b,"+10 to Accuracy Rating")))
 local rg=json.decode(LH_judge(it("Rings","Res One","Ruby Ring","+80 to maximum Life\n+30% to Cold Resistance")))
 local p=json.decode(LH_plan("Weapon 1"))
 P(("%-10s %-22s %-10s %-16s [%s %s] dps %.0f | better %s %.0f%% | worse %s %.0f%% | ring %s | want: %s (%.0f%%); %s | rune %s"):format(a.cls,a.name,i.class,k[1],b or "NOBASE",r1,i.now.dps,v.call,v.dDps or -1,w.call,w.dDps or -1,rg.call,p.stats[1] and p.stats[1].line or "-",p.stats[1] and p.stats[1].dDps or 0,p.stats[2] and p.stats[2].line or "-",p.runes[1] and p.runes[1].name or "-")) end)
 if not ok then P("ERR",a.cls,a.name,k[1],g,b,e) end end end
