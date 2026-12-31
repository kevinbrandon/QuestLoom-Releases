local addon = {}
assert(loadfile("Router.lua"))("QuestLoom", addon)
assert(loadfile("LibraryBooks.lua"))("QuestLoom", addon)
local books, zone, party, instance = addon.LibraryBooks, 1413, false, false
local complete, items, secret = {}, {}, {}
issecretvalue = function(v) return v == secret end
C_Map = {
    GetMapInfo=function(id) return {name="Zone " .. id} end,
    GetBestMapForUnit=function() return zone end,
}
C_Item = {GetItemCount=function(item, bank)
    if not bank then return 0 end
    return items[item] or 0
end}
C_QuestLog = {IsQuestFlaggedCompleted=function(id) return complete[id] end}
addon.PartyPlan = {Current=function() return party end, ControlsLocked=function() return false end}
IsInInstance = function() return instance end
local function project(map, x, y)
    return {mapID=map, x=x, y=y, worldX=x*1000, worldY=y*1000, continentID=1}
end
local changes, added = 0
local function refresh(state) changes, added = changes+1, state end
local db = {bookWaypoints={[1]=42,[78127]=99999}}
books.Init(db, project, refresh)
assert(not books.Selected(78127))
do
    local plays = 0
    _G.PlaySound = function(kit, channel)
        assert(kit == 836 and channel == "SFX")
        plays = plays + 1
    end
    local function approach(x, now)
        books.CheckAlerts(project(1420, x, .523), now)
    end
    approach(.594, 0)
    assert(plays == 0 and db.options.bookAlertRange == 100)
    db.options.bookAlertSound = true
    books.SetAlertRange(51)
    assert(db.options.bookAlertRange == 50)
    approach(.650, 1)
    assert(plays == 0)
    approach(.640, 2)
    approach(.594, 3)
    approach(.650, 4)
    approach(.640, 5)
    assert(plays == 1 and not books.Selected(79095), "No repeat near the boundary or waypoint requirement")
    approach(.670, 6)
    approach(.640, 7)
    assert(plays == 2)
    items[208185] = 1
    approach(.670, 8)
    approach(.594, 9)
    items[208185], complete[79095] = nil, true
    approach(.670, 10)
    approach(.594, 11)
    complete[79095] = nil
    approach(.670, 12)
    books.SetAlertRange(0)
    approach(.594, 13)
    assert(plays == 2, "Owned, handed-in and disabled books stay silent")
    db.options.bookAlertSound, _G.PlaySound = false, nil
end
assert(not books.AutoEnabled())
items[209847], complete[79097] = 1, true
books.SetAuto(true)
books.SyncZone()
assert(changes == 1 and not added and books.Selected(78143))
assert(not books.Selected(78145) and not books.Selected(79097))
local start = project(1413,.45,.37)
local manual = project(1413,.8,.8)
manual.manualNext, manual.turnInCount = true, 0
local route = {manual}
books.Insert(route, start)
assert(#route == 2 and route[1] == manual and route[2].kind == "book")
assert(route[2].detail:find("Wailing Caverns") and #route[2].questIDs == 0)
local hidden = {}
party = true
books.Insert(hidden, start)
assert(not books.Selected(78143))
party, instance = false, true
books.Insert(hidden, start)
instance = false
books.Insert(hidden, start, "scarletmonastery")
books.Insert(hidden, start, nil, "scarletmonastery")
assert(#hidden == 0)
books.Init({}, project, refresh)
assert(not books.Selected(78143))
books.Init(db, project, refresh)
books.SyncZone()
assert(books.Selected(78143), "Recompute missing books on login")
complete[78143], items[209846] = secret, secret
books.Update()
assert(books.Selected(78143))
books.Update(78143)
assert(not added and not books.Selected(78143))
zone = 1432
books.SyncZone()
assert(books.Selected(79093))
zone = 1436
books.SyncZone()
local copies = {}
books.Insert(copies, project(zone,.4,.4))
local found
for _, stop in ipairs(copies) do
    if stop.bookID == 79093 then found = stop.mapID end
end
assert(found == 1436)
items[208860] = 1
books.Update()
assert(not books.Selected(79093))
books.SetAuto(false)
zone = 1420
books.SyncZone()
assert(not books.AutoEnabled() and not books.Selected(79095))
books.SetAuto(true)
assert(books.AutoEnabled() and books.Selected(79095))
assert(not added, "auto selection must not start a paused route")
local autoRoute = {}
books.Insert(autoRoute, project(zone,.59,.52))
assert(#autoRoute == 1 and autoRoute[1].bookID == 79095)
books.Remove(79095)
books.SyncZone()
assert(not books.Selected(79095), "skip lasts for this visit")
zone = 1421
complete[79096] = true
books.SyncZone()
assert(not books.Selected(79096) and books.Selected(78127))
items[209844] = 1
books.Update()
assert(not books.Selected(78127))
zone = 1420
books.SyncZone()
assert(books.Selected(79095))
zone = 1413
items[209846], complete[78143] = nil, nil
books.SyncZone()
assert(books.Selected(78143) and not books.Selected(79095))
books.SetAuto(false)
assert(not books.Selected(78143))
print("Verified per-character library stops, bank and turn-in checks, zone changes, skips, alternate sites and alerts")
