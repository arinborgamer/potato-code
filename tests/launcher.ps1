# Windows argument regression. A disposable console program records the actual
# argv delivered by cmd.exe without opening any windows during CI.
#Requires -Version 7.2
$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'Run the launcher check on Windows.' }
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$root = Join-Path ([IO.Path]::GetTempPath()) ('Potato Code launch ' + [Guid]::NewGuid().ToString('N'))
$app = Join-Path $root 'Potato Code'
$bin = Join-Path $root 'Microsoft\WindowsApps'
$source = Join-Path $root 'capture.cs'
$terminal = Join-Path $bin 'wt.exe'
$launcher = Join-Path $app 'Potato Code.cmd'
$exe = Join-Path $app 'potato-code.exe'
try {
    [void][IO.Directory]::CreateDirectory($app)
    [void][IO.Directory]::CreateDirectory($bin)
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot '..\Potato Code.cmd') -Destination $launcher
    [IO.File]::WriteAllText($exe, '')
    [IO.File]::WriteAllText($source, 'class Capture { static void Main(string[] args) { foreach (var arg in args) System.Console.WriteLine(arg); } }')
    & $compiler /nologo "/out:$terminal" $source
    if ($LASTEXITCODE -ne 0) { throw 'Unable to compile argument recorder' }
    $info = [Diagnostics.ProcessStartInfo]::new($env:ComSpec)
    $info.WorkingDirectory = $app
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardInput = $true
    $info.Environment['LOCALAPPDATA'] = $root
    $info.Arguments = '/d /c "Potato Code.cmd"'
    $process = [Diagnostics.Process]::Start($info)
    try {
        $process.StandardInput.Close()
        if (!$process.WaitForExit(8000)) { $process.Kill($true); throw 'Launcher stalled' }
        $actual = $process.StandardOutput.ReadToEnd().TrimEnd() -split '\r?\n'
        $expected = @('-w','new','new-tab','--title','Potato Code','--suppressApplicationTitle','-d',"$app\.",$exe,'--provider','ollama')
        if ($process.ExitCode -or ($actual -join '|') -cne ($expected -join '|')) { throw "Unexpected arguments $actual" }
        'PASS Windows Terminal receives the title, directory and executable as separate intact arguments'
    } finally { $process.Dispose() }
} finally {
    foreach ($file in @($source,$launcher,$exe,$terminal)) { [IO.File]::Delete($file) }
    foreach ($folder in @($bin,(Split-Path $bin -Parent),$app,$root)) {
        if ([IO.Directory]::Exists($folder)) { [IO.Directory]::Delete($folder,$false) }
    }
}
