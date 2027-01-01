#Requires -Version 7.2
# Run the compiled client against disposable, loopback-only SSE and JSON servers.
[CmdletBinding()]
param([string]$Binary = (Join-Path $PSScriptRoot '..\potato-code.exe'))

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$exe = (Resolve-Path -LiteralPath $Binary).Path
$utf8 = [Text.UTF8Encoding]::new($false, $true)
$root = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$sandboxName = 'potato-smoke-' + [Guid]::NewGuid().ToString('N')
$sandbox = Join-Path $root $sandboxName
$dir = Join-Path $sandbox 'workspace'
$profileDir = Join-Path $sandbox 'user'
$note = Join-Path $dir 'test file.txt'
$timeout = [TimeSpan]::FromSeconds(15)

function Confirm-Result([bool]$Ok, [string]$Message) {
    if (!$Ok) { throw "Assertion failed: $Message" }
}

function ConvertTo-WireJson($Value) {
    ConvertTo-Json -InputObject $Value -Compress -Depth 20
}

function Start-Client([string[]]$Options, [string[]]$Lines, [bool]$WithKeys = $true, [string]$WorkingDirectory = $dir) {
    $info = [Diagnostics.ProcessStartInfo]::new($exe)
    $info.WorkingDirectory = $WorkingDirectory
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = $utf8
    $info.StandardErrorEncoding = $utf8
    $info.StandardInputEncoding = $utf8
    foreach ($value in $Options) { $info.ArgumentList.Add($value) }
    $info.Environment['NO_PROXY'] = '*'
    $info.Environment['HOME'] = $profileDir
    $info.Environment['USERPROFILE'] = $profileDir
    $info.Environment['ANTHROPIC_API_KEY'] = if ($WithKeys) { 'fixture-claude' } else { '' }
    $info.Environment['OPENAI_API_KEY'] = if ($WithKeys) { 'fixture-openai' } else { '' }
    foreach ($provider in 'nvidia','nim','groq','openrouter','custom') {
        $info.Environment[$provider.ToUpperInvariant() + '_API_KEY'] = if ($WithKeys) { "fixture-$provider" } else { '' }
    }
    [void]$info.Environment.Remove('CUSTOM_BASE_URL')
    [void]$info.Environment.Remove('CUSTOM_MODEL')
    $p = [Diagnostics.Process]::Start($info)
    try {
        foreach ($line in $Lines) { $p.StandardInput.WriteLine($line) }
        $p.StandardInput.Close()
        return $p
    } catch {
        Stop-Client $p
        throw
    }
}

function Stop-Client([Diagnostics.Process]$Process) {
    if (!$Process.HasExited) { $Process.Kill($true); $Process.WaitForExit() }
    $Process.Dispose()
}

function Read-Result([Diagnostics.Process]$Client) {
    $out = $Client.StandardOutput.ReadToEndAsync()
    $err = $Client.StandardError.ReadToEndAsync()
    if (!$Client.WaitForExit(15000)) { throw 'CLI did not exit within 15 seconds' }
    [pscustomobject]@{ Code = $Client.ExitCode; Text = $out.GetAwaiter().GetResult(); ErrorText = $err.GetAwaiter().GetResult() }
}

function Test-Invocation([string[]]$Options, [int]$Code, [string]$Expected, [string[]]$Lines = @()) {
    $client = Start-Client $Options $Lines $false
    try {
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq $Code) "exit code for $Options was $($r.Code)"
        Confirm-Result (($r.Text + $r.ErrorText).Contains($Expected)) "missing $Expected for $Options"
        if ($Options -contains '--provider' -and $Options -notcontains '--color') {
            Confirm-Result (!$r.Text.Contains("`e") -and !$r.Text.Contains('╭') -and !$r.Text.Contains('Thinking…')) 'TUI escaped into redirected output'
        }
        Write-Host "PASS  $Options  (exit $Code)"
    } finally { Stop-Client $client }
}

function Receive-Request($Listener, $Client) {
    $accept = $Listener.AcceptTcpClientAsync()
    $watch = [Diagnostics.Stopwatch]::StartNew()
    while (!$accept.Wait(50)) {
        if ($null -ne $Client -and $Client.HasExited) {
            $r = Read-Result $Client
            throw "CLI exited before request ($($r.Code)): $($r.ErrorText) $($r.Text)"
        }
        if ($watch.Elapsed -gt $timeout) { throw 'No HTTP request received within 15 seconds' }
    }
    $socket = $accept.GetAwaiter().GetResult()
    try {
        $socket.NoDelay = $true
        $stream = $socket.GetStream()
        $stream.ReadTimeout = 10000
        $stream.WriteTimeout = 10000
        $head = [Text.StringBuilder]::new()
        while ($head.Length -lt 32768) {
            $b = $stream.ReadByte()
            if ($b -lt 0) { throw 'Truncated HTTP header' }
            [void]$head.Append([char]$b)
            if ($b -eq 10 -and $head.ToString().EndsWith("`r`n`r`n")) { break }
        }
        $headers = $head.ToString()
        if ($headers -notmatch '(?im)^Content-Length:\s*(\d+)') { throw 'Expected Content-Length' }
        $length = [int]$Matches[1]
        Confirm-Result ($length -gt 0 -and $length -lt 65536) 'unexpected request size'
        if ($headers -match '(?i)Expect: 100-continue') { Send-Bytes $stream "HTTP/1.1 100 Continue`r`n`r`n" }
        $bytes = [byte[]]::new($length)
        $pos = 0
        while ($pos -lt $length) {
            $read = $stream.Read($bytes, $pos, $length - $pos)
            if ($read -le 0) { throw 'Truncated request body' }
            $pos += $read
        }
        $body = ConvertFrom-Json -InputObject $utf8.GetString($bytes) -Depth 30
        [pscustomobject]@{ Socket = $socket; Stream = $stream; Headers = $headers; Body = $body }
    } catch {
        $socket.Dispose()
        throw
    }
}

function Send-Bytes($Stream, [string]$Text) {
    $bytes = $utf8.GetBytes($Text)
    $Stream.Write($bytes, 0, $bytes.Length)
    $Stream.Flush()
}

