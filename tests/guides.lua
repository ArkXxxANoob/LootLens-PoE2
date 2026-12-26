-- A guide that lists passives twice (for both weapon sets, or as a normal and a set point) must keep its whole tree.
local P=print LH_DIR=assert(os.getenv("TRACKER_ENGINE"), "set TRACKER_ENGINE to the engine folder, with a trailing slash") dofile(LH_DIR.."engine.lua") LH_boot() local json=require("dkjson")
LH_load("build",json.encode({ascendancy="Monk3",passives={},skills={}}),"90","0")
local spec=LH_MAIN.main.modes.BUILD.spec local q,seen,ids={},{},{}
for _,n in pairs(spec.allocNodes) do if n.type=="ClassStart" then q[1]=n seen[n.id]=1 end end
local i=1 while q[i] and #ids<100 do for _,o in ipairs(q[i].linked) do if not seen[o.id] and o.stringId and not o.ascendancyName and o.type~="ClassStart" and o.type~="Mastery" and not o.isOnlyWeaponSet and #ids<100 then seen[o.id]=1 q[#q+1]=o ids[#ids+1]=o.stringId end end i=i+1 end
local function count(p) LH_load("build",json.encode({ascendancy="Monk3",passives=p,skills={}}),"90","0") local n=0 for _,x in pairs(LH_MAIN.main.modes.BUILD.spec.allocNodes) do if x.type~="ClassStart" and x.type~="AscendClassStart" then n=n+1 end end return n end
local plain,both,mixed={}, {}, {}
for k,id in ipairs(ids) do plain[#plain+1]={id=id} both[#both+1]={id=id,weapon_set=1} both[#both+1]={id=id,weapon_set=2} mixed[#mixed+1]={id=id} if k%3==0 then mixed[#mixed+1]={id=id,weapon_set=1+k%2} end end
assert(count(plain)==100,"plain") assert(count(both)==100,"both sets") assert(count(mixed)==100,"normal and set")
-- A guide that leaves out one small joining passive must not lose everything beyond it.
local gap
for k,id in ipairs(ids) do if k>1 and k%6==0 then local node for _,x in pairs(LH_MAIN.main.modes.BUILD.spec.nodes) do if x.stringId==id then node=x end end
	if node.type=="Normal" then local p={} for j,o in ipairs(ids) do if j~=k then p[#p+1]={id=o} end end
		local cut=0 for _,l in ipairs(node.linked) do for _,o in ipairs(ids) do if o==l.stringId then cut=cut+1 end end end
		if cut>1 and count(p)>=99 then gap=(gap or 0)+1 elseif cut>1 then error("lost passives beyond "..id..": "..count(p)) end end end end
assert(gap,"no gap tested")
-- Damaged files must be refused, not shown as the build that was open before.
for _,bad in ipairs{{"build","{ broken"},{"build","{}"},{"xml","<PathOfBuilding2><Tree></PathOfBuilding2>"},{"xml","<PathOfBuilding2><Build level=\"9\"/></PathOfBuilding2>"}} do assert(not pcall(LH_load,bad[1],bad[2],"60","0","0"),bad[2]) end
P("ok guides")
