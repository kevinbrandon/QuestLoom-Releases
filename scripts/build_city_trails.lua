-- Build independently usable walking trails for city services from the same
-- ForeverDB Nav extract, so a failed live lookup needn't give a wall crossing.
local addon, tasks = {}, {}
assert(loadfile(arg[1]))("QuestLoom", addon)
for _, name in ipairs({"CityPaths","GroundPaths","Terrain"}) do
    assert(loadfile(name .. ".lua"))("QuestLoom", addon)
end
C_Timer = {After=function(_, fn) tasks[#tasks+1] = fn end}
local terrain = addon.Terrain
terrain.Init({}, {terrainLearn=false}, nil)

-- ForeverDB Kalimdor spawn positions and the Ragefire Chasm approach.
local anchors = {
    {1668,-4464,20}, -- Wabang, auction house
    {1779,-4488,46}, -- Xen'to
    {1920,-4126,43}, -- Thrall
    {1906,-4161,41}, -- The New Horde
    {1988,-4812,57}, -- Horde Warbringer
    {1623,-4369,12}, -- Soran, bank
    {1676,-4313,62}, -- Doras, flight master
    {1844,-4354,-15}, -- Cleft of Shadow
    {2001,-4660,26}, -- Valley of Honor
    {2059,-4836,24}, -- Saru Steelfury
    {1861,-4562,25}, -- Karolek
    {1468,-4220,43}, -- Deino
    {1634,-4439,16}, -- Gryshka, inn
    {1521,-4356,19}, -- south gate
    {1816,-4418}, -- Ragefire Chasm
}
print("addon.Orgrimmar.anchors = {")
for i, p in ipairs(anchors) do
    anchors[i] = {mapID=1454, x=(-3680.601-p[2])/1402.604, y=(2273.877-p[1])/935.417,
        worldX=p[1], worldY=p[2], continentID=1, elevation=p[3], elevationMap=1}
    print("{" .. table.concat(p,",") .. "},")
end
print("}\naddon.Orgrimmar.trails = {")
for i,a in ipairs(anchors) do
    for j=i+1,#anchors do
        local b = anchors[j]
        terrain.Plan(a,b,true)
        while #tasks > 0 do table.remove(tasks,1)() end
        local plan = assert(terrain.Plan(a,b,true))
        assert(plan.city)
        local xy = {a.worldX,a.worldY}
        for _,p in ipairs(plan.path) do
            xy[#xy+1], xy[#xy+2] = p.worldX,p.worldY
        end
        xy[#xy+1], xy[#xy+2] = b.worldX,b.worldY
        print("[" .. (i*100+j) .. "]={" .. table.concat(xy,",") .. "},")
    end
end
print("}")