function Send-Event($Connection, $Data) {
    $text = if ($Data -is [string]) { $Data } else { ConvertTo-WireJson $Data }
    Send-Bytes $Connection.Stream "data: $text`r`n`r`n"
}

function Start-Response($Connection) {
    Send-Bytes $Connection.Stream "HTTP/1.1 200 OK`r`nContent-Type: text/event-stream`r`nConnection: close`r`n`r`n: heartbeat`r`n`r`n"
}

function Send-Text($Connection, [bool]$Claude, [string]$Text) {
    if ($Claude) {
        Send-Event $Connection @{type='message_start';message=@{}}
        Send-Event $Connection @{type='content_block_start';index=0;content_block=@{type='text';text=''}}
        Send-Event $Connection @{type='content_block_delta';index=0;delta=@{type='text_delta';text=$Text}}
        Send-Event $Connection @{type='content_block_stop';index=0}
    } else {
        Send-Event $Connection @{choices=@(@{index=0;delta=@{content=$Text}})}
    }
}

function Send-Call($Connection, [bool]$Claude, [int]$Index, [string]$Name, $Arguments) {
    $id = "req_$Index"
    $json = ConvertTo-WireJson $Arguments
    $half = [Math]::Floor($json.Length / 2)
    $parts = @($json.Substring(0, $half), $json.Substring($half))
    if ($Claude) {
        Send-Event $Connection @{type='content_block_start';index=($Index+1);content_block=@{type='tool_use';id=$id;name=$Name;input=@{}}}
        foreach ($part in $parts) {
            Send-Event $Connection @{type='content_block_delta';index=($Index+1);delta=@{type='input_json_delta';partial_json=$part}}
        }
        Send-Event $Connection @{type='content_block_stop';index=($Index+1)}
    } else {
        $first = @{index=$Index;id=$id;type='function';function=@{name=$Name;arguments=$parts[0]}}
        $second = @{index=$Index;function=@{arguments=$parts[1]}}
        foreach ($call in @($first, $second)) {
            Send-Event $Connection @{choices=@(@{index=0;delta=@{tool_calls=@($call)}})}
        }
    }
}

function Complete-Response($Connection, [bool]$Claude, [bool]$Tools) {
    if ($Claude) {
        $reason = if ($Tools) { 'tool_use' } else { 'end_turn' }
        Send-Event $Connection @{type='message_delta';delta=@{stop_reason=$reason}}
        Send-Event $Connection @{type='message_stop'}
    } else {
        $reason = if ($Tools) { 'tool_calls' } else { 'stop' }
        Send-Event $Connection @{choices=@(@{index=0;delta=@{};finish_reason=$reason})}
        Send-Event $Connection '[DONE]'
    }
    $Connection.Socket.Dispose()
}

function Confirm-Request($Request, [string]$Provider) {
    $claude = $Provider -in 'anthropic','custom-anthropic'
    $api = if ($claude) { 'messages' } else { 'chat/completions' }
    Confirm-Result ($Request.Headers.StartsWith("POST /v1/$api HTTP/")) "$Provider request path"
    Confirm-Result ($Request.Body.model -ceq 'fixture-model') 'model not forwarded'
    Confirm-Result ($Request.Body.stream -and $Request.Body.tools.Count -eq 7) 'expected streaming and seven schemas'
    $credentials = [regex]::Matches($Request.Headers, '(?im)^(authorization|api-key|x-api-key):')
    $expected = if ($Provider -eq 'ollama') { 0 } else { 1 }
    Confirm-Result ($credentials.Count -eq $expected) "$Provider unexpected credential header count"
    if ($claude) {
        $key = if ($Provider -eq 'anthropic') { 'fixture-claude' } else { 'fixture-custom' }
        Confirm-Result ($Request.Headers -match "(?im)^x-api-key: $key\r?$") 'missing Messages API auth'
        Confirm-Result ($Request.Headers -match '(?im)^anthropic-version: 2023-06-01\r?$') 'missing API version'
    } elseif ($Provider -ne 'ollama') {
        Confirm-Result ($Request.Headers -match "(?im)^authorization: Bearer fixture-$Provider\r?$") "$Provider incorrect bearer token"
    }
}

