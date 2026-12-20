"""Статическая проверка интеграции FortBattle-проекта (без Roblox Studio).

Ловит самые частые проблемы параллельной разработки:
  * сервис в Router/Services/init, для которого нет файла;
  * метод сервиса, который Router зовёт, но в модуле его нет;
  * экран, который подключает Navigation, но файла нет;
  * запрещённые API/паттерны (wait, rbxassetid, HttpService, --!strict);
  * нечистые shared-модули (game/Instance в src/shared);
  * отсутствие --!nonstrict.

Запуск: python tools/verify_contracts.py
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
ERRORS: list[str] = []
WARNINGS: list[str] = []


def read(path: pathlib.Path) -> str:
    return path.read_text(encoding="utf-8")


def strip_comments(text: str) -> str:
    """Убираем комментарии, чтобы не ловить слова вроде rbxassetid в пояснениях."""
    text = re.sub(r"--\[\[.*?\]\]", "", text, flags=re.S)
    text = re.sub(r"--[^\n]*", "", text)
    return text


def error(message: str) -> None:
    ERRORS.append(message)


def warn(message: str) -> None:
    WARNINGS.append(message)


def check_services() -> None:
    services_dir = SRC / "server" / "Services"
    registry = services_dir / "init.luau"
    if not registry.exists():
        error("нет src/server/Services/init.luau")
        return
    text = read(registry)
    listed = re.findall(r'Services\.(\w+)\s*=\s*require\(script:WaitForChild\("(\w+)"\)\)', text)
    if not listed:
        error("Services/init.luau: не найдено ни одного require")
    for name, target in listed:
        path = services_dir / f"{target}.luau"
        if not path.exists():
            error(f"Services/init.luau: {name} -> нет файла Services/{target}.luau")

    # Какой сервис Router реально использует
    router = read(SRC / "server" / "Router.luau")
    used = set(re.findall(r"ctx\.(\w+)\.(\w+)\(", router))
    declared = {name for name, _ in listed}
    for service, method in sorted(used):
        if service in {"Config", "Formulas", "Items", "Cases", "Net", "Remotes"}:
            continue
        if service not in declared:
            error(f"Router.luau вызывает ctx.{service}.{method}, но сервиса {service} нет в Services/init.luau")
            continue
        path = services_dir / f"{service}.luau"
        if not path.exists():
            error(f"Router.luau: нет файла Services/{service}.luau")
            continue
        source = read(path)
        if not re.search(rf"function\s+{service}\.{method}\s*\(", source) and not re.search(
            rf"{service}\.{method}\s*=", source
        ):
            error(f"Router.luau: {service}.{method} не найден в Services/{service}.luau")


def check_actions() -> None:
    net = read(SRC / "shared" / "Net.luau")
    block = re.search(r"Net\.Actions\s*=\s*{(.*?)}", net, re.S)
    defined = set(re.findall(r'(\w+)\s*=\s*"(\w+)"', block.group(1) if block else ""))
    action_names = {value for _, value in defined}
    router = read(SRC / "server" / "Router.luau")
    used = set(re.findall(r"Net\.Actions\.(\w+)", router))
    for name in sorted(used):
        if name not in {key for key, _ in defined}:
            error(f"Router.luau использует Net.Actions.{name}, которого нет в Net.luau")
    # Каждому действию должен соответствовать обработчик ACTIONS[Net.Actions.X]
    handlers = set(re.findall(r"\[Net\.Actions\.(\w+)\]", router))
    for name in sorted(used):
        if name not in handlers:
            error(f"Net.Actions.{name} объявлен, но Router не имеет обработчика")
    if len({key for key, _ in defined}) != len(handlers):
        warn(f"в Net.Actions {len(defined)} действий, Router обрабатывает {len(handlers)}")


def check_screens() -> None:
    nav = SRC / "client" / "Navigation.luau"
    if not nav.exists():
        error("нет src/client/Navigation.luau")
        return
    text = read(nav)
    # Модуль Navigation лежит внутри LocalScript, поэтому экраны берутся
    # либо как script.Parent.Screens.X, либо через ClientRoot:WaitForChild("Screens").X
    screens = set(re.findall(r'(?:script\.Screens|Screens)\s*[.:]\s*(\w+)', text))
    screen_files = {path.stem for path in (SRC / "client" / "Screens").glob("*.luau")}
    if not screens:
        error("Navigation.luau не подключает экраны из папки Screens")
    for name in sorted(screens):
        if name not in screen_files:
            error(f"Navigation.luau: нет файла Screens/{name}.luau")
    for screen_id in ["home", "cases", "upgrade", "wheel", "battles", "contracts", "miner", "cards", "profile"]:
        if f'"{screen_id}"' not in text and f"'{screen_id}'" not in text:
            warn(f"Navigation.luau не упоминает экран {screen_id}")


def check_patterns() -> None:
    forbidden = [
        (r"(?<![.\w])wait\s*\(", "использование wait() вместо task.wait"),
        (r"rbxassetid", "ассет rbxassetid (в проекте только процедурный арт)"),
        (r"HttpService", "HttpService"),
        (r"--!strict", "--!strict (в проекте используется --!nonstrict)"),
    ]
    for path in sorted(SRC.rglob("*.luau")):
        raw = read(path)
        text = strip_comments(raw)
        rel = path.relative_to(ROOT)
        for pattern, description in forbidden:
            for match in re.finditer(pattern, text):
                line = text[: match.start()].count("\n") + 1
                error(f"{rel}:{line}: {description}")
        if not raw.lstrip().startswith("--!nonstrict"):
            warn(f"{rel}: нет --!nonstrict в начале файла")
    # shared должен быть чистым (без Roblox API) — так его можно гонять тестами
    for path in sorted((SRC / "shared").glob("*.luau")):
        text = strip_comments(read(path))
        for pattern, description in [
            (r"\bgame\s*:", "game: в shared"),
            (r"Instance\.new", "Instance.new в shared"),
            (r"Color3\.", "Color3 в shared"),
            (r"Enum\.", "Enum в shared"),
            (r"\btask\.", "task в shared"),
        ]:
            if re.search(pattern, text):
                error(f"{path.relative_to(ROOT)}: {description} (shared-модули должны быть чистыми)")


def check_required_files() -> None:
    required = [
        "default.project.json",
        "README.md",
        "docs/GAME_DESIGN.md",
        "docs/ARCHITECTURE.md",
        "src/server/init.server.luau",
        "src/server/Router.luau",
        "src/server/Lobby.luau",
        "src/client/init.client.luau",
        "src/client/Store.luau",
        "src/client/Ui/Theme.luau",
        "src/client/Ui/Util.luau",
        "src/client/Ui/Art.luau",
        "src/client/Ui/Notice.luau",
        "src/client/Ui/Topbar.luau",
        "src/client/Navigation.luau",
        "src/client/Anim.luau",
    ]
    for name in required:
        if not (ROOT / name).exists():
            error(f"нет файла {name}")


def main() -> int:
    check_required_files()
    check_services()
    check_actions()
    check_screens()
    check_patterns()

    luau_files = sorted(SRC.rglob("*.luau"))
    print(f"файлов Luau: {len(luau_files)}")
    for path in luau_files:
        size = path.stat().st_size
        print(f"  {size:>7}  {path.relative_to(ROOT)}")

    print()
    for message in WARNINGS:
        print(f"WARN  {message}")
    print()
    if ERRORS:
        for message in ERRORS:
            print(f"FAIL  {message}")
        print(f"\nОШИБОК: {len(ERRORS)}")
        return 1
    print(f"Контракты в порядке (предупреждений: {len(WARNINGS)})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
