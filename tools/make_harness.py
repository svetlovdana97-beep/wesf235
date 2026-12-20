"""Собирает headless-стенд: мок Roblox + все модули проекта + сценарии смоук-тестов.

Результат: tests/_harness.luau (запускать luau.exe из корня проекта).
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
HARNESS = ROOT / "tests" / "harness"
OUT = ROOT / "tests" / "_harness.luau"

HARNESS_FILES = ("mock_roblox", "client_smoke", "server_smoke", "server_bootstrap")
SCENARIOS = ("harness/client_smoke", "harness/server_smoke", "harness/server_bootstrap")

MAIN_CHUNK = r'''
local function getSource(id)
	return SOURCES[id]
end

local mockChunk = assert(loadstring(SOURCES["harness/mock"], "=mock"))
local setup = mockChunk()

local SCENARIOS = { "harness/client_smoke", "harness/server_smoke", "harness/server_bootstrap" }

local function installGlobals(harness)
	game = harness.env.game
	workspace = harness.env.workspace
	Instance = harness.env.Instance
	Enum = harness.env.Enum
	UDim = harness.env.UDim
	UDim2 = harness.env.UDim2
	Vector2 = harness.env.Vector2
	Vector3 = harness.env.Vector3
	Color3 = harness.env.Color3
	ColorSequence = harness.env.ColorSequence
	NumberSequence = harness.env.NumberSequence
	TweenInfo = harness.env.TweenInfo
	Rect = harness.env.Rect
	CFrame = harness.env.CFrame
	task = harness.env.task
	typeof = harness.env.typeof
	warn = harness.env.warn
	tick = harness.env.tick
	time = harness.env.time
	DateTime = harness.env.DateTime
	Random = harness.env.Random
end

local totalErrors = 0

for _, scenarioId in ipairs(SCENARIOS) do
	local harness = setup(LAYOUT, getSource)
	installGlobals(harness)

	-- Сценарий тоже получает мок-typeof (builtin typeof его игнорирует)
	local chunk = assert(loadstring("return function(typeof)\n" .. SOURCES[scenarioId] .. "\nend", "=" .. scenarioId))
	local scenario = chunk()(harness.env.typeof)

	print("")
	print("=== " .. scenarioId .. " ===")
	local okRun = harness.run(function()
		scenario(harness)
	end, 30000)

	-- Дожимаем фоновые задачи, чтобы проявились ошибки отложенного кода
	harness.pump(300)

	for _, warning in ipairs(harness.warnings) do
		print("WARN  " .. warning)
	end

	local errorCount = #harness.errors
	if errorCount > 0 then
		print("ОШИБКИ (" .. errorCount .. "):")
		for _, message in ipairs(harness.errors) do
			print("  - " .. message)
		end
	end
	print(string.format(
		"ИТОГО %s: %s, инстансов: %d, ошибок: %d",
		scenarioId,
		(okRun and errorCount == 0) and "OK" or "FAIL",
		#harness.registry,
		errorCount
	))
	totalErrors = totalErrors + errorCount
	if not okRun then
		totalErrors = totalErrors + 1
	end
end

print("")
if totalErrors > 0 then
	error("headless-стенд провален: ошибок " .. totalErrors)
end
print("headless-стенд: ВСЁ ЗЕЛЁНОЕ")
'''


def long_string(text: str) -> str:
    for level in range(0, 8):
        close = "]" + "=" * level + "]"
        if close not in text:
            return "[" + "=" * level + "[" + text + close
    raise ValueError("не удалось подобрать long-bracket")


def collect() -> tuple[dict[str, str], list[tuple[str, str, str]]]:
    modules: dict[str, str] = {}
    layout: list[tuple[str, str, str]] = []

    for path in sorted((SRC / "shared").glob("*.luau")):
        module_id = f"shared/{path.stem}"
        modules[module_id] = path.read_text(encoding="utf-8")
        layout.append((f"ReplicatedStorage.FortBattle.{path.stem}", module_id, "ModuleScript"))

    server_root = "ServerScriptService.FortBattle"
    init_server = SRC / "server" / "init.server.luau"
    if init_server.exists():
        modules["server/init.server"] = init_server.read_text(encoding="utf-8")
        layout.append((server_root, "server/init.server", "Script"))
    for path in sorted((SRC / "server").glob("*.luau")):
        if path.name == "init.server.luau":
            continue
        module_id = f"server/{path.stem}"
        modules[module_id] = path.read_text(encoding="utf-8")
        layout.append((f"{server_root}.{path.stem}", module_id, "ModuleScript"))
    services_init = SRC / "server" / "Services" / "init.luau"
    if services_init.exists():
        modules["server/Services"] = services_init.read_text(encoding="utf-8")
        layout.append((f"{server_root}.Services", "server/Services", "ModuleScript"))
    for path in sorted((SRC / "server" / "Services").glob("*.luau")):
        if path.name == "init.luau":
            continue
        module_id = f"server/Services/{path.stem}"
        modules[module_id] = path.read_text(encoding="utf-8")
        layout.append((f"{server_root}.Services.{path.stem}", module_id, "ModuleScript"))

    client_root = "StarterPlayerScripts.FortBattle"
    init_client = SRC / "client" / "init.client.luau"
    if init_client.exists():
        modules["client/init.client"] = init_client.read_text(encoding="utf-8")
        layout.append((client_root, "client/init.client", "LocalScript"))
    for path in sorted((SRC / "client").rglob("*.luau")):
        if path.name == "init.client.luau":
            continue
        relative = path.relative_to(SRC / "client").with_suffix("")
        module_id = "client/" + "/".join(relative.parts)
        modules[module_id] = path.read_text(encoding="utf-8")
        layout.append((f"{client_root}." + ".".join(relative.parts), module_id, "ModuleScript"))

    return modules, layout


def main() -> int:
    modules, layout = collect()
    for name in HARNESS_FILES:
        path = HARNESS / f"{name}.luau"
        if not path.exists():
            print(f"нет файла {path}", file=sys.stderr)
            return 1
        module_id = "harness/mock" if name == "mock_roblox" else f"harness/{name}"
        modules[module_id] = path.read_text(encoding="utf-8")

    lines: list[str] = ["-- СГЕНЕРИРОВАНО tools/make_harness.py, не редактировать."]
    lines.append("local SOURCES = {")
    for module_id, source in modules.items():
        lines.append(f'\t["{module_id}"] = {long_string(source)},')
    lines.append("}")
    lines.append("local LAYOUT = {")
    for path, module_id, class_name in layout:
        lines.append(f'\t{{ path = "{path}", id = "{module_id}", class = "{class_name}" }},')
    lines.append("}")
    lines.append(MAIN_CHUNK)

    OUT.write_text("\n".join(lines), encoding="utf-8")
    print(f"собрано: {OUT} ({len(modules)} модулей, {len(layout)} узлов)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
