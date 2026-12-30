-- Asset resolver (Bench Edition §8)
--   Library:_asset(key) -> image: string?   (single lookup; cached; never throws)
--   resolveAsset(key) -> (image: string?, tint: "none"|"accent"|"subtext")
--   createAssetImage(owner, parent, key, props, bind) -> ImageLabel?
-- Resolution order (DESIGN §8.3): Library.AssetOverrides[key] -> Assets/assets.json
-- entry (baked ASSET_MANIFEST with an executor-local overlay) -> getcustomasset on
-- (Library.AssetFolder or "Assets") .. "/" .. file -> nil (procedural fallback).
--==================================================================================

local ASSET_MANIFEST_PATH = "Assets/assets.json"

-- BEGIN ASSET_MANIFEST (generated from Assets/assets.json)
local ASSET_MANIFEST: { [string]: any } = {
    ["button_idle"] = { file = "button_idle.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "none" },
    ["button_hover"] = { file = "button_hover.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "none" },
    ["button_press"] = { file = "button_press.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "none" },
    ["button_accent_idle"] = { file = "button_accent_idle.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "accent" },
    ["button_accent_hover"] = { file = "button_accent_hover.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "accent" },
    ["button_accent_press"] = { file = "button_accent_press.png", w = 96, h = 40, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "accent" },
    ["tab_idle"] = { file = "tab_idle.png", w = 160, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["tab_hover"] = { file = "tab_hover.png", w = 160, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["tab_active"] = { file = "tab_active.png", w = 160, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["tile_idle"] = { file = "tile_idle.png", w = 40, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["tile_hover"] = { file = "tile_hover.png", w = 40, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["tile_press"] = { file = "tile_press.png", w = 40, h = 40, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["field"] = { file = "field.png", w = 96, h = 36, slice = { l = 10, t = 10, r = 10, b = 10 }, tintable = true, tint = "none" },
    ["card"] = { file = "card.png", w = 96, h = 48, slice = { l = 12, t = 12, r = 12, b = 12 }, tintable = true, tint = "none" },
    ["toggle_track_off"] = { file = "toggle_track_off.png", w = 44, h = 22, slice = { l = 11, t = 11, r = 11, b = 11 }, tintable = true, tint = "none" },
    ["toggle_track_on"] = { file = "toggle_track_on.png", w = 44, h = 22, slice = { l = 11, t = 11, r = 11, b = 11 }, tintable = true, tint = "none" },
    ["toggle_knob"] = { file = "toggle_knob.png", w = 20, h = 20, slice = nil, tintable = true, tint = "none" },
    ["slider_thumb"] = { file = "slider_thumb.png", w = 14, h = 24, slice = nil, tintable = true, tint = "none" },
    ["logo"] = { file = "logo.png", w = 64, h = 64, slice = nil, tintable = true, tint = "accent" },
    ["settings"] = { file = "icons/settings.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["gear"] = { file = "icons/gear.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["home"] = { file = "icons/home.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["user"] = { file = "icons/user.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["users"] = { file = "icons/users.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["shield"] = { file = "icons/shield.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["lock"] = { file = "icons/lock.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["key"] = { file = "icons/key.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["zap"] = { file = "icons/zap.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["bolt"] = { file = "icons/bolt.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["star"] = { file = "icons/star.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["terminal"] = { file = "icons/terminal.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["console"] = { file = "icons/console.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["sliders"] = { file = "icons/sliders.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["menu"] = { file = "icons/menu.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["package"] = { file = "icons/package.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["box"] = { file = "icons/box.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["search"] = { file = "icons/search.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["close"] = { file = "icons/close.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["x"] = { file = "icons/x.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["minimize"] = { file = "icons/minimize.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["minus"] = { file = "icons/minus.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["plus"] = { file = "icons/plus.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["check"] = { file = "icons/check.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["copy"] = { file = "icons/copy.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["clipboard"] = { file = "icons/clipboard.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["discord"] = { file = "icons/discord.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["save"] = { file = "icons/save.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["folder"] = { file = "icons/folder.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["file"] = { file = "icons/file.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["refresh"] = { file = "icons/refresh.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["reload"] = { file = "icons/reload.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["info"] = { file = "icons/info.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["alert"] = { file = "icons/alert.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["warning"] = { file = "icons/warning.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["heart"] = { file = "icons/heart.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["flag"] = { file = "icons/flag.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["fire"] = { file = "icons/fire.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["sparkles"] = { file = "icons/sparkles.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["cpu"] = { file = "icons/cpu.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["database"] = { file = "icons/database.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["globe"] = { file = "icons/globe.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["eye"] = { file = "icons/eye.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["code"] = { file = "icons/code.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["wand"] = { file = "icons/wand.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["gamepad"] = { file = "icons/gamepad.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["music"] = { file = "icons/music.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["image"] = { file = "icons/image.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["sword"] = { file = "icons/sword.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["crown"] = { file = "icons/crown.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["gift"] = { file = "icons/gift.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["clock"] = { file = "icons/clock.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["trash"] = { file = "icons/trash.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["edit"] = { file = "icons/edit.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["link"] = { file = "icons/link.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["wifi"] = { file = "icons/wifi.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["circle"] = { file = "icons/circle.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["dot"] = { file = "icons/dot.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["chevron"] = { file = "icons/chevron.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["default"] = { file = "icons/default.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["chevron-down"] = { file = "icons/chevron-down.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["chevron-right"] = { file = "icons/chevron-right.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["chevron-up"] = { file = "icons/chevron-up.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["wrench"] = { file = "icons/wrench.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["hammer"] = { file = "icons/hammer.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["caliper"] = { file = "icons/caliper.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["screwdriver"] = { file = "icons/screwdriver.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["worklamp"] = { file = "icons/worklamp.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
    ["bench"] = { file = "icons/bench.png", w = 64, h = 64, slice = nil, tintable = true, tint = "subtext" },
}
-- END ASSET_MANIFEST

local ASSET_TINT_KEY: { [string]: string } = {
    accent = "Accent",
    text = "Text",
    subtext = "SubText",
}

local VALID_ASSET_TINTS: { [string]: boolean } = {
    none = true,
    accent = true,
    text = true,
    subtext = true,
}

local assetRuntimeLoaded = false
local assetSpecs: { [string]: any } = {}

local function normalizeAssetTint(tint: any): string
    if type(tint) == "string" and VALID_ASSET_TINTS[tint] then
        return tint
    end
    return "none"
end

local function mergeAssetSpec(base: any, extra: any, target: { [string]: any })
    if type(base) == "table" then
        for key, value in pairs(base) do
            target[key] = value
        end
    end
    if type(extra) == "table" then
        for key, value in pairs(extra) do
            if key ~= "source" then
                target[key] = value
            end
        end
    end
end

-- Baked manifest first, executor-local Assets/assets.json second (if readable).
local function loadAssetSpecs(): { [string]: any }
    if assetRuntimeLoaded then
        return assetSpecs
    end
    assetRuntimeLoaded = true
    local specs: { [string]: any } = {}
    for key, spec in pairs(ASSET_MANIFEST) do
        local merged = {}
        mergeAssetSpec(spec, nil, merged)
        specs[key] = merged
    end
    if type(readfile) == "function" then
        local ok, raw = pcall(readfile, ASSET_MANIFEST_PATH)
        if ok and type(raw) == "string" and raw ~= "" then
            local decodeOk, decoded = pcall(function()
                return HttpService:JSONDecode(raw)
            end)
            local incoming = decodeOk and type(decoded) == "table" and (decoded.assets or decoded.slots)
            if type(incoming) == "table" then
                for key, spec in pairs(incoming) do
                    if type(key) == "string" and type(spec) == "table" then
                        local merged = {}
                        mergeAssetSpec(specs[key], spec, merged)
                        specs[key] = merged
                    end
                end
            end
        end
    end
    assetSpecs = specs
    return specs
end

local function assetSpecFor(key: string): any
    local ok, spec = pcall(function()
        return loadAssetSpecs()[key]
    end)
    if ok and type(spec) == "table" then
        return spec
    end
    return nil
end

function Library:SetAssetFolder(path: string)
    if type(path) == "string" and path ~= "" then
        local trimmed = path:gsub("[/\\]+$", "")
        if trimmed ~= "" then
            self.AssetFolder = trimmed
            self._assetCache = {}
        end
    end
end

function Library:_asset(key: string): string?
    if type(key) ~= "string" or key == "" then
        return nil
    end

    -- 1. Caller override: Library.AssetOverrides[key] = { image = ... } or string/number.
    local overrideOk, override = pcall(function()
        if type(Library.AssetOverrides) ~= "table" then
            return nil
        end
        return Library.AssetOverrides[key]
    end)
    if overrideOk and override ~= nil then
        local image: any = override
        if type(override) == "table" then
            image = override.image or override.id or override.assetId
        end
        if type(image) == "number" then
            image = "rbxassetid://" .. tostring(image)
        end
        if type(image) == "string" and image ~= "" then
            return image
        end
    end

    self._assetCache = self._assetCache or {}
    local cache = self._assetCache
    if cache[key] ~= nil then
        return cache[key] or nil
    end

    local image: string? = nil
    local spec = assetSpecFor(key)
    local file = spec and spec.file or nil

    -- 2. Manifest entry with a direct assetId wins over the local file.
    if type(spec) == "table" then
        local assetId = spec.assetId
        if type(assetId) == "string" and assetId ~= "" then
            image = assetId
        elseif type(assetId) == "number" then
            image = "rbxassetid://" .. tostring(assetId)
        end
    end

    -- 3. getcustomasset((Library.AssetFolder or "Assets") .. "/" .. file), pcall-guarded.
    if not image and type(file) == "string" and file ~= "" and type(getcustomasset) == "function" then
        local ok, resolved = pcall(function()
            local folder = Library.AssetFolder or "Assets"
            return getcustomasset(folder .. "/" .. file)
        end)
        if ok and type(resolved) == "string" and resolved ~= "" then
            image = resolved
        end
    end

    cache[key] = image or false
    return image
end

local function assetTintOf(key: string): string
    local spec = assetSpecFor(key)
    if type(spec) == "table" then
        return normalizeAssetTint(spec.tint)
    end
    if key == "logo" or key:match("^button_accent_") then
        return "accent"
    end
    if type(spec) == "table" and type(spec.file) == "string" and spec.file:match("^icons/") then
        return "subtext"
    end
    return "none"
end

local function resolveAsset(key: string): (string?, string)
    local image = Library:_asset(key)
    return image, assetTintOf(key)
end

local function assetTintColor(tint: string): Color3
    local key = ASSET_TINT_KEY[tint]
    if key then
        local value = themeColor(key)
        if typeof(value) == "Color3" then
            return value
        end
    end
    return Color3.new(1, 1, 1)
end

-- Builds an ImageLabel for a manifest key, or nil when the key is unresolved.
-- bind: optional (instance, property, themeKey) binder so tinted art follows theme changes.
local function createAssetImage(owner: any, parent: Instance, key: string, props: { [string]: any }?, bind: ((Instance, string, string) -> any)?): Instance?
    local image, tint = resolveAsset(key)
    if not image then
        return nil
    end
    local base: { [string]: any } = {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Image = image,
        ImageColor3 = assetTintColor(tint),
        ImageTransparency = 0,
        ScaleType = Enum.ScaleType.Stretch,
    }
    local spec = assetSpecFor(key)
    local slice = type(spec) == "table" and spec.slice or nil
    if type(slice) == "table" then
        local l, t, r, b = tonumber(slice.l), tonumber(slice.t), tonumber(slice.r), tonumber(slice.b)
        if l and t and r and b then
            base.ScaleType = Enum.ScaleType.Slice
            base.SliceCenter = Rect.new(l, t, r, b)
            base.SliceScale = 1
        end
    end
    if props then
        for prop, value in pairs(props) do
            base[prop] = value
        end
    end
    local inst = owner:_new("ImageLabel", base, parent)
    local tintKey = ASSET_TINT_KEY[tint]
    if tintKey and bind then
        bind(inst, "ImageColor3", tintKey)
    end
    return inst
end

--==================================================================================
-- Icon glyphs (§8.4). Monochrome Unicode only — no emoji, no variation selectors.
-- Lucide-style names map to these glyphs; numeric / rbxassetid strings render as
-- ImageLabels; manifest icon keys win over the glyph when the asset pack resolves.
--==================================================================================

local ICON_GLYPHS: { [string]: string } = {
    settings = "⌘",
    gear = "⌘",
    home = "⌂",
    user = "◉",
    users = "◉",
    discord = "◉",
    eye = "◉",
    shield = "▢",
    lock = "⊘",
    key = "⊸",
    zap = "↯",
    bolt = "↯",
    star = "⋆",
    terminal = "▣",
    console = "▣",
    cpu = "▣",
    sliders = "≡",
    menu = "≡",
    package = "◈",
    box = "◈",
    gamepad = "◈",
    gift = "◈",
    search = "⌕",
    close = "×",
    x = "×",
    minimize = "—",
    minus = "—",
    plus = "+",
    check = "√",
    copy = "▤",
    clipboard = "▤",
    save = "▼",
    chevron = "▼",
    folder = "▥",
    file = "▥",
    database = "▥",
    refresh = "↺",
    reload = "↺",
    info = "ⓘ",
    alert = "!",
    warning = "!",
    heart = "ⓗ",
    flag = "◤",
    fire = "▲",
    sparkles = "◇",
    wand = "◇",
    globe = "◎",
    wifi = "◎",
    code = "‹›",
    music = "▷",
    image = "▦",
    sword = "†",
    crown = "▴",
    clock = "◷",
    trash = "⌫",
    edit = "⌁",
    link = "⇄",
    circle = "●",
    dot = "•",
    default = "◆",
}

local function isAssetIcon(icon: any): boolean
    if type(icon) == "number" then
        return true
    end
    if type(icon) == "string" then
        return icon:match("^%d+$") ~= nil or icon:match("^rbxassetid://%d+") ~= nil or icon:match("^rbxasset://") ~= nil
    end
    return false
end

local function normalizeAsset(icon: any): string
    if type(icon) == "number" then
        return "rbxassetid://" .. tostring(icon)
    end
    local text = tostring(icon)
    if text:match("^%d+$") then
        return "rbxassetid://" .. text
    end
    return text
end

-- Common Rayfield / Lucide icon names that are not MittensUI keys, mapped to
-- the closest built-in glyph so legacy tabs and buttons never fall back to ◆.
local ICON_ALIASES: { [string]: string } = {
    house = "home",
    bot = "cpu",
    ["shopping-cart"] = "package",
    ["shopping-bag"] = "package",
    handshake = "link",
    leaf = "sparkles",
    sprout = "sparkles",
    tree = "sparkles",
    egg = "circle",
    ["circle-dollar-sign"] = "circle",
    ["dollar-sign"] = "crown",
    ["badge-dollar-sign"] = "crown",
    coins = "crown",
    layers = "box",
    shirt = "box",
    pawprint = "heart",
    cat = "heart",
    flame = "fire",
    pickaxe = "sword",
    keyround = "key",
    ["log-out"] = "link",
    ["arrow-right"] = "link",
    ["panel-top"] = "menu",
    ["circle-help"] = "info",
    ["message-circle"] = "globe",
    settings2 = "settings",
    user2 = "user",
    users2 = "users",
    ["file-text"] = "file",
    ["folder-open"] = "folder",
    ["refresh-cw"] = "refresh",
    ["rotate-cw"] = "refresh",
    ["trash-2"] = "trash",
    ["edit-3"] = "edit",
    ["slash"] = "close",
    ["x-circle"] = "close",
    ["check-circle"] = "check",
    ["map-pin"] = "globe",
    ["badge"] = "star",
}

local function glyphFor(icon: any): string
    if type(icon) == "string" and icon ~= "" then
        local lower = icon:lower()
        local mapped = ICON_ALIASES[icon] or ICON_ALIASES[lower] or lower
        local found = ICON_GLYPHS[mapped] or ICON_GLYPHS[lower]
        if found then
            return found
        end
    end
    return ICON_GLYPHS.default
end

-- Creates either an ImageLabel (asset icon) or a glyph TextLabel.
-- Returns: instance, isTextGlyph, tintKey ("Accent"|"Text"|"SubText"|nil)
local function createIcon(owner: any, parent: Instance, icon: any, size: number, props: { [string]: any }?)
    local base: { [string]: any } = {
        BackgroundTransparency = 1,
        Size = UDim2.fromOffset(size, size),
        AnchorPoint = Vector2.new(0.5, 0.5),
    }
    if props then
        for key, value in pairs(props) do
            base[key] = value
        end
    end
    local assetImage: string? = nil
    local tintKey: string? = nil
    if isAssetIcon(icon) then
        assetImage = normalizeAsset(icon)
        base.ImageColor3 = Color3.new(1, 1, 1)
    elseif type(icon) == "string" and icon ~= "" then
        local slug = icon:lower()
        local resolved = Library:_asset(slug)
        if resolved then
            assetImage = resolved
            tintKey = ASSET_TINT_KEY[assetTintOf(slug)] or "SubText"
            base.ImageColor3 = themeColor(tintKey)
        end
    end
    if assetImage then
        base.Image = assetImage
        local image = owner:_new("ImageLabel", base, parent)
        return image, false, tintKey
    end
    base.Text = glyphFor(icon)
    base.TextColor3 = themeColor("SubText")
    base.FontFace = FONT_MED
    base.TextSize = math.floor(size * 0.8)
    base.TextXAlignment = Enum.TextXAlignment.Center
    base.TextYAlignment = Enum.TextYAlignment.Center
    local label = owner:_new("TextLabel", base, parent)
    return label, true, "SubText"
end
