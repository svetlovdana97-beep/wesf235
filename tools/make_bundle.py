"""Собирает src/shared/*.luau и tests/specs/*.luau в один запускаемый файл для luau.exe.

Модули в src/ написаны для Roblox (require(script.Parent.X), --!nonstrict), поэтому
здесь мы подменяем `script` и `require` на шимы: script.Parent.Config -> "Config",
require("Config") -> ленивая загрузка из встроенных исходников.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SHARED = ROOT / "src" / "shared"
SPECS = ROOT / "tests" / "specs"
OUT = ROOT / "tests" / "_bundle.luau"


def long_string(text: str) -> str:
    for level in range(0, 8):
        close = "]" + "=" * level + "]"
        if close not in text:
            return "[" + "=" * level + "[" + text + close
    raise ValueError("не удалось подобрать long-bracket")


def main() -> int:
    modules = sorted(SHARED.glob("*.luau"))
    specs = sorted(SPECS.glob("*.luau"))
    if not modules:
        print("нет модулей в src/shared", file=sys.stderr)
        return 1

    lines = []
    lines.append("-- СГЕНЕРИРОВАНО tools/make_bundle.py, не редактировать.")
    lines.append("local SOURCES = {")
    for path in modules:
        lines.append(f'\t["{path.stem}"] = {long_string(path.read_text(encoding="utf-8"))},')
    lines.append("}")
    lines.append("local SPECS = {")
    for path in specs:
        lines.append(f'\t{{ name = "{path.stem}", src = {long_string(path.read_text(encoding="utf-8"))} }},')
    lines.append("}")
    lines.append(
        r"""
local cache = {}
local loading = {}

local function requireImpl(name)
	if type(name) ~= "string" then
		error("require: ожидалась строка, получено " .. typeof(name), 2)
	end
	if cache[name] ~= nil then
		return cache[name]
	end
	if loading[name] then
		error("циклическая зависимость: " .. name, 2)
	end
	local src = SOURCES[name]
	if not src then
		error("модуль не найден: " .. tostring(name), 2)
	end
	loading[name] = true
	local chunk = assert(loadstring("return function(script, require)\n" .. src .. "\nend", "=" .. name))
	local fn = chunk()
	local parentShim = setmetatable({}, {
		__index = function(_, key)
			return key
		end,
	})
	local module = fn({ Parent = parentShim, Name = name }, requireImpl)
	loading[name] = nil
	cache[name] = module
	return module
end

local T = {}
T.require = requireImpl
T.results = { passed = 0, failed = 0, failures = {} }

function T.test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		T.results.passed = T.results.passed + 1
		print(string.format("  ok   %s", name))
	else
		T.results.failed = T.results.failed + 1
		table.insert(T.results.failures, string.format("%s: %s", name, tostring(err)))
		print(string.format("  FAIL %s\n       %s", name, tostring(err)))
	end
end

function T.eq(actual, expected, label)
	if actual ~= expected then
		error(string.format("%s: ожидалось %s, получено %s", label or "eq", tostring(expected), tostring(actual)), 2)
	end
end

function T.near(actual, expected, tolerance, label)
	tolerance = tolerance or 1e-9
	if type(actual) ~= "number" or math.abs(actual - expected) > tolerance then
		error(string.format("%s: ожидалось %.12f, получено %s", label or "near", expected, tostring(actual)), 2)
	end
end

function T.ok(value, label)
	if not value then
		error((label or "ok") .. ": условие ложно", 2)
	end
end

function T.fail(message)
	error(message, 2)
end

local failures = 0
for _, spec in ipairs(SPECS) do
	print("== " .. spec.name .. " ==")
	local chunk = assert(loadstring(spec.src, "=" .. spec.name))
	local ok, body = pcall(chunk)
	if not ok then
		failures = failures + 1
		print("  FAIL (спек не загрузился): " .. tostring(body))
	elseif type(body) == "function" then
		local ran, err = pcall(body, T)
		if not ran then
			failures = failures + 1
			print("  FAIL (спек упал): " .. tostring(err))
		end
	else
		local ran, err = pcall(chunk)
		if not ran then
			failures = failures + 1
			print("  FAIL (спек упал): " .. tostring(err))
		end
	end
end

print("")
print(string.format("ИТОГО: %d ok, %d fail", T.results.passed, T.results.failed + failures))
for _, message in ipairs(T.results.failures) do
	print("  - " .. message)
end
if T.results.failed + failures > 0 then
	error("тесты провалены")
end
"""
    )
    OUT.write_text("\n".join(lines), encoding="utf-8")
    print(f"собрано: {OUT} ({len(modules)} модулей, {len(specs)} спек)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
