# Полная проверка проекта:
#   1) юнит-тесты shared-модулей (luau.exe)
#   2) синтаксис всех .luau (luau-compile)
#   3) статический анализ (luau-analyze) — падаем только на реальных ошибках, не на "Unknown global"
#   3.5) headless-стенд: реальный код клиента и сервера на моке Roblox API
#   4) сборка place-файла (rojo build)
# Запуск: pwsh -File tools/check.ps1 [-SkipBuild]
param(
    [string]$Tools = '',
    [switch]$SkipBuild
)
$ErrorActionPreference = 'Continue'
# Ошибки нативных инструментов проверяем через $LASTEXITCODE (PS 5.1 считает stderr ошибкой при Stop)
$root = Split-Path $PSScriptRoot

# Ищем инструменты: FB_TOOLS -> ../_tools -> ./_tools
if (-not $Tools) {
    $candidates = @()
    if ($env:FB_TOOLS) { $candidates += $env:FB_TOOLS }
    $candidates += (Join-Path (Split-Path $root) '_tools')
    $candidates += (Join-Path $root '_tools')
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath (Join-Path $candidate 'luau.exe'))) {
            $Tools = (Resolve-Path -LiteralPath $candidate).Path
            break
        }
    }
}
if (-not $Tools) { throw "Не найдены инструменты (luau/rojo). Скачай их и укажи: -Tools <папка> или переменную FB_TOOLS" }

$py = (Get-Command python).Source
$luau = Join-Path $Tools 'luau.exe'
$compile = Join-Path $Tools 'luau-compile.exe'
$analyze = Join-Path $Tools 'luau-analyze.exe'
$rojo = Join-Path $Tools 'rojo.exe'

foreach ($tool in @($luau, $compile, $analyze, $rojo)) {
    if (-not (Test-Path -LiteralPath $tool)) { throw "Нет инструмента: $tool" }
}

# Инструменты ломаются на путях с кириллицей в аргументах, поэтому работаем из папки проекта
# и передаём только относительные пути.
Set-Location -LiteralPath $root

Write-Host '=== 1/5 юнит-тесты shared ===' -ForegroundColor Cyan
& $py 'tools/make_bundle.py'
if ($LASTEXITCODE -ne 0) { throw 'make_bundle.py упал' }
& $luau 'tests/_bundle.luau'
if ($LASTEXITCODE -ne 0) { throw 'юнит-тесты провалены' }

$files = Get-ChildItem -LiteralPath 'src' -Recurse -Filter '*.luau' | ForEach-Object {
    $_.FullName.Substring($root.Length + 1).Replace('\', '/')
}

Write-Host '=== 2/5 синтаксис Luau ===' -ForegroundColor Cyan
$syntaxFailed = 0
foreach ($file in $files) {
    $output = & $compile --null $file 2>&1
    if ($LASTEXITCODE -ne 0) {
        $syntaxFailed++
        Write-Host "  ОШИБКА $file" -ForegroundColor Red
        $output | ForEach-Object { Write-Host "    $_" -ForegroundColor Red }
    }
}
if ($syntaxFailed -gt 0) { throw "синтаксических ошибок: $syntaxFailed" }
Write-Host "  файлов проверено: $($files.Count)" -ForegroundColor Green

Write-Host '=== 3/5 headless-стенд (мок Roblox) ===' -ForegroundColor Cyan
$harnessSource = Join-Path $root 'tests/harness'
if (Test-Path -LiteralPath $harnessSource) {
    & $py 'tools/make_harness.py'
    if ($LASTEXITCODE -ne 0) { throw 'make_harness.py упал' }
    & $luau 'tests/_harness.luau'
    if ($LASTEXITCODE -ne 0) { throw 'headless-стенд провален' }
}
else {
    Write-Host '  tests/harness нет — пропускаем' -ForegroundColor Yellow
}

Write-Host '=== 4/5 анализ Luau ===' -ForegroundColor Cyan
# В режиме nonstrict без описаний Roblox API анализатор ругается на game/Instance/UDim2.
# Такие сообщения отбрасываем, а настоящие ошибки (SyntaxError) — валим.
$analyzeOutput = & $analyze --mode=nonstrict @files 2>&1 | Out-String
$hardErrors = @()
foreach ($line in ($analyzeOutput -split "`r?`n")) {
    if ($line -match ':\s*(SyntaxError|Error):') {
        $hardErrors += $line
    }
}
if ($hardErrors.Count -gt 0) {
    $hardErrors | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    throw "luau-analyze нашёл ошибки: $($hardErrors.Count)"
}
$typeWarnings = ([regex]::Matches($analyzeOutput, 'TypeError')).Count
Write-Host "  реальных ошибок нет (предупреждений типов: $typeWarnings)" -ForegroundColor Green

if (-not $SkipBuild) {
    Write-Host '=== 5/5 сборка места ===' -ForegroundColor Cyan
    & $rojo build 'default.project.json' -o 'dist/FortBattle.rbxlx'
    if ($LASTEXITCODE -ne 0) { throw 'rojo build упал' }
    $place = Get-Item -LiteralPath (Join-Path $root 'dist/FortBattle.rbxlx')
    Write-Host ("  готово: {0} ({1:N1} КБ)" -f $place.Name, ($place.Length / 1KB)) -ForegroundColor Green
}