function Test-Conversation([string]$Provider, [bool]$Allow) {
    $claude = $Provider -in 'anthropic','custom-anthropic'
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = 'http://127.0.0.1:' + $listener.LocalEndpoint.Port
    if (!$claude) { $url += '/v1/' }
    $original = "first`r`nalpha`r`nlast`r`n"
    [IO.File]::WriteAllText($note, $original, $utf8)
    $prompt = 'Check "test file.txt" and C:\demo\雪. $5'
    $answer = if ($Allow) { 'y' } else { 'n' }
    $id = if ($Provider -eq 'custom-anthropic') { 'custom' } else { $Provider }
    $opts = @('--provider', $id, '--model', 'fixture-model', '--base-url', $url, '--color')
    if ($Provider -eq 'custom-anthropic') { $opts += @('--api-format','anthropic') }
    $client = Start-Client $opts @($prompt, $answer, $answer, '/quit')
    $first = $null
    $second = $null
    try {
        $first = Receive-Request $listener $client
        Confirm-Request $first $Provider
        Confirm-Result ($first.Body.messages[-1].content -ceq $prompt) 'input escaped incorrectly'
        $title = $client.StandardOutput.ReadLineAsync().WaitAsync($timeout).GetAwaiter().GetResult()
        Confirm-Result ($title.Contains('Potato Code')) 'missing title'
        Start-Response $first
        Send-Text $first $claude "Live 🥔 $Provider`n"
        # The server cannot send the tool calls until text has reached the client.
        $live = $client.StandardOutput.ReadLineAsync().WaitAsync($timeout).GetAwaiter().GetResult()
        Confirm-Result ($live -ceq "Live 🥔 $Provider") "streamed text not received before EOF ($live)"
        Send-Call $first $claude 0 ReadFile @{path='test file.txt';start_line=2;end_line=2}
        Send-Call $first $claude 1 Grep @{pattern='^alp[a-z]+$';path='.'}
        Send-Call $first $claude 2 EditFile @{path='test file.txt';old_str='alpha';new_str='bravo'}
        $command = 'test -z "$OPENAI_API_KEY$ANTHROPIC_API_KEY$NVIDIA_API_KEY$NIM_API_KEY$GROQ_API_KEY$OPENROUTER_API_KEY$CUSTOM_API_KEY" || exit 9; printf "hello\n"; printf "warning\n" >&2; exit 7'
        Send-Call $first $claude 3 Bash @{command=$command}
        Complete-Response $first $claude $true

        $second = Receive-Request $listener $client
        Confirm-Request $second $Provider
        $messages = $second.Body.messages
        if ($claude) {
            Confirm-Result ($messages.Count -eq 3 -and $messages[1].content.Count -eq 5) 'Claude history'
            $results = $messages[-1].content
            Confirm-Result ($results.Count -eq 4 -and $results[3].is_error) 'Claude result count or error marker'
            $ids = $results.tool_use_id
        } else {
            Confirm-Result ($messages.Count -eq 7 -and $messages[2].tool_calls.Count -eq 4) 'OpenAI history'
            $results = $messages[3..6]
            $ids = $results.tool_call_id
        }
        Confirm-Result (($ids -join ',') -ceq 'req_0,req_1,req_2,req_3') 'ID correlation'
        Confirm-Result ($results[0].content -ceq "2`talpha`n") "read: $($results[0].content)"
        Confirm-Result ($results[1].content.Contains('test file.txt:2:alpha')) "search: $($results[1].content)"
        $disk = [IO.File]::ReadAllText($note, $utf8)
        if ($Allow) {
            Confirm-Result ($disk -ceq $original.Replace('alpha', 'bravo')) "write: $($results[2].content)"
            Confirm-Result ($results[3].content -match '(?s)exit 7.*hello.*warning') "Bash: $($results[3].content)"
        } else {
            Confirm-Result ($disk -ceq $original) 'denied write modified disk'
            Confirm-Result ($results[2].content.Contains('denied') -and $results[3].content.Contains('denied')) 'denied tools'
        }
        Start-Response $second
        Send-Text $second $claude 'fixture done'
        Complete-Response $second $claude $false
        if ($Provider -eq 'ollama') { Confirm-Unload $listener $client 'fixture-model' }
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 0 -and $r.Text.Contains('fixture done')) "completion: $($r.ErrorText)"
        Confirm-Result ($r.Text.Contains("`e[2m") -and $r.Text.Contains("`e[31m") -and $r.Text.Contains("`e[32m")) 'ANSI styles'
        Confirm-Result (([regex]::Matches($r.Text,'\[y/n/always\]')).Count -eq 2) 'expected exactly two approvals'
        Confirm-Result (([regex]::Matches($r.Text,'\[y/n/always\] \(always = this tool for this session\) *\r?\n')).Count -eq 2) 'piped approval ran into the result'
        Confirm-Result (($r.Text + $r.ErrorText) -notmatch 'fixture-(claude|openai|custom|nvidia|nim|groq|openrouter)') 'key in output'
        Write-Host "PASS  $Provider  live streaming, JSON, four tools, approvals=$answer, final response"
    } finally {
        if ($first) { $first.Socket.Dispose() }
        if ($second) { $second.Socket.Dispose() }
        $listener.Stop()
        Stop-Client $client
    }
}

function Send-Document($Connection, $Value) {
    $body = ConvertTo-WireJson $Value
    $size = $utf8.GetByteCount($body)
    Send-Bytes $Connection.Stream "HTTP/1.1 200 OK`r`nContent-Type: application/json`r`nContent-Length: $size`r`nConnection: close`r`n`r`n$body"
    $Connection.Socket.Dispose()
}

function Test-CustomJson([string]$Format) {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = "http://127.0.0.1:$($listener.LocalEndpoint.Port)/gateway/v9/reply"
    $claude = $Format -eq 'anthropic'
    $auth = if ($claude) { 'bearer' } else { 'api-key' }
    $header = if ($claude) { 'authorization: Bearer' } else { 'api-key:' }
    $opts = @('--provider','custom','--api-format',$Format,'--endpoint',$url,'--no-stream')
    [IO.File]::WriteAllText($note, 'turnip', $utf8)
    $client = Start-Client ($opts + @('--auth',$auth,'--model','fixture-model')) @('task','/compact file','/quit')
    $req = $null
    try {
        foreach ($step in 'tool','answer','summary','resume') {
            if ($step -eq 'resume') {
                $r = Read-Result $client
                Confirm-Result ($r.Code -eq 0 -and $r.Text.Contains('finished 雪') -and !$r.Text.Contains('private summary')) "JSON conversation $($r.ErrorText)"
                Stop-Client $client
                $client = Start-Client ($opts + @('--auth','none','--resume')) @('continue','/quit')
            }
            $req = Receive-Request $listener $client
            Confirm-Result ($req.Headers.StartsWith('POST /gateway/v9/reply HTTP/')) 'exact endpoint modified'
            Confirm-Result ($req.Headers -match '(?im)^accept: application/json\r?$' -and $req.Body.stream -eq $false) 'expected JSON mode'
            Confirm-Result ($req.Body.model -ceq 'fixture-model') 'lost custom model'
            if ($step -eq 'resume') {
                Confirm-Result ($req.Headers -notmatch '(?im)^(authorization|api-key|x-api-key):') 'auth none leaked a key'
                Confirm-Result ((ConvertTo-WireJson $req.Body.messages).Contains('private summary')) 'summary missing on resume'
            } else {
                Confirm-Result ($req.Headers -match "(?im)^$header fixture-custom\r?$") "$Format auth lost at $step"
            }
            if ($step -eq 'tool') {
                if ($claude) {
                    Send-Document $req @{content=@(@{type='tool_use';id='sample';name='ReadFile';input=@{path='test file.txt'}});stop_reason='tool_use'}
                } else {
                    $call = @{id='sample';type='function';function=@{name='ReadFile';arguments='{"path":"test file.txt"}'}}
                    Send-Document $req @{choices=@(@{message=@{content=$null;tool_calls=@($call)};finish_reason='tool_calls'})}
                }
                continue
            }
            if ($step -eq 'answer') {
                $last = $req.Body.messages[-1]
                $value = if ($claude) { $last.content[0].content } else { $last.content }
                Confirm-Result ($value.Contains('turnip')) 'tool result missing'
            }
            if ($step -eq 'summary') {
                Confirm-Result ($req.Body.PSObject.Properties.Name -notcontains 'tools') 'summary advertised tools'
            }
            $answer = if ($step -eq 'summary') { 'private summary' } else { 'finished 雪' }
            if ($claude) {
                Send-Document $req @{content=@(@{type='text';text=$answer});stop_reason='end_turn'}
            } else {
                Send-Document $req @{choices=@(@{message=@{role='assistant';content=$answer};finish_reason='stop'})}
            }
        }
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 0 -and $r.Text.Contains('Resumed') -and $r.Text.Contains('finished 雪')) 'custom JSON resume'
        Write-Host "PASS  custom $Format exact URL, alternate auth, JSON tool, compaction, keyless resume"
    } finally {
        if ($req) { $req.Socket.Dispose() }
        $listener.Stop()
        Stop-Client $client
    }
}

