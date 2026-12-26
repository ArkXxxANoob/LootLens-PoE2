-- For every ascendancy: build an endgame tree, make each act stage from it, and check the points, connections and gem levels are possible.
LH_DIR=assert(os.getenv("TRACKER_ENGINE"), "set TRACKER_ENGINE to the engine folder, with a trailing slash") local P=print dofile(LH_DIR.."engine.lua") LH_boot() local json=require("dkjson")
local POINTS,ASC,LEVEL={19,40,57,69,88},{0,2,4,4,6},{16,33,46,54,65}
local build=function() return LH_MAIN.main.modes.BUILD end
LH_load("build",json.encode({ascendancy="Witch1",passives={},skills={}}),"90","0")
local tree=build().spec.tree local ids,skills={}, {}
for id in pairs(tree.internalAscendNameMap) do ids[#ids+1]=id end table.sort(ids)
for _,g in pairs(data.gems) do local e=g.grantedEffect if e and not e.support and g.gameId and (g.Tier or 0)>0 then skills[#skills+1]={id=g.gameId,tier=g.Tier} end end table.sort(skills,function(a,b) return a.id<b.id end)
local good,bad,none=0,0,{}
for k,asc in ipairs(ids) do
	local pick={} for i=0,7 do pick[#pick+1]={id=skills[(k*13+i*37)%#skills+1].id} end
	local function text(p) return json.encode({ascendancy=asc,passives=p,skills=pick}) end
	LH_load("build",text({}),"95","0") local spec,list=build().spec,{}
	local function grow(kind,want,test) local q,seen={},{} for _,n in pairs(spec.allocNodes) do if n.type==kind and (kind=="ClassStart" or n.ascendancyName==spec.curAscendClassBaseName) then q[1]=n seen[n.id]=1 end end
		local i,c=1,0 while q[i] and c<want do for _,o in ipairs(q[i].linked) do if not seen[o.id] and test(o) and c<want then seen[o.id]=1 q[#q+1]=o c=c+1 list[#list+1]={id=o.stringId} end end i=i+1 end return c end
	local n=grow("ClassStart",120,function(o) return o.stringId and not o.ascendancyName and o.type~="ClassStart" and o.type~="Mastery" and not o.isOnlyWeaponSet end)
	if n<100 then none[#none+1]=asc.."("..n..")" else
		grow("AscendClassStart",8,function(o) return o.stringId and o.ascendancyName==spec.curAscendClassBaseName and not o.isMultipleChoiceOption end)
		for act=1,5 do
			local ok,x=pcall(LH_load,"build",text(list),tostring(LEVEL[act]),"0",tostring(act)) local why
			if not ok then why=tostring(x) else local b=build() local used,a=b.spec:CountAllocNodes()
				if used~=POINTS[act] then why="points "..used elseif a>ASC[act] then why="ascendancy "..a end
				for _,m in pairs(b.spec.allocNodes) do if not m.connectedToStart and m.type~="ClassStart" and m.type~="AscendClassStart" then why="loose passive" end end
				for _,g in ipairs(b.skillsTab.socketGroupList) do for _,gem in ipairs(g.gemList) do local e=gem.gemData and gem.gemData.grantedEffect if e and e.levels[gem.level] and e.levels[gem.level].levelRequirement>LEVEL[act] then why="gem level "..gem.nameSpec end end end
			end
			if why then bad=bad+1 P("BAD",asc,act,why:sub(1,200)) else good=good+1 end
		end
	end
end
P("ascendancies",#ids,"stages ok",good,"bad",bad) if #none>0 then P("could not make a test tree for",table.concat(none,", ")) end
