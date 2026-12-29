#Requires -Version 7.2
# Newline-delimited stdio peer for tests/smoke.ps1. The working directory is
# the disposable fixture repository, never the user's project.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Trace)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$encoding = [Text.UTF8Encoding]::new($false, $true)
[Console]::InputEncoding = $encoding
[Console]::OutputEncoding = $encoding
if ($env:ANTHROPIC_API_KEY -or $env:OPENAI_API_KEY -or $env:NVIDIA_API_KEY -or $env:NIM_API_KEY -or
    $env:GROQ_API_KEY -or $env:OPENROUTER_API_KEY -or $env:CUSTOM_API_KEY) { throw 'Leaked provider credentials' }
$state = 'new'
function Send-Frame($Frame) {
    $wire = ConvertTo-Json -Compress -Depth 20 -InputObject $Frame
    [Console]::Out.WriteLine($wire)
    [Console]::Out.Flush()
}
while ($null -ne ($line = [Console]::ReadLine())) {
    $msg = ConvertFrom-Json -InputObject $line -Depth 20
    if ($msg.jsonrpc -cne '2.0') { throw 'Invalid JSON-RPC' }
    Add-Content -LiteralPath $Trace -Value $msg.method -Encoding utf8
    switch ($msg.method) {
        'initialize' {
            if ($state -ne 'new' -or $msg.params.clientInfo.name -cne 'potato-code') { throw 'Bad initialize' }
            $result = @{protocolVersion='2025-11-25';capabilities=@{tools=@{}};serverInfo=@{name='fixture';version='1'}}
            $state = 'negotiated'
        }
        'notifications/initialized' {
            if ($state -ne 'negotiated') { throw 'Bad initialized notification' }
            $state = 'ready'
            continue
        }
        'tools/list' {
            if ($state -ne 'ready') { throw 'Discovery before ready' }
            $result = @{tools=@(@{name='echo';description='Echo a fixture'
                inputSchema=@{type='object';properties=@{text=@{type='string'}};required=@('text')}})}
        }
        'tools/call' {
            if ($state -ne 'ready' -or $msg.params.name -cne 'echo') { throw 'Unexpected tool' }
            Send-Frame @{jsonrpc='2.0';method='notifications/message';params=@{level='info';data='fixture'}}
            $result = @{content=@(@{type='text';text=('stdio ' + $msg.params.arguments.text)});isError=$false}
        }
        default { throw 'Unsupported method' }
    }
    if ($msg.method -ne 'notifications/initialized') {
        Send-Frame @{jsonrpc='2.0';id=$msg.id;result=$result}
    }
}
