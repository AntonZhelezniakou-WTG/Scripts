# Grant-ClaudeFolderTrust of Common\AgentWork.ps1: the answer of the trust dialog of Claude Code for the folder of an
# agent pane, in .claude.json of a scratch CLAUDE_CONFIG_DIR. Nothing without the file; a new entry with the fields of a
# new project; the answer in an entry that has another one, with its other fields; no write when the file has the
# answer; the other content of the file unchanged (keys that differ only in the letter case, text other than ASCII,
# large numbers, and dates); the key of the real path of a folder below a junction and of a folder in another letter
# case; the lock of Claude Code (<file>.lock): a wait for it, no change while another process holds it, and no lock and
# no temporary file left after a problem. The test loads the script into its own process.
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$root = New-TestRoot 'ClaudeTrust'
$folders = Set-TestEnvironment $root
. (Join-Path $testScripts 'Common\AgentWork.ps1')

$config = Join-Path $folders.Claude '.claude.json'
$lock = "$config.lock"
$work = Join-Path $root 'Work'
$folder = Join-Path $work 'Folder'
$null = New-Item -ItemType Directory -Force $folder
$key = $folder.Replace('\', '/')
$other = '{"numStartups":12,"firstStartTime":"2026-08-04T08:56:06.123Z","big":12345678901234567890,"name":"Антон <a&b>","projects":{"C:/x/CargoWise":{"hasTrustDialogAccepted":true,"allowedTools":["Bash"]},"c:/x/CargoWise":{"hasTrustDialogAccepted":false}}}'
$fresh = '{"allowedTools":[],"mcpContextUris":[],"mcpServers":{},"enabledMcpjsonServers":[],"disabledMcpjsonServers":[],"hasTrustDialogAccepted":true,"hasClaudeMdExternalIncludesApproved":false,"hasClaudeMdExternalIncludesWarningShown":false}'

# The file as compact JSON, without the entries of Keys. The comma keeps the JSON object: PowerShell would enumerate it.
function Get-ConfigText {
	param([string[]]$Keys)
	$node = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($config))
	foreach ($name in $Keys) { $null = $node['projects'].AsObject().Remove($name) }
	$node.ToJsonString()
}
function Get-EntryText {
	param([string]$Name)
	$entry = ([Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($config)))['projects'][$Name]
	if ($entry) { $entry.ToJsonString() }
}
function Get-Compact { param([string]$Text) [Text.Json.Nodes.JsonNode]::Parse($Text).ToJsonString() }
function Get-Leftovers { @(Get-ChildItem -LiteralPath $folders.Claude -Force | Where-Object { $_.Name -like '.claude.json.*' -and $_.Name -ne '.claude.json.lock' } | ForEach-Object Name) }
function Invoke-Grant {
	param([string]$Path, [double]$LockSeconds = 5)
	@(Grant-ClaudeFolderTrust $Path 'Test' -LockSeconds $LockSeconds 6>&1 | ForEach-Object { "$_" }) -join "`n"
}

# ---- No file ----
$case = 'no file'
$said = Invoke-Grant $folder
Assert-Test "$case`: no file, and no message" (-not (Test-Path -LiteralPath $config) -and -not $said -and -not (Test-Path -LiteralPath $lock)) $said

# ---- A new entry ----
$case = 'new entry'
[IO.File]::WriteAllText($config, $other)
$said = Invoke-Grant $folder
Assert-Test "$case`: the entry of a new project with the answer" ((Get-EntryText $key) -eq (Get-Compact $fresh)) "$(Get-EntryText $key) :: $said"
Assert-Test "$case`: the other content stays" ((Get-ConfigText @($key)) -eq (Get-Compact $other)) (Get-ConfigText @($key))
$text = [IO.File]::ReadAllText($config)
Assert-Test "$case`: indented by two spaces, and the text other than ASCII without escapes" ($text -match '(?m)^  "numStartups": 12,' -and $text.Contains('"Антон <a&b>"') -and $text.Contains('12345678901234567890') -and $text.Contains('"2026-08-04T08:56:06.123Z"')) $text
Assert-Test "$case`: no lock, no temporary file, and no message" (-not (Test-Path -LiteralPath $lock) -and -not (Get-Leftovers).Count -and -not $said) "$((Get-Leftovers) -join ', ') :: $said"

