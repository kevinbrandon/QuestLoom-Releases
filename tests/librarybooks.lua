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
assert(not next(db.bookWaypoints))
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
local list, owned, selected, localCount = books.List()
assert(#list == 41 and owned == 0 and selected == 0 and localCount == 3)
local ids, seen, total = {}, {}, 0
for _, entry in ipairs(list) do
    local site = entry.site
    assert(site.x > 0 and site.x < 1 and site.y > 0 and site.y < 1)
    assert(site.title and site.detail and site.mapID)
    if ids[site.id] then
        assert(site.id == 79093 and ids[site.id] == site.item)
    else
        assert(not seen[site.item])
        ids[site.id], seen[site.item], total = site.item, true, total+1
    end
end
assert(total == 40)
items[209847], complete[79097] = 1, true
books.AddZone()
books.AddZone()
assert(changes == 1 and added and books.Selected(78143))
assert(not books.Selected(78145) and not books.Selected(79097))
local personal = books.List(true)
assert(#personal == 1 and personal[1].site.title == "Secrets of the Dreamers")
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
assert(#books.List(true) == 0)
books.Init(db, project, refresh)
assert(books.Selected(78143), "character picks survive reload")
complete[78143], items[209846] = secret, secret
books.Update()
assert(books.Selected(78143))
books.Update(78143)
assert(not added and not books.Selected(78143))
zone = 1432
books.AddZone()
assert(db.bookWaypoints[79093] == 1432)
zone = 1436
books.AddZone()
assert(db.bookWaypoints[79093] == 1432, "zone adds keep a chosen copy")
for _, entry in ipairs(books.List()) do
    if entry.here and entry.site.id == 79093 then
        assert(entry.action == "Move here")
        books.Toggle(entry.site)
    end
end
assert(db.bookWaypoints[79093] == 1436 and #books.List(true) == 3)
items[208860] = 1
books.Update()
assert(not books.Selected(79093))
complete[79093] = true
list, owned, selected = books.List()
assert(#list == 41 and owned == 3 and selected == 2, "two locations count as one book")
books.Clear()
assert(not next(db.bookWaypoints))
print("Verified library catalog, alternate sites, bank and turn-in checks, protected stops and personal selections")

-- Automatic picks follow the zone without persisting an itinerary across the world.
zone = 1420
books.SyncZone()
assert(not books.AutoEnabled() and not books.Selected(79095))
books.SetAuto(true)
assert(books.AutoEnabled() and books.Selected(79095) and not next(db.bookWaypoints))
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
assert(#books.List(true) == 1 and books.Selected(78127))
items[209844] = 1
books.Update()
assert(not books.Selected(78127))
zone = 1420
books.SyncZone()
assert(books.Selected(79095))
books.Clear()
books.SyncZone()
assert(not books.Selected(79095))
books.AddZone()
assert(db.bookWaypoints[79095] == 1420)
zone = 1413
items[209846], complete[78143] = nil, nil
books.SyncZone()
assert(books.Selected(78143) and books.Selected(79095) and #books.List(true) == 2)
books.SetAuto(false)
assert(books.Selected(79095) and not books.Selected(78143))
books.SetAuto(true)
books.Init({}, project, refresh)
assert(not books.AutoEnabled() and #books.List(true) == 0)
books.Init(db, project, refresh)
books.SyncZone()
assert(books.AutoEnabled() and books.Selected(78143) and books.Selected(79095))
zone = 1424
books.SyncZone()
assert(#books.List(true) == 1 and books.Selected(79095), "empty zone keeps only manual waypoints")
items[208860], complete[79093] = nil, nil
zone = 1432
books.SyncZone()
local copies = books.List(false,"Rumi")
assert(copies[1].automatic and copies[2].action == "Move here")
books.Toggle(copies[2].site)
zone = 1420
books.SyncZone()
assert(db.bookWaypoints[79093] == 1436 and books.Selected(79093))
zone = 1432
books.SyncZone()
assert(books.List(false,"Rumi")[1].action == "Move here", "respect the preferred copy")
print("Verified automatic library stops, saved preferences, skips, alternate copies and manual choices")