function Confirm-Unload($Listener, $Client, [string]$Model) {
    $req = Receive-Request $Listener $Client
    try {
        Confirm-Result ($req.Headers.StartsWith('POST /api/generate HTTP/')) 'wrong Ollama unload route'
        Confirm-Result ($req.Body.model -ceq $Model -and $req.Body.keep_alive -eq 0 -and !$req.Body.stream) 'wrong unload parameters'
        Confirm-Result ($req.Body.PSObject.Properties.Name -notcontains 'prompt') 'unexpected generation during unload'
        Send-Document $req @{done=$true;done_reason='unload';model=$Model}
    } finally { $req.Socket.Dispose() }
}

function Test-TerminalLoss {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = 'http://127.0.0.1:' + $listener.LocalEndpoint.Port
    $client = Start-Client @('--provider','ollama','--base-url',$url,'--model','tiny:1') @('in flight')
    try {
        $req = Receive-Request $listener $client
        try {
            Confirm-Result ($req.Headers.StartsWith('POST /v1/chat/completions HTTP/')) 'premature unload'
            # No exit handlers run. Windows must release the detached helper's stdin.
            $client.Kill()
            $client.WaitForExit()
            Confirm-Unload $listener $null 'tiny:1'
            Write-Host 'PASS  abrupt Windows client loss releases the in-flight Ollama model'
        } finally { $req.Socket.Dispose() }
    } finally {
        $listener.Stop()
        Stop-Client $client
    }
}

function Test-Stop {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = 'http://127.0.0.1:' + $listener.LocalEndpoint.Port
    $client = Start-Client @('--provider','ollama','--base-url',$url,'--model','tiny') @('hi','first','Hello!','/stop','second','/model unused','/exit')
    try {
        foreach ($prompt in 'first','second') {
            $req = Receive-Request $listener $client
            Confirm-Result ($req.Body.messages[-1].content -eq $prompt) 'chat prompt after /stop'
            if ($prompt -eq 'second') { Confirm-Result ($req.Body.messages[-2].content -eq 'got first') 'lost history after /stop' }
            Start-Response $req
            Send-Text $req $false "got $prompt"
            Complete-Response $req $false $false
            Confirm-Unload $listener $client 'tiny'
        }
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 0 -and $r.Text.Contains('Unloaded tiny') -and !$r.ErrorText) 'stop and exit cleanup'
        Write-Host 'PASS  /stop keeps history, next turn reloads, exit releases only used model'
    } finally {
        $listener.Stop()
        Stop-Client $client
    }
}

function Test-ChatOnly {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = 'http://127.0.0.1:' + $listener.LocalEndpoint.Port
    $opts = @('--provider','custom','--base-url',$url,'--model','local-chat','--no-tools')
    [IO.File]::WriteAllText($note, 'original', $utf8)
    $client = Start-Client $opts @('/model','hello','second','y','/quit')
    $req = $null
    try {
        $req = Receive-Request $listener $client
        Confirm-Result ($req.Body.PSObject.Properties.Name -notcontains 'tools') 'tools advertised during chat-only session'
        Start-Response $req
        Send-Text $req $false 'hello back'
        Complete-Response $req $false $false
        $req = Receive-Request $listener $client
        Start-Response $req
        Send-Call $req $false 0 EditFile @{path='test file.txt';old_str='original';new_str='unexpected'}
        Complete-Response $req $false $true
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 1 -and $r.ErrorText.Contains('--no-tools')) 'unexpected tool request was accepted'
        Confirm-Result ($r.Text.Contains('hello back') -and $r.Text.Contains('custom / local-chat. Switch')) 'chat-only failed'
        Confirm-Result (!$r.Text.Contains('[y/n/always]') -and [IO.File]::ReadAllText($note) -ceq 'original') 'chat-only reached an approval or touched a file'
        Write-Host 'PASS  chat-only model, schema omission and rejection of unsolicited tools'
    } finally {
        if ($req) { $req.Socket.Dispose() }
        $listener.Stop()
        Stop-Client $client
    }
}

function Test-BrokenResponse([string]$Failure) {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = 'http://127.0.0.1:' + $listener.LocalEndpoint.Port
    [IO.File]::WriteAllText($note, 'untouched', $utf8)
    $opts = @('--base-url', $url)
    if ($Failure -eq '404') { $opts += @('--provider','ollama','--model','not-installed') }
    if ($Failure -eq '429') { $opts += @('--provider','nvidia','--no-stream') }
    $client = Start-Client $opts @('test', 'always', '/quit')
    $req = $null
    try {
        $req = Receive-Request $listener $client
        if ($Failure -in '401','404','429') {
            Send-Bytes $req.Stream "HTTP/1.1 $Failure Error`r`nContent-Length: 0`r`nConnection: close`r`n`r`n"
            $expected = "HTTP $Failure"
        } else {
            Start-Response $req
            Send-Call $req $true 0 EditFile @{path='test file.txt';old_str='untouched';new_str='oops'}
            Send-Event $req @{type='message_delta';delta=@{stop_reason='tool_use'}}
            $expected = 'Incomplete SSE'
        }
        $req.Socket.Dispose()
        if ($Failure -eq '404') { Confirm-Unload $listener $client 'not-installed' }
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 1 -and $r.ErrorText.Contains($expected)) "expected $expected, got $($r.ErrorText)"
        if ($Failure -eq '404') { Confirm-Result ($r.ErrorText.Contains('ollama list') -and $r.ErrorText.Contains('not-installed')) 'no model recovery hint' }
        if ($Failure -eq '429') { Confirm-Result ($r.ErrorText.Contains('quota')) 'no quota hint' }
        Confirm-Result ([IO.File]::ReadAllText($note) -ceq 'untouched') 'incomplete stream applied an edit'
        Write-Host "PASS  $Failure  no actions after failure"
    } finally {
        if ($req) { $req.Socket.Dispose() }
        $listener.Stop()
        Stop-Client $client
    }
}

