#Requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateRange(3, 1000)][int]$Runs = 51,
    [string]$Binary = (Join-Path $PSScriptRoot 'potato-code.exe'),
    [string]$QwenRoot,
    [switch]$Save,
    [string]$ClaudeBinary
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'This benchmark uses Windows process memory counters.' }
$file = Get-Item -LiteralPath $Binary

function New-BenchProcess([string]$Executable, [string]$Directory, [string]$Entry) {
    $info = [Diagnostics.ProcessStartInfo]::new($Executable)
    if ($Entry) { $info.ArgumentList.Add($Entry) }
    $info.ArgumentList.Add('--version')
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.WorkingDirectory = $Directory
    $info.Environment.Clear()
    foreach ($name in @('SystemRoot','windir','Path','ComSpec','PATHEXT','NUMBER_OF_PROCESSORS','PROCESSOR_ARCHITECTURE')) {
        $info.Environment[$name] = [Environment]::GetEnvironmentVariable($name)
    }
    foreach ($name in @('TEMP','TMP','USERPROFILE','HOME','APPDATA','LOCALAPPDATA')) {
        $info.Environment[$name] = $Directory
    }
    $info.Environment['NO_COLOR'] = '1'
    $info.Environment['CI'] = 'true'
    $info
}

# A process this short can exit before Process.PeakWorkingSet64 refreshes.
# Hold the process handle until Windows has returned its high-water counter.
if (-not ('PotatoBench.Memory' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

namespace PotatoBench {
    public static class Memory {
        [StructLayout(LayoutKind.Sequential)]
        struct Counters {
            internal uint size, pageFaultCount;
            internal UIntPtr peakWorkingSet, workingSet, peakPaged, paged;
            internal UIntPtr peakNonpaged, nonpaged, pagefile, peakPagefile;
        }
        [DllImport("kernel32.dll", SetLastError = true)]
        static extern bool K32GetProcessMemoryInfo(SafeProcessHandle process,
            ref Counters counters, uint size);
        static ulong PeakBytes(SafeProcessHandle process) {
            var counters = new Counters();
            counters.size = (uint)Marshal.SizeOf(typeof(Counters));
            if (!K32GetProcessMemoryInfo(process, ref counters, counters.size))
                throw new Win32Exception(Marshal.GetLastWin32Error());
            return counters.peakWorkingSet.ToUInt64();
        }
        public static double Launch(ProcessStartInfo info, out ulong peak, out string version) {
            using (var process = new Process { StartInfo = info }) {
                var elapsed = Stopwatch.StartNew();
                if (!process.Start()) throw new InvalidOperationException("Could not launch the executable");
                if (!process.WaitForExit(10000)) {
                    process.Kill(true);
                    process.WaitForExit();
                    throw new TimeoutException("--version took over 10 seconds");
                }
                elapsed.Stop();
                peak = PeakBytes(process.SafeHandle);
                version = process.StandardOutput.ReadToEnd().Trim();
                if (process.ExitCode != 0 || version.Length == 0 || peak == 0)
                    throw new InvalidOperationException("Invalid sample: " + process.StandardError.ReadToEnd());
                return elapsed.Elapsed.TotalMilliseconds;
            }
        }
    }
}
'@
}

function Get-BenchSample([Diagnostics.ProcessStartInfo]$Info, [int]$Index) {
    [uint64]$peak = 0
    [string]$version = ''
    $ms = [PotatoBench.Memory]::Launch($Info, [ref]$peak, [ref]$version)
    $version = $version -replace ' \(Claude Code\)$', ''
    if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "Unexpected version output: $version" }
    [ordered]@{ run = $Index; version = $version; elapsed_ms = [Math]::Round($ms, 4); peak_working_set_bytes = $peak }
}

