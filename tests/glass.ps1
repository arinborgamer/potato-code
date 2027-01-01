# Exercise the profile lifecycle in an isolated Windows Terminal fragments folder.
#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$original = $env:LOCALAPPDATA
$root = Join-Path ([IO.Path]::GetTempPath()) ('Potato Glass ' + [guid]::NewGuid().ToString('N'))
try {
    $env:LOCALAPPDATA = [IO.Directory]::CreateDirectory($root).FullName
    $installer = Join-Path $root 'glass.ps1'
    $exe = Join-Path $root 'potato-code.exe'
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\glass.ps1') -Destination $installer
    [IO.File]::WriteAllText($exe, '')
    $file = Join-Path $root 'Microsoft\Windows Terminal\Fragments\PotatoCode\PotatoGlass.json'
    & $installer | Out-Null
    $item = (Get-Content -Raw -LiteralPath $file | ConvertFrom-Json).profiles[0]
    if ($item.commandline -cne ('"' + $exe + '" --provider ollama --color') -or
        !$item.useAcrylic -or $item.opacity -ne 84) { throw 'Invalid default profile' }
    & $installer -Opacity 91 | Out-Null
    $updated = (Get-Content -Raw -LiteralPath $file | ConvertFrom-Json).profiles[0]
    if ($updated.guid -ne $item.guid -or $updated.opacity -ne 91) { throw 'Profile update failed' }
    & $installer -Remove | Out-Null
    & $installer -Remove | Out-Null
    if (Test-Path -LiteralPath $file) { throw 'Removal failed' }
    [IO.File]::WriteAllText($file, '{"profiles":[{"guid":"someone-else"}]}')
    $blocked = $false
    try { & $installer -Remove } catch { $blocked = $_.Exception.Message -like 'Unrecognized profile*' }
    if (!$blocked -or !(Test-Path -LiteralPath $file)) { throw 'Unrelated profile was not protected' }
    Write-Output 'PASS  Windows Terminal profile creation, quoting, update, removal and ownership'
} finally {
    $env:LOCALAPPDATA = $original
    if ((Test-Path -LiteralPath $root) -and (Resolve-Path -LiteralPath $root).Path -eq [IO.Path]::GetFullPath($root)) {
        Remove-Item -LiteralPath $root -Recurse -Force
    }
}