function Test-Context {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = 'http://127.0.0.1:' + $listener.LocalEndpoint.Port
    $opts = @('--provider', 'openai', '--base-url', $url)
    $policy = Join-Path $dir 'POTATO.md'
    $stateDir = Join-Path $profileDir '.potato-code'
    [void][IO.Directory]::CreateDirectory($stateDir)
    [IO.File]::WriteAllText((Join-Path $stateDir 'POTATO.md'), 'fixture global', $utf8)
    [IO.File]::WriteAllText($policy, 'before reload', $utf8)
    [IO.File]::WriteAllText((Join-Path $dir '.gitignore'), 'private*', $utf8)
    [IO.File]::WriteAllText((Join-Path $dir 'private.txt'), 'excluded', $utf8)
    [IO.File]::WriteAllText((Join-Path $dir '.env.fixture'), 'excluded', $utf8)
    [IO.File]::WriteAllText($note, 'untouched', $utf8)
    git -C $dir init -q -b potato-fixture
    Confirm-Result ($LASTEXITCODE -eq 0) 'could not initialize fixture repository'
    $lines = @('/autocompact off','new task','y','y','/model smaller','/compact focus on testing','/sessions','/context','/quit')
    $client = Start-Client $opts $lines
    $req = $null
    try {
        $req = Receive-Request $listener $client
        $system = $req.Body.messages[0].content
        foreach ($marker in @('potato-fixture','fixture global','before reload','?? test file.txt')) {
            Confirm-Result ($system.Contains($marker)) "startup missing $marker ($system)"
        }
        Confirm-Result (!$system.Contains('private.txt')) '.gitignore omitted at startup'
        Confirm-Result (!$system.Contains('.env.fixture')) 'protected filename in Git snapshot'
        Start-Response $req
        Send-Call $req $false 0 Glob @{pattern='*.txt';path='.'}
        Send-Call $req $false 1 SaveMemory @{entry='Prefer offline checks'}
        Send-Call $req $false 2 EditFile @{path='test file.txt';old_str='untouched';new_str='updated'}
        Complete-Response $req $false $true
        $req = Receive-Request $listener $client
        Confirm-Result ($req.Body.messages[3].content -ceq 'test file.txt') 'glob missed gitignore'
        Confirm-Result ($req.Body.messages[4].content.Contains('Saved')) 'memory not saved'
        Confirm-Result ([IO.File]::ReadAllText($note) -ceq 'updated') 'missing edit'
        [IO.File]::WriteAllText($policy, 'after reload', $utf8)
        Start-Response $req
        Send-Text $req $false 'completed first task'
        Complete-Response $req $false $false
        $req = Receive-Request $listener $client
        Confirm-Result ($req.Body.model -ceq 'smaller') 'new model not in use'
        Confirm-Result ($req.Body.messages[0].content.Contains('focus on testing')) 'summary focus missing'
        Confirm-Result ($req.Body.messages[1].content.Contains('completed first task')) 'summary input missing'
        Confirm-Result ($null -eq $req.Body.PSObject.Properties['tools']) 'summary exposed tools'
        Start-Response $req
        Send-Text $req $false 'condensed fixture'
        Complete-Response $req $false $false
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 0 -and $r.Text.Contains('Compacted context') -and $r.Text.Contains('Auto-compact off')) "compaction $($r.ErrorText)"
        Confirm-Result (!$r.Text.Contains('condensed fixture')) 'internal summary streamed to console'
        $id = [regex]::Match($r.Text, '\* ([0-9a-f]{24})  smaller').Groups[1].Value
        Confirm-Result ($id.Length -eq 24) "no saved session $($r.Text)"
        Stop-Client $client
        $client = Start-Client ($opts + '--resume') @('/new',"/resume $id",'/memory', 'next task', '/quit')
        $req = Receive-Request $listener $client
        $messages = $req.Body.messages
        Confirm-Result ($messages.Count -eq 3 -and $messages[1].content.Contains('condensed fixture')) 'session did not restore compacted history'
        Confirm-Result ($req.Body.model -ceq 'smaller' -and $messages[2].content -ceq 'next task') 'resume changed model or user message'
        foreach ($marker in @('Prefer offline checks','after reload','Recently edited paths','test file.txt')) {
            Confirm-Result ($messages[0].content.Contains($marker)) "reload missing $marker"
        }
        Start-Response $req
        Send-Text $req $false 'resumed OK'
        Complete-Response $req $false $false
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 0 -and $r.Text.Contains('Prefer offline checks') -and $r.Text.Contains("Resumed $id with smaller")) "resume $($r.ErrorText)"
        Test-Invocation ($opts + @('--session',$id)) 0 'No saved preferences' @('/memory clear','/memory','/clear','/quit')
        $sessionDir = Join-Path $stateDir 'sessions'
        $rows = [IO.File]::ReadAllLines((Join-Path $sessionDir "$id.jsonl"), $utf8)
        $header = ConvertFrom-Json -InputObject $rows[0]
        $metadata = ConvertFrom-Json -InputObject $rows[1]
        $index = [IO.File]::ReadAllText((Join-Path $sessionDir 'index.jsonl'), $utf8)
        Confirm-Result ($header.id -ceq $id -and $header.model -ceq 'smaller' -and $header.messages -eq 3) 'bad JSONL header'
        Confirm-Result ($rows.Count -eq 5 -and $metadata.recent[0] -ceq 'test file.txt') 'JSONL paths or message count'
        Confirm-Result ((ConvertFrom-Json -InputObject $rows[-1]).content -ceq 'resumed OK') 'missing final checkpoint'
        Confirm-Result ($index.Contains($id) -and !$index.Contains('resumed OK')) 'unexpected session index'
        Confirm-Result (!(($rows -join '') + $index).Contains('fixture-openai')) 'key in saved session'
        Confirm-Result (!(Test-Path -LiteralPath (Join-Path $stateDir 'sessions.db'))) 'created legacy database'
        Write-Host 'PASS  Git context, Glob, SaveMemory, focused compaction, JSONL resume and session ID'
    } finally {
        if ($req) { $req.Socket.Dispose() }
        $listener.Stop()
        Stop-Client $client
    }
}

