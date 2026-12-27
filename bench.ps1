#Requires -Version 7.2
[CmdletBinding()]
param(
    [ValidateRange(3, 1000)][int]$Runs = 51,
    [string]$Binary = (Join-Path $PSScriptRoot 'potato-code.exe'),
    [switch]$Save
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (!$IsWindows) { throw 'This benchmark uses Windows process memory counters.' }
$file = Get-Item -LiteralPath $Binary
$info = [Diagnostics.ProcessStartInfo]::new($file.FullName)
$info.ArgumentList.Add('--version')
$info.UseShellExecute = $false
$info.CreateNoWindow = $true
$info.RedirectStandardOutput = $true
$info.RedirectStandardError = $true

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

# Each sample starts a new process. Do not purge shared Windows filesystem caches.
$samples = for ($i = 1; $i -le $Runs; $i++) {
    [uint64]$peak = 0
    [string]$version = ''
    $ms = [PotatoBench.Memory]::Launch($info, [ref]$peak, [ref]$version)
    if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "Unexpected version output: $version" }
    if ($i -eq 1) { $firstVersion = $version }
    if ($version -cne $firstVersion) { throw 'Binary version changed during measurement.' }
    [ordered]@{ run = $i; elapsed_ms = [Math]::Round($ms, 4); peak_working_set_bytes = $peak }
}

$times = @($samples | ForEach-Object { $_.elapsed_ms } | Sort-Object)
$peaks = @($samples | ForEach-Object { $_.peak_working_set_bytes } | Sort-Object)
$mid = [int][Math]::Floor($Runs / 2)
$median = if ($Runs % 2) { $times[$mid] } else { ($times[$mid - 1] + $times[$mid]) / 2 }
$cpu = (Get-ItemPropertyValue 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -Name ProcessorNameString).Trim()
$os = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -Name DisplayVersion,CurrentBuild,UBR
$result = [ordered]@{
    sampled_utc = [DateTime]::UtcNow.ToString('o')
    binary = $file.Name
    version = $firstVersion
    sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    size_bytes = $file.Length
    platform = "Windows $($os.DisplayVersion), build $($os.CurrentBuild).$($os.UBR), $([Runtime.InteropServices.RuntimeInformation]::OSArchitecture)"
    cpu = $cpu
    command = "$($file.Name) --version"
    methodology = 'Fresh process from Start through WaitForExit, redirected output, no cache flush. PeakWorkingSetSize from the retained process handle.'
    runs = $Runs
    first_ms = $samples[0].elapsed_ms
    median_ms = [Math]::Round($median, 4)
    p95_ms = $times[[int][Math]::Ceiling(0.95 * $Runs) - 1]
    max_peak_working_set_bytes = $peaks[-1]
    samples = $samples
}

if ($Save) {
    $result | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $PSScriptRoot 'bench-results.json') -Encoding utf8NoBOM
}
[pscustomobject]$result | Select-Object -Property * -ExcludeProperty samples
