local addon = {}
for _, name in ipairs({ "GuildGearCatalog", "GuildGearModel" }) do assert(loadfile(name .. ".lua"))("QuestLoom", addon) end
local model = addon.GuildGearModel
local results, seed = {}, 17893
local function Random(n)
    seed = seed * 16807 % 2147483647
    return 1 + seed % n
end
local function Update(bits, key, actual, estimate, midpoint, excluded)
    local id = bits .. "," .. key
    local row = results[id]
    if not row then row = { n = 0, positive = 0, trueGain = 0, clear = 0, falseClear = 0, missed = 0,
        review = 0, excluded = 0, falseMidpoint = 0, actualGain = 0 } results[id] = row end
    row.n = row.n + 1
    if excluded then row.excluded = row.excluded + 1 return end
    if estimate == "review" then row.review = row.review + 1 return end
    local labeled = estimate == "clear" or estimate == "possible"
    if labeled then row.positive = row.positive + 1 end
    if estimate == "clear" then
        row.clear = row.clear + 1
        if not actual then row.falseClear = row.falseClear + 1 end
    end
    if actual then
        row.actualGain = row.actualGain + 1
        if labeled then row.trueGain = row.trueGain + 1 else row.missed = row.missed + 1 end
    elseif midpoint then row.falseMidpoint = row.falseMidpoint + 1 end
end

for _, class in ipairs({ 1, 2, 3, 4, 5, 7, 8, 9, 11 }) do
    for _, level in ipairs({ 5, 10, 15, 20, 25, 30, 35, 40, 50, 60 }) do
        for slot, kind in ipairs(model.SourceType) do
            local population, items = {}, {}
            for _, item in ipairs(model.Items(kind)) do
                if model.Eligible(item, class, level, nil, slot) then
                    model.Scores(item, class, 0, function(score, suffix)
                        items[#items + 1] = { score = score, suffix = suffix, binding = item.binding, complex = item.complex }
                        population[score] = true
                    end)
                end
            end
            if #items > 1 then
                table.sort(items, function(a, b) return a.score < b.score end)
                local intervals, codes = {}, {}
                for bits = 4, 6 do intervals[bits], codes[bits] = model.BuildRanges(population, bits) end
                for i = 1, 20 do
                    local index = Random(#items)
                    local base = items[index]
                    local chosen = i % 2 == 0 and Random(#items) or math.min(index + 3, #items)
                    local drop = items[chosen]
                    local baseScore = i % 17 == 0 and 0 or base.score
                    local bound = i % 13 == 0 or drop.binding == 1
                    local review = not bound and (i % 19 == 0 or base.complex or drop.complex or drop.binding < 0)
                    local actual = drop.score > baseScore
                    local strata = { "total", "class-" .. class, "level-" .. level, "slot-" .. slot,
                        drop.suffix == 0 and "base" or "rolled", "binding-" .. drop.binding,
                        math.abs(drop.score - baseScore) <= 20 and "small" or "large" }
                    for bits = 4, 6 do
                        local band = baseScore == 0 and { min = 0, max = 0 } or intervals[bits][codes[bits][baseScore]]
                        local estimated = review and "review" or model.Compare(drop.score, band)
                        local midpoint = band and drop.score > (band.min + band.max) / 2
                        for _, stratum in ipairs(strata) do Update(bits, stratum, actual, estimated, midpoint, bound) end
                    end
                end
            end
        end
    end
end
local keys = {}
for key in pairs(results) do keys[#keys + 1] = key end
table.sort(keys)
print("bits,stratum,samples,confirmed_score_gains,clear_calls,precision_clear,recall_possible_or_clear,false_clear,missed_gains,review,excluded,midpoint_false_clear")
for _, key in ipairs(keys) do
    local row = results[key]
    assert(row.falseClear == 0)
    print(("%s,%d,%d,%d,%.2f%%,%.2f%%,%d,%d,%d,%d,%d"):format(key, row.n, row.actualGain, row.clear,
        row.clear > 0 and 100 * (row.clear - row.falseClear) / row.clear or 0,
        row.actualGain > 0 and 100 * row.trueGain / row.actualGain or 0, row.falseClear, row.missed,
        row.review, row.excluded, row.falseMidpoint))
end
