local N = {}

N.GROUPS = {
    {
        id = "overview", title = "Overview", icon = "house", pages = {
            { id = "home", title = "Overview", icon = "house", text = "What runs right now and what still needs you." },
            { id = "statistics", title = "Statistics", icon = "trending-up", text = "Your maps, your loot and what an hour is worth." },
        },
    },
    {
        id = "fight", title = "Fight", icon = "swords", pages = {
            { id = "skills", title = "Skills", icon = "sparkles", text = "Which skills are cast, in which order and when." },
            { id = "targets", title = "Targets", icon = "crosshair", text = "Who is attacked first and from how far away." },
            { id = "safety", title = "Safety", icon = "shield", text = "What is dodged and how you stay alive." },
            { id = "flasks", title = "Flasks", icon = "flask-conical", text = "When your flasks are used." },
            { id = "orbwalker", title = "Orbwalker", icon = "move", text = "Walk with the mouse while your skills keep casting." },
        },
    },
    {
        id = "maps", title = "Maps", icon = "map", pages = {
            { id = "goal", title = "Goal", icon = "compass", text = "Where the bot goes on the Atlas." },
            { id = "inmap", title = "In the map", icon = "map", text = "What it does in a map and when it leaves." },
            { id = "waystones", title = "Waystones", icon = "layers", text = "Which waystones are used and how they are crafted." },
            { id = "tablets", title = "Tablets", icon = "boxes", text = "All tablet rules for every goal in one place." },
            { id = "content", title = "League content", icon = "puzzle", text = "Breach, Ritual, chests and everything else in a map." },
            { id = "ritualshop", title = "Ritual shop", icon = "coins", text = "What your tribute is spent on." },
            { id = "loot", title = "Loot", icon = "gem", text = "What is picked up." },
        },
    },
    {
        id = "town", title = "Town", icon = "store", pages = {
            { id = "stash", title = "Stash", icon = "package", text = "Your stash tabs and what goes where." },
            { id = "trade", title = "Sell and trade", icon = "shopping-cart", text = "Vendor, Merchant's Tab and Currency Exchange." },
            { id = "between", title = "Between maps", icon = "hourglass", text = "Small jobs in the hideout before the next map." },
        },
    },
    {
        id = "campaign", title = "Campaign", icon = "scroll-text", pages = {
            { id = "story", title = "Story", icon = "scroll-text", text = "Plays the campaign with a new character." },
            { id = "tree", title = "Passive tree", icon = "network", text = "Where your passive points go while leveling." },
        },
    },
    {
        id = "settings", title = "Settings", icon = "settings", pages = {
            { id = "controls", title = "Keys and screen", icon = "keyboard", text = "Every key and everything drawn over the game." },
            { id = "general", title = "General", icon = "sliders-horizontal", text = "Starting, breaks, order of work and the log." },
            { id = "profiles", title = "Profiles", icon = "user", text = "Keep separate settings for each character." },
        },
    },
}

N.page = "home"
N.LIST, N.BY_ID, N.GROUP_OF = {}, {}, {}
for _, g in ipairs(N.GROUPS) do
    for _, p in ipairs(g.pages) do
        N.LIST[#N.LIST + 1] = p
        N.BY_ID[p.id] = p
        N.GROUP_OF[p.id] = g
    end
end

local part = nil

function N.open(id, inner)
    if not N.BY_ID[id] then return false end
    N.page, part = id, inner
    return true
end

function N.part(id)
    if N.page ~= id then return nil end
    local p = part
    part = nil
    return p
end

return N