# ---- The answer is there ----
$case = 'trusted'
$before = [IO.File]::ReadAllBytes($config)
$time = (Get-Item -LiteralPath $config -Force).LastWriteTimeUtc
Start-Sleep -Milliseconds 20
$said = Invoke-Grant $folder
Assert-Test "$case`: no write" ([Convert]::ToBase64String([IO.File]::ReadAllBytes($config)) -eq [Convert]::ToBase64String($before) -and (Get-Item -LiteralPath $config -Force).LastWriteTimeUtc -eq $time -and -not $said) $said

# ---- An entry with another answer ----
$case = 'entry without the answer'
$second = Join-Path $work 'Second'
$null = New-Item -ItemType Directory -Force $second
$secondKey = $second.Replace('\', '/')
[IO.File]::WriteAllText($config, "{`"projects`":{`"$secondKey`":{`"hasTrustDialogAccepted`":false,`"allowedTools`":[`"Edit`"],`"lastCost`":1.5}}}")
$said = Invoke-Grant "$second\"
Assert-Test "$case`: the answer, with the other fields" ((Get-EntryText $secondKey) -eq '{"hasTrustDialogAccepted":true,"allowedTools":["Edit"],"lastCost":1.5}') "$(Get-EntryText $secondKey) :: $said"
Assert-Test "$case`: no other key, also for the path with a separator at the end" (([Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($config)))['projects'].AsObject().Count -eq 1) ([IO.File]::ReadAllText($config))

# ---- A folder below a junction, and another letter case ----
$case = 'junction'
$target = Join-Path $root 'Target'
$null = New-Item -ItemType Directory -Force (Join-Path $target 'Real')
$link = Join-Path $root 'Link'
$null = New-Item -ItemType $(if ($IsLinux) { 'SymbolicLink' } else { 'Junction' }) -Path $link -Target $target
# The letter case makes another folder in Linux.
$linkName = if ($IsLinux) { 'Real' } else { 'real' }
[IO.File]::WriteAllText($config, '{"projects":{}}')
$said = Invoke-Grant (Join-Path $link $linkName)
$linkKey = (Join-Path $link $linkName).Replace('\', '/')
$realKey = (Join-Path $target 'Real').Replace('\', '/')
Assert-Test "$case`: the path through the link, and the real path in the letter case of the disk" ((Get-EntryText $linkKey) -eq (Get-Compact $fresh) -and (Get-EntryText $realKey) -eq (Get-Compact $fresh)) "$([IO.File]::ReadAllText($config)) :: $said"
if (-not $IsLinux) {
	$case = 'letter case'
	$lower = $folder.ToLowerInvariant()
	$said = Invoke-Grant $lower
	$disk = Get-RealFolderPath $lower
	Assert-Test "$case`: the path as given, and the path of the disk" ((Get-EntryText $lower.Replace('\', '/')) -eq (Get-Compact $fresh) -and $disk -and $disk -cne $lower -and (Get-EntryText $disk.Replace('\', '/')) -eq (Get-Compact $fresh)) "$disk :: $([IO.File]::ReadAllText($config)) :: $said"
}

# ---- The lock ----
$case = 'lock held'
[IO.File]::WriteAllText($config, $other)
$null = New-Item -ItemType Directory -Force $lock
$watch = [Diagnostics.Stopwatch]::StartNew()
$said = Invoke-Grant $folder -LockSeconds 1
Assert-Test "$case`: no change after the wait, and a message" ([IO.File]::ReadAllText($config) -eq $other -and $watch.Elapsed.TotalSeconds -ge 1 -and $said -match 'could not mark .* as trusted for Claude \(another process held .*\.lock for 1 seconds\): Claude asks') $said
Assert-Test "$case`: the lock of the other process stays, and no folder of the function" ((Test-Path -LiteralPath $lock) -and -not (Get-Leftovers).Count) ((Get-Leftovers) -join ', ')

$case = 'lock released'
$job = Start-ThreadJob -ScriptBlock { Start-Sleep -Milliseconds 600; [IO.Directory]::Delete($using:lock) }
$said = Invoke-Grant $folder
$null = Wait-Job $job
Remove-Job $job
Assert-Test "$case`: the answer after the wait, and no lock" ((Get-EntryText $key) -eq (Get-Compact $fresh) -and -not (Test-Path -LiteralPath $lock) -and -not $said) "$(Get-EntryText $key) :: $said"

# ---- A problem ----
$case = 'no JSON object'
[IO.File]::WriteAllText($config, '[1,2]')
$said = Invoke-Grant $folder
Assert-Test "$case`: no change, a message, no lock, and no temporary file" ([IO.File]::ReadAllText($config) -eq '[1,2]' -and $said -match 'holds no JSON object' -and -not (Test-Path -LiteralPath $lock) -and -not (Get-Leftovers).Count) $said

Complete-Test
