$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$eventsPath = Join-Path $repoRoot 'docs/reports/chantier-04/deployment-events.jsonl'
$statePath = Join-Path $repoRoot 'target/gitops/state.json'
$healthPath = Join-Path $repoRoot 'docs/reports/chantier-04/health-check.json'
$healthUrl = 'http://127.0.0.1:18080/health'

$events = @(
    Get-Content -LiteralPath $eventsPath |
        Where-Object { $_.Trim() } |
        ForEach-Object { $_ | ConvertFrom-Json }
)
$expected = @(
    @{ Action = 'APPLY'; Version = 'V2'; Revision = 1 },
    @{ Action = 'APPLY_CANDIDATE'; Version = 'V3'; Revision = 2 },
    @{ Action = 'ROLLBACK'; Version = 'V2'; Revision = 3 }
)

if ($events.Count -ne $expected.Count) {
    throw "Expected exactly $($expected.Count) deployment events; got $($events.Count)"
}

for ($index = 0; $index -lt $expected.Count; $index++) {
    $event = $events[$index]
    $wanted = $expected[$index]
    if ($event.action -ne $wanted.Action -or
        $event.version -ne $wanted.Version -or
        [int] $event.deploymentRevision -ne $wanted.Revision -or
        $event.mode -ne 'LOCAL_PROCESS_SIMULATION' -or
        -not $event.healthy) {
        throw "Unexpected deployment event at index $index`: $($event | ConvertTo-Json -Compress)"
    }
    Write-Host "Verified $($event.action): $($event.version) revision $($event.deploymentRevision) ($($event.mode))."
}

$state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
if ($state.mode -ne 'LOCAL_PROCESS_SIMULATION' -or
    $state.version -ne 'V2' -or
    [int] $state.deploymentRevision -ne 3 -or
    -not $state.healthy) {
    throw 'Final state is not healthy V2 revision 3 in local simulation mode'
}
Write-Host 'Final state verified: healthy V2 revision 3.'

$response = Invoke-RestMethod -Method Get -Uri $healthUrl -TimeoutSec 5
if ($response.status -ne 'UP' -or
    $response.version -ne 'V2' -or
    [string] $response.deploymentRevision -ne '3') {
    throw "Unexpected final /health response: $($response | ConvertTo-Json -Compress)"
}

$evidence = [ordered]@{
    capturedAt = (Get-Date).ToString('o')
    request = "GET $healthUrl"
    response = $response
}
$evidence | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $healthPath -Encoding UTF8
Write-Host "GET /health: HTTP 200, status=$($response.status), version=$($response.version), deploymentRevision=$($response.deploymentRevision)."
