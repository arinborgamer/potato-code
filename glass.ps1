#Requires -Version 5.1
# Install or remove this app's own Windows Terminal profile fragment.
[CmdletBinding()]
param([switch]$Remove, [ValidateRange(65,100)][int]$Opacity = 84)

$ErrorActionPreference = 'Stop'
if ([Environment]::OSVersion.Platform -ne 'Win32NT') { throw 'Potato Glass requires Windows Terminal.' }
$guid = '{f1c860f3-555f-46b3-b233-9aa24bf12d4b}'
$dir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\Fragments\PotatoCode'
$file = Join-Path $dir 'PotatoGlass.json'
$exists = Test-Path -LiteralPath $file
if ($exists) {
    $existing = Get-Content -LiteralPath $file -Raw -Encoding UTF8 | ConvertFrom-Json
    if (@($existing.profiles).Count -ne 1 -or $existing.profiles[0].guid -ne $guid) {
        throw "Unrecognized profile at $file. Please move it before installing Potato Glass."
    }
}
if ($Remove) {
    if ($exists) { Remove-Item -LiteralPath $file }
    Write-Output 'Potato Glass removed. Reopen Windows Terminal to refresh profiles.'
    return
}
$exe = Join-Path $PSScriptRoot 'potato-code.exe'
if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Keep glass.ps1 beside potato-code.exe.' }
$profileData = [ordered]@{
    guid = $guid
    name = 'Potato Glass'
    commandline = '"' + $exe + '" --provider ollama --color'
    startingDirectory = $PSScriptRoot
    tabTitle = 'Potato Glass'
    suppressApplicationTitle = $true
    background = '#101927'
    foreground = '#F2F5FC'
    selectionBackground = '#375571'
    cursorColor = '#FFCA6F'
    cursorShape = 'bar'
    tabColor = '#243D51'
    useAcrylic = $true
    opacity = $Opacity
    padding = '18, 14, 18, 12'
    font = @{ face = 'Cascadia Mono'; size = 12 }
    historySize = 10000
    scrollbarState = 'visible'
    environment = @{ TERM = 'xterm-256color' }
}
$json = @{ profiles = @($profileData) } | ConvertTo-Json -Depth 5
[void][IO.Directory]::CreateDirectory($dir)
$temp = Join-Path $dir ([guid]::NewGuid().ToString('N') + '.tmp')
try {
    [IO.File]::WriteAllText($temp, $json, [Text.UTF8Encoding]::new($false))
    if ($exists) {
        $backup = $temp + '.previous'
        [IO.File]::Replace($temp, $file, $backup)
        [IO.File]::Delete($backup)
    }
    else { [IO.File]::Move($temp, $file) }
} finally {
    if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
}
Write-Output 'Open Potato Glass in the Windows Terminal profile menu. Restart Terminal if needed.'
