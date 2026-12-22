local data = {}

return {
    set = function(key, value) data[key] = value end,
    get = function(key) return data[key] end,
}