function Get-BenchReport($Samples, [IO.FileInfo]$Executable, [string]$Command, [long]$Bytes) {
    $versions = @($Samples | ForEach-Object { $_.version } | Sort-Object -Unique)
    if ($versions.Count -ne 1) { throw 'Binary version changed during measurement.' }
    $times = @($Samples | ForEach-Object { $_.elapsed_ms } | Sort-Object)
    $peaks = @($Samples | ForEach-Object { $_.peak_working_set_bytes } | Sort-Object)
    $mid = [int][Math]::Floor($Runs / 2)
    $median = if ($Runs % 2) { $times[$mid] } else { ($times[$mid - 1] + $times[$mid]) / 2 }
    $cpu = (Get-ItemPropertyValue 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -Name ProcessorNameString).Trim()
    $os = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name DisplayVersion,CurrentBuild,UBR
    foreach ($sample in $Samples) { $sample.Remove('version') }
    [ordered]@{
        sampled_utc = [DateTime]::UtcNow.ToString('o')
        binary = $Executable.Name
        version = $versions[0]
        sha256 = (Get-FileHash -LiteralPath $Executable.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
        size_bytes = $Bytes
        platform = "Windows $($os.DisplayVersion), build $($os.CurrentBuild).$($os.UBR), $([Runtime.InteropServices.RuntimeInformation]::OSArchitecture)"
        cpu = $cpu
        command = $Command
        methodology = 'Fresh process from Start through WaitForExit. Isolated empty workspace and profile, redirected output, no cache flush. PeakWorkingSetSize of the launched process from its retained handle.'
        interleaved = [bool]($QwenRoot -or $ClaudeBinary)
        runs = $Runs
        first_ms = $Samples[0].elapsed_ms
        median_ms = [Math]::Round($median, 4)
        p95_ms = $times[[int][Math]::Ceiling(0.95 * $Runs) - 1]
        max_peak_working_set_bytes = $peaks[-1]
        samples = $Samples
    }
}

$sandbox = Join-Path ([IO.Path]::GetTempPath()) ('potato-bench-' + [guid]::NewGuid().ToString('N'))
$potato = [Collections.Generic.List[object]]::new()
$claudeSamples = [Collections.Generic.List[object]]::new()
$qwen = [Collections.Generic.List[object]]::new()
try {
    $work = [IO.Directory]::CreateDirectory($sandbox).FullName
    $native = New-BenchProcess $file.FullName $work
    $clients = @(@{ Info = $native; Samples = $potato })
    if ($ClaudeBinary) {
        $claudeExe = Get-Item -LiteralPath $ClaudeBinary
        $clients += @{ Info = New-BenchProcess $claudeExe.FullName $work; Samples = $claudeSamples }
    }
    if ($QwenRoot) {
        $node = Get-Item -LiteralPath (Join-Path $QwenRoot 'node/node.exe')
        $entry = Get-Item -LiteralPath (Join-Path $QwenRoot 'lib/cli-entry.js')
        $reference = New-BenchProcess $node.FullName $work $entry.FullName
        $clients += @{ Info = $reference; Samples = $qwen }
        $bundle = Get-ChildItem -LiteralPath $QwenRoot -Recurse -File -Force | Measure-Object Length -Sum
    }
    # Rotate the first client each round so all versions share the same conditions.
    for ($i = 1; $i -le $Runs; $i++) {
        for ($j = 0; $j -lt $clients.Count; $j++) {
            $client = $clients[($i - 1 + $j) % $clients.Count]
            $client.Samples.Add((Get-BenchSample $client.Info $i))
        }
    }
} finally {
    if ([IO.Directory]::Exists($sandbox)) {
        $expected = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
        $actual = (Resolve-Path -LiteralPath $sandbox).Path
        if ([IO.Path]::GetDirectoryName($actual) -ne $expected.TrimEnd([IO.Path]::DirectorySeparatorChar) -or [IO.Path]::GetFileName($actual) -notmatch '^potato-bench-[0-9a-f]{32}$') { throw "Unexpected benchmark path" }
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}

$result = Get-BenchReport $potato $file "$($file.Name) --version" $file.Length
if ($ClaudeBinary) {
    $result.claude_code = Get-BenchReport $claudeSamples $claudeExe "$($claudeExe.Name) --version" $claudeExe.Length
    [pscustomobject]$result.claude_code | Select-Object -Property * -ExcludeProperty samples
}
if ($QwenRoot) {
    $other = Get-BenchReport $qwen $node 'node/node.exe lib/cli-entry.js --version' $bundle.Sum
    $other.runtime = (& $node.FullName --version).Trim()
    $other.entry_sha256 = (Get-FileHash -LiteralPath $entry.FullName).Hash.ToLowerInvariant()
    $other.files_in_bundle = $bundle.Count
    $other.size_basis = 'Sum of the file lengths in the Qwen Code distribution, including Node.js.'
    $result.qwen_code = $other
    [pscustomobject]$other | Select-Object -Property * -ExcludeProperty samples
}
if ($Save) {
    $json = ($result | ConvertTo-Json -Depth 6).ReplaceLineEndings("`n") + "`n"
    [IO.File]::WriteAllText((Join-Path $PSScriptRoot 'bench-results.json'), $json)
}
[pscustomobject]$result | Select-Object -Property * -ExcludeProperty samples, qwen_code, claude_code