function Test-AutoCompact {
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = 'http://127.0.0.1:' + $listener.LocalEndpoint.Port
    $opts = @('--provider','openai','--base-url',$url,'--context-window','4096')
    $client = Start-Client $opts @('first task','second task','/context','/quit')
    $req = $null
    try {
        $req = Receive-Request $listener $client
        Confirm-Result ($req.Body.messages[-1].content -ceq 'first task') 'initial user turn'
        Start-Response $req
        # Drain the first turn as it streams. Its text is larger than the
        # default Windows pipe capacity.
        $null = $client.StandardOutput.ReadLineAsync().WaitAsync($timeout).GetAwaiter().GetResult()
        $longAnswer = $client.StandardOutput.ReadLineAsync()
        Send-Text $req $false ('earlier answer ' * 900)
        Complete-Response $req $false $false
        Confirm-Result ($longAnswer.WaitAsync($timeout).GetAwaiter().GetResult().Length -eq 13500) 'initial stream truncated'
        $req = Receive-Request $listener $client
        Confirm-Result ($null -eq $req.Body.PSObject.Properties['tools']) 'automatic summary exposed tools'
        Confirm-Result ($req.Body.messages[-1].content.Contains('earlier answer')) 'automatic summary lost history'
        Confirm-Result (!$req.Body.messages[-1].content.Contains('second task')) 'automatic summary included current prompt'
        Start-Response $req
        Send-Text $req $false 'summary from model'
        Complete-Response $req $false $false
        $req = Receive-Request $listener $client
        $msgs = $req.Body.messages
        Confirm-Result ($msgs.Count -eq 3 -and $msgs[1].content.Contains('summary from model')) 'automatic compaction not applied'
        Confirm-Result ($msgs[2].content -ceq 'second task') 'active user prompt lost'
        Start-Response $req
        Send-Text $req $false 'finished second task'
        Complete-Response $req $false $false
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 0 -and $r.Text.Contains('3481 tokens') -and $r.Text.Contains('finished second task')) "auto-compact $($r.ErrorText)"
        Write-Host 'PASS  automatic 85% compaction over a streaming provider connection'
    } finally {
        if ($req) { $req.Socket.Dispose() }
        $listener.Stop()
        Stop-Client $client
    }
}

function Test-Extensions {
    $peer = Join-Path $PSScriptRoot 'mcp-fixture.ps1'
    $trace = Join-Path $dir 'stdio trace.txt'
    $skill = Join-Path $dir '.agents/skills/local-qa'
    [void][IO.Directory]::CreateDirectory($skill)
    $instructions = @'
---
name: local-qa
description: 'Check a local fixture'
---
Full on-demand procedure 🥔
'@
    [IO.File]::WriteAllText((Join-Path $skill 'SKILL.md'), $instructions, $utf8)
    $server = @{command=(Get-Process -Id $PID).Path; args=@('-NoProfile','-NonInteractive','-File',$peer,'-Trace',$trace)}
    $config = ConvertTo-WireJson @{mcpServers=@{local=$server}}
    [IO.File]::WriteAllText((Join-Path $dir 'potato.mcp.json'), $config, $utf8)
    Test-Invocation @('--provider','ollama') 0 'No approved MCP tools' @('n','/mcp','/quit')
    Confirm-Result (![IO.File]::Exists($trace)) 'denied discovery started a process'
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = 'http://127.0.0.1:' + $listener.LocalEndpoint.Port
    $opts = @('--provider','anthropic','--base-url',$url)
    $lines = @('y','/skills','/mcp','/local-qa examine this','n','always','/clear','one more','n','/quit')
    $client = Start-Client $opts $lines
    $req = $null
    try {
        $req = Receive-Request $listener $client
        Confirm-Result ($req.Body.system.Contains('Check a local fixture') -and !$req.Body.system.Contains('Full on-demand procedure')) 'progressive disclosure'
        $prompt = $req.Body.messages[0].content
        Confirm-Result ($prompt.Contains('Full on-demand procedure 🥔') -and $prompt.Contains('examine this')) 'slash skill arguments'
        $tool = $req.Body.tools[-1]
        Confirm-Result ($tool.name -ceq 'mcp__local__echo' -and $tool.input_schema.properties.text.type -ceq 'string') 'MCP schema missing'
        Start-Response $req
        Send-Call $req $true 0 LoadSkill @{name='local-qa'}
        Send-Call $req $true 1 $tool.name @{text='deny'}
        Send-Call $req $true 2 $tool.name @{text='first 🥔 message'}
        Send-Call $req $true 3 $tool.name @{text='second'}
        Complete-Response $req $true $true
        $req = Receive-Request $listener $client
        $results = $req.Body.messages[-1].content
        Confirm-Result ($results[0].content.Contains('Full on-demand procedure 🥔')) 'LoadSkill'
        Confirm-Result ($results[1].is_error -and $results[1].content.Contains('denied')) 'MCP denial'
        Confirm-Result ($results[2].content -ceq 'stdio first 🥔 message' -and $results[3].content -ceq 'stdio second') "MCP results $(ConvertTo-WireJson $results)"
        Start-Response $req
        Send-Text $req $true 'all tools done'
        Complete-Response $req $true $false
        $req = Receive-Request $listener $client
        Confirm-Result ($req.Body.messages.Count -eq 1) 'clear did not reset history'
        Start-Response $req
        Send-Call $req $true 0 $tool.name @{text='after reset'}
        Complete-Response $req $true $true
        $req = Receive-Request $listener $client
        Confirm-Result ($req.Body.messages[-1].content[0].is_error) 'clear did not revoke always'
        Start-Response $req
        Send-Text $req $true 'approval reset'
        Complete-Response $req $true $false
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 0 -and $r.Text.Contains('local/echo') -and $r.Text.Contains('/local-qa')) "MCP output $($r.ErrorText)"
        $methods = [IO.File]::ReadAllLines($trace) -join ','
        $init = 'initialize,notifications/initialized,tools/'
        Confirm-Result ($methods -ceq ($init + 'list,' + $init + 'call,' + $init + 'call')) "unexpected server traffic $methods"
        Write-Host 'PASS  slash skill, LoadSkill, native MCP stdio, per-tool approvals and reset'
    } finally {
        if ($req) { $req.Socket.Dispose() }
        $listener.Stop()
        Stop-Client $client
    }
}

