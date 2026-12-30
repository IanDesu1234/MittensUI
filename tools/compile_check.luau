--!strict
--[[
    tools/compile_check.luau — Luau syntax gate for the shipped UI sources.

    Run with Lune (0.10+):
        lune run tools/compile_check.luau
        lune run tools/compile_check.luau -- Rayfield.luau Example.luau

    Every path is compiled with Lune's bundled Luau compiler. A file that fails
    to parse prints file:line:col plus the compiler message and the process
    exits 1. Nothing is executed, so no Roblox globals are required.
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

local DEFAULT_TARGETS = { "MittensUI.luau", "Example.luau" }
local UTF8_BOM = "\239\187\191"

local function fail(message: string): ()
    -- Lune 0.10 exposes print/warn; there is no process.stderr handle.
    warn("compile-check: FAIL " .. message)
end

local function stripBom(source: string): (string, boolean)
    if string.sub(source, 1, #UTF8_BOM) == UTF8_BOM then
        return string.sub(source, #UTF8_BOM + 1), true
    end
    return source, false
end

-- Lune forwards the `--` separator (and its own script path in some versions);
-- keep only real file arguments after it.
local cliArgs = {}
for _, arg in ipairs(process.args) do
    if arg ~= "--" and not string.match(arg, "compile_check%.luau$") then
        table.insert(cliArgs, arg)
    end
end

local targets = if #cliArgs > 0 then cliArgs else DEFAULT_TARGETS
local failed = 0

for _, path in ipairs(targets) do
    if not fs.isFile(path) then
        fail(string.format("%s: missing file", path))
        failed += 1
        continue
    end

    local raw = fs.readFile(path)
    if #raw == 0 then
        fail(string.format("%s: empty file", path))
        failed += 1
        continue
    end

    local source, hadBom = stripBom(raw)
    local ok, result = pcall(function()
        return luau.compile(source, {
            optimizationLevel = 1,
            coverageLevel = 0,
            debugLevel = 1,
        })
    end)

    if not ok then
        local message = tostring(result)
        local firstLine = string.match(message, "^[^\n]*") or message
        fail(string.format("%s: %s", path, firstLine))
        failed += 1
        continue
    end

    if type(result) ~= "string" or #result == 0 then
        fail(string.format("%s: compiler returned no bytecode", path))
        failed += 1
        continue
    end

    local note = if hadBom then " (UTF-8 BOM stripped)" else ""
    print(string.format("compile-check: ok %s — %d bytes source, %d bytes bytecode%s", path, #source, #result, note))
end

if failed > 0 then
    print(string.format("compile-check: %d of %d file(s) failed to compile", failed, #targets))
    process.exit(1)
end

print(string.format("compile-check: all %d file(s) compiled clean", #targets))
