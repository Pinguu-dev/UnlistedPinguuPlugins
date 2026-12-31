local MAX_RUNS, MAX_RULES = 8, 12

local function keys_of(t)
    local out = {}
    for k, v in pairs(t or {}) do out[#out + 1] = tostring(k) .. "=" .. tostring(v) end
    table.sort(out)
    return table.concat(out, ",")
end

local function rules_of(cfg)
    local score = cfg.score and cfg.score.on and cfg.score
    return table.concat({
        cfg.goal, keys_of(cfg.want_mods), keys_of(cfg.banned), cfg.regex or "", tostring(cfg.want_count or ""),
        score and "points " .. score.min .. " " .. keys_of(score.weights) or keys_of(cfg.want_bonus),
    }, "/")
end

return function(data, cfg, save)
    local Stats = {}

    local function clear()
        data.runs, data.rules, data.order = {}, {}, {}
        data.total = { runs = 0, orbs = 0, ms = 0, done = 0, aside = 0 }
    end

    if not data.total then clear() end

    function Stats.odds()
        local key = rules_of(cfg)
        return data.rules[key] or { chaos = 0, chaos_items = 0, chaos_hits = 0, miss = 0, miss_saved = 0, good = 0, good_kept = 0, up = 0 }, key
    end

    local function bucket()
        local odds, key = Stats.odds()
        if not data.rules[key] then
            data.rules[key] = odds
            table.insert(data.order, key)
            if #data.order > MAX_RULES then data.rules[table.remove(data.order, 1)] = nil end
        end
        return odds
    end

    function Stats.chaos(first, hit)
        local o = bucket()
        o.chaos += 1
        if first then o.chaos_items += 1 end
        if hit then o.chaos_hits += 1 end
    end

    function Stats.vaal(before, after, up)
        local o = bucket()
        if before then
            o.good += 1
            if after then o.good_kept += 1 end
        else
            o.miss += 1
            if after then o.miss_saved += 1 end
        end
        if up then o.up += 1 end
    end

    function Stats.run(run, ms)
        if run.orbs == 0 or ms <= 0 then return end
        table.insert(data.runs, 1, { orbs = run.orbs, ms = ms, done = run.done, aside = run.aside, answer = run.answer / run.orbs, lost = run.lost })
        data.runs[MAX_RUNS + 1] = nil
        local t = data.total
        t.runs += 1
        t.orbs += run.orbs
        t.ms += ms
        t.done += run.done
        t.aside += run.aside
        save()
    end

    Stats.keep = save

    function Stats.runs()
        return data.runs, data.total
    end

    function Stats.reset()
        clear()
        save()
    end

    return Stats
end