function Test-FolderSwitch {
    $first = [IO.Directory]::CreateDirectory((Join-Path $sandbox 'first repo')).FullName
    $second = [IO.Directory]::CreateDirectory((Join-Path $sandbox 'second repo')).FullName
    foreach ($folder in @($first,$second)) {
        git -C $folder init -q
        if ($LASTEXITCODE -ne 0) { throw 'Cannot initialize folder fixture' }
        [IO.File]::WriteAllText((Join-Path $folder 'AGENTS.md'), (Split-Path $folder -Leaf), $utf8)
        [IO.File]::WriteAllText((Join-Path $folder 'note.txt'), 'alpha', $utf8)
    }
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = "http://127.0.0.1:$($listener.LocalEndpoint.Port)"
    $opts = @('--provider','openai','--base-url',$url)
    $client = Start-Client $opts @('first task','always',"/cd $second",'second task','n',"/repo $first",'/resume','/quit') $true $first
    $req = $null
    try {
        foreach ($label in 'first','second') {
            $req = Receive-Request $listener $client
            $messages = $req.Body.messages
            Confirm-Result ($messages.Count -eq 2 -and $messages[0].content.Contains("$label repo") -and $messages[1].content -eq "$label task") 'folder context or history leak'
            Start-Response $req
            Send-Call $req $false 0 EditFile @{path='note.txt';old_str='alpha';new_str='beta'}
            Complete-Response $req $false $true
            $req = Receive-Request $listener $client
            Start-Response $req
            Send-Text $req $false 'done'
            Complete-Response $req $false $false
        }
        $result = Read-Result $client
        Confirm-Result ($result.Code -eq 0 -and $result.Text.Contains('Resumed ')) "folder resume $($result.ErrorText)"
        Confirm-Result ([IO.File]::ReadAllText((Join-Path $first 'note.txt')) -eq 'beta') 'first edit missing'
        Confirm-Result ([IO.File]::ReadAllText((Join-Path $second 'note.txt')) -eq 'alpha') 'approval leaked across folders'
        Write-Host 'PASS  directory switch isolates instructions, chat, edits and approvals, then restores the saved chat'
    } finally {
        if ($req) { $req.Socket.Dispose() }
        $listener.Stop()
        Stop-Client $client
    }
}

function Test-Subdirectory {
    $folder = [IO.Directory]::CreateDirectory((Join-Path $dir 'pkg/inside')).FullName
    # Git groups a wholly untracked directory as one row. Stage a sibling so
    # normal status includes both the added and the untracked path.
    [IO.File]::WriteAllText((Join-Path $folder 'tracked.md'), 'staged', $utf8)
    git -C $folder add -- tracked.md
    Confirm-Result ($LASTEXITCODE -eq 0) 'could not stage nested fixture'
    [IO.File]::WriteAllText((Join-Path $folder 'visible.txt'), 'nested', $utf8)
    $listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $url = 'http://127.0.0.1:' + $listener.LocalEndpoint.Port
    $opts = @('--provider','ollama','--base-url',$url)
    $client = Start-Client -Options $opts -Lines @('n','edit nested file','y','n','/quit') -WorkingDirectory $folder
    $req = $null
    try {
        $req = Receive-Request $listener $client
        $system = $req.Body.messages[0].content
        Confirm-Result ($req.Body.messages[1].content -ceq 'edit nested file') 'root MCP configuration missing'
        foreach ($marker in @('after reload','Check a local fixture','potato-fixture','A  tracked.md','?? visible.txt','pkg/inside')) {
            Confirm-Result ($system.Contains($marker)) "subdirectory startup missing $marker ($system)"
        }
        Confirm-Result (!$system.Contains('test file.txt') -and !$system.Contains('.env.fixture')) 'sibling status exposed'
        Start-Response $req
        Send-Call $req $false 0 EditFile @{path='inner.txt';old_str='';new_str='created'}
        Send-Call $req $false 1 SaveMemory @{entry='Declined fixture preference'}
        Complete-Response $req $false $true
        $req = Receive-Request $listener $client
        Confirm-Result ($req.Body.messages[-1].content.Contains('SaveMemory denied')) 'memory denial ignored'
        Confirm-Result ([IO.File]::ReadAllText((Join-Path $folder 'inner.txt')) -ceq 'created') 'edit outside expected folder'
        Start-Response $req
        Send-Text $req $false 'nested edit complete'
        Complete-Response $req $false $false
        Confirm-Unload $listener $client 'llama3.2'
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 0) "nested task $($r.ErrorText)"
        Stop-Client $client
        $client = Start-Client ($opts + '--resume') @('n','verify from repository root','/quit')
        $req = Receive-Request $listener $client
        $system = $req.Body.messages[0].content
        Confirm-Result ($system.Contains('pkg/inside/inner.txt') -and !$system.Contains('Declined fixture preference')) 'repo-relative edits or memory scope'
        Start-Response $req
        Send-Text $req $false 'done'
        Complete-Response $req $false $false
        Confirm-Unload $listener $client 'llama3.2'
        $r = Read-Result $client
        Confirm-Result ($r.Code -eq 0) "nested resume $($r.ErrorText)"
        Write-Host 'PASS  nested launch, root policies, scoped Git status, denied memory and repository-relative resume'
    } finally {
        if ($req) { $req.Socket.Dispose() }
        $listener.Stop()
        Stop-Client $client
    }
}

