local kit = core.ui.kit
local ENOUGH = 30
local CONFIRM_MS = 5000

local function percent(hits, all)
    return all > 0 and string.format("%.0f %%", hits / all * 100) or "-"
end

local function part(hits, all)
    return all > 0 and hits .. " of " .. all .. "  (" .. percent(hits, all) .. ")" or "Nothing yet"
end

local function per_second(orbs, ms)
    return string.format("%.1f", orbs * 1000 / math.max(1, ms))
end

local function duration(ms)
    local s = math.floor(ms / 1000 + 0.5)
    return s < 60 and s .. " s" or string.format("%d:%02d min", s // 60, s % 60)
end

return function(kinds)
    local Page, kind, sure_at = {}, 1, nil

    local function tiles(runs, total)
        local last = runs[1]
        local list = {
            { "Orbs per second, last run", last and per_second(last.orbs, last.ms) or "-" },
            { "Orbs per second, all runs", total.orbs > 0 and per_second(total.orbs, total.ms) or "-" },
            { "Server answer", last and string.format("%.0f", last.answer) or "-", last and "ms" or nil },
            { "Finished so far", total.done + total.aside },
        }
        kit.grid(#list, function(i) kit.stat(list[i][1], list[i][2], { unit = list[i][3] }) end, { min = 200 })
    end

    local function rough(n)
        if n > 0 and n < ENOUGH then kit.text("Only " .. n .. " so far, so this is still rough.", { muted = true }) end
    end

    local function chaos_card(o, recipe)
        kit.card("Chaos Orbs", function()
            kit.kv("Misses fixed", part(o.chaos_hits, o.chaos_items))
            kit.kv("Chance per orb", percent(o.chaos_hits, o.chaos))
            kit.kv("Orbs per fixed " .. recipe.one, o.chaos_hits > 0 and string.format("%.1f", o.chaos / o.chaos_hits) or "-")
            kit.kv("Orbs used", o.chaos)
            rough(o.chaos_items)
        end)
    end

    local function vaal_card(o)
        kit.card("Vaal Orbs", function()
            local n = o.miss + o.good
            kit.kv("Misses turned good", part(o.miss_saved, o.miss))
            kit.kv("Good ones stayed good", part(o.good_kept, o.good))
            kit.kv("Tier went up", part(o.up, n))
            kit.kv("Orbs used", n)
            rough(n)
        end)
    end

    local function runs_card(runs)
        kit.card("Last runs", function()
            if #runs == 0 then
                kit.empty("clock", "No runs yet", "Every run shows up here when it ends.")
                return
            end
            local rows = {}
            for i, r in ipairs(runs) do
                rows[i] = { duration(r.ms), r.orbs, per_second(r.orbs, r.ms), string.format("%.0f ms", r.answer), r.done, r.aside, { r.lost, r.lost > 0 and "warning" or "muted" } }
            end
            kit.table("runs", { "Time", "Orbs", "Per second", "Answer", "Good", "Misses", "No effect" }, rows)
        end)
    end

    function Page.draw()
        local names = {}
        for i, k in ipairs(kinds) do names[i] = k.title end
        local changed, i = kit.segmented("stats_kind", names, kind)
        if changed then kind, sure_at = i, nil end
        kit.space(6)
        local k = kinds[kind]
        local runs, total = k.stats.runs()
        local odds = k.stats.odds()
        tiles(runs, total)
        if k.recipe.blind then
            kit.columns({ 1, 1 }, function(c)
                if c == 1 then chaos_card(odds, k.recipe) else vaal_card(odds) end
            end)
        else
            chaos_card(odds, k.recipe)
        end
        kit.text("The Chaos and Vaal numbers belong to the goal and mods you have picked right now. Other settings have their own.", { muted = true })
        kit.space(4)
        runs_card(runs)
        local now = core.get_update_time()
        local asking = sure_at and now - sure_at < CONFIRM_MS
        if total.runs > 0 and kit.button(asking and "Yes, delete all numbers" or "Reset", { kind = asking and "danger" or "ghost", icon = "refresh-cw" }) then
            if asking then k.stats.reset() end
            sure_at = not asking and now or nil
        end
    end

    return Page
end