[void][IO.Directory]::CreateDirectory($dir)
try {
    Test-Invocation @('--version') 0 '1.0.4'
    Test-Invocation @('--provider','ollama','--base-url','http://127.0.0.1:1') 0 'Hi! What would you like' @('hi','/exit')
    Test-Invocation @('--provider','ollama') 1 'Use /sessions with no arguments' @('/sessions bad')
    Test-Invocation @('--help') 0 '--base-url'
    Test-Invocation @('--provider','invalid') 2 'Choose --provider'
    Test-Invocation @('--provider','openai') 2 'OPENAI_API_KEY'
    Test-Invocation @('--provider','anthropic') 2 'ANTHROPIC_API_KEY'
    Test-Invocation @('--provider','nim') 2 'NVIDIA_API_KEY'
    Test-Invocation @('--provider','groq','--model','test') 2 'GROQ_API_KEY'
    Test-Invocation @('--provider','openrouter','--model','test') 2 'OPENROUTER_API_KEY'
    Test-Invocation @('--provider','custom') 2 'CUSTOM_BASE_URL'
    Test-Invocation @('--provider','custom','--endpoint','http://localhost:8000/v2/generate') 2 '--model'
    Test-Invocation @('--provider','custom','--model','a','--base-url','http://untrusted.local') 2 'Use HTTPS'
    Test-Invocation @('--provider','custom','--model','a','--endpoint','http://localhost:0') 2 'API port'
    Test-Invocation @('--provider','ollama','--color','--no-color') 2 'either --color or --no-color'
    Test-Invocation @('--provider','ollama') 0 'NVIDIA_API_KEY' @('/providers','/quit')
    Test-Invocation @('--provider','ollama','--context-window','512') 2 'Choose --context-window'
    Test-Invocation @('--provider','ollama','--resume','--session','x') 2 'either --resume'
    Test-Invocation @('--provider','ollama','--session','missing') 2 'No matching session'
    Test-Invocation @('--provider','ollama','--no-color') 0 'Cleared conversation' @('/help','/clear','/quit')
    Test-Invocation @('--provider','ollama') 0 'Auto-compact' @('/context','/quit')
    Test-Invocation @('--provider','ollama') 0 'standing approvals' @('/status','/exit')
    Test-Invocation @('--provider','ollama') 0 'Reloaded instructions' @('/reload','/exit')
    Test-Invocation @('--provider','ollama') 0 'No standing approvals' @('/permissions reset','/permissions','/quit')
    Test-Invocation @('--provider','ollama') 0 'Revoked standing approvals' @('/permissions    reset','/exit')
    Test-Invocation @('--provider','ollama') 0 'Cleared repository memory' @("/memory`t  clear",'/quit')
    Test-Invocation @('--provider','ollama') 0 'Model local-test' @("/model`tlocal-test",'/exit')
    Test-Invocation @('--provider','ollama') 1 'No matching session' @('/resume missing')
    Test-Invocation @('--provider','ollama') 0 'Use /repo to browse' @('i wana work on a different folder','/quit')
    Test-Invocation @('--provider','ollama') 1 'Cannot open' @('/cd nonexistent-folder')
    $other = [IO.Directory]::CreateDirectory((Join-Path $sandbox 'Garden 🥔')).FullName
    Test-Invocation @('--provider','ollama') 0 'Standing approvals reset' @('/cd "../Garden 🥔"','/repo','/quit')
    Test-Invocation @('--provider','ollama') 0 'Garden 🥔' @("/repo $other",'/status','/quit')
    Test-Invocation @('--provider','ollama') 0 'Created folder' @('/mkdir "../New 🥔/app folder"','/pwd','/quit')
    $created = Join-Path $sandbox 'New 🥔/app folder'
    Confirm-Result ([IO.Directory]::Exists($created)) 'nested directory actually created'
    Test-Invocation @('--provider','ollama') 1 'already exists' @("/mkdir $created")
    Test-Invocation @('--provider','ollama') 1 'No previous folder' @('/cd -')
    Test-Invocation @('--provider','ollama') 0 $dir @("/cd $created",'/cd -','/pwd','/quit')
    Test-Invocation @('--provider','ollama') 1 'Use /mkdir' @('/mkdir')
    Test-Invocation @('--provider','ollama') 0 'Use /repo' @('how do i change the path?','/quit')
    Test-Invocation @('--provider','ollama') 1 'Did you mean /status?' @('/stat')
    $bad = [IO.Directory]::CreateDirectory((Join-Path $sandbox 'bad config')).FullName
    [IO.File]::WriteAllText((Join-Path $bad 'potato.mcp.json'), '{broken')
    Test-Invocation @('--provider','ollama') 0 'Malformed potato.mcp.json' @("/cd $bad",'/pwd','/quit')
    if ($IsWindows) {
        Test-Invocation @('--provider','ollama') 1 'cannot end' @('/cd " ."')
    }
    Test-FolderSwitch
    Test-Conversation anthropic $true
    Test-Conversation openai $true
    Test-Conversation ollama $true
    Test-Conversation nvidia $true
    Test-Conversation groq $true
    Test-Conversation openrouter $true
    Test-Conversation custom $true
    Test-Conversation custom-anthropic $true
    Test-CustomJson openai
    Test-CustomJson anthropic
    Test-ChatOnly
    Test-Stop
    if ($IsWindows) { Test-TerminalLoss }
    Test-Conversation anthropic $false
    Test-BrokenResponse '401'
    Test-BrokenResponse '404'
    Test-BrokenResponse '429'
    Test-BrokenResponse 'truncated stream'
    Test-Context
    Test-AutoCompact
    Test-Extensions
    Test-Subdirectory
} finally {
    $target = Get-Item -LiteralPath $sandbox -Force
    if ($target.Name -cne $sandboxName -or $target.LinkType -or
        $target.Parent.FullName -ne [IO.Path]::TrimEndingDirectorySeparator($root) -or
        $target.FullName -ne [IO.Path]::GetFullPath($sandbox)) { throw 'Unexpected scratch directory' }
    Remove-Item -LiteralPath $target.FullName -Recurse -Force
}
