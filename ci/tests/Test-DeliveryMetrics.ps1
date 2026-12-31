$ErrorActionPreference = 'Stop'
$modulePath = Join-Path $PSScriptRoot '..\DeliveryMetrics.psm1'
Import-Module -Name $modulePath -Force

$script:assertionCount = 0

function Assert-Equal {
    param($Actual, $Expected, [string] $Message)
    $script:assertionCount++
    if ($Actual -ne $Expected) {
        throw "$Message Expected '$Expected'; got '$Actual'."
    }
}

function Assert-Throws {
    param([scriptblock] $Action, [string] $Message)
    $script:assertionCount++
    $threw = $false
    try {
        & $Action
    } catch {
        $threw = $true
    }
    if (-not $threw) { throw $Message }
}

function New-TestEvent {
    param(
        [string] $Id,
        [string] $Type,
        [string] $Revision,
        [string] $BuildId,
        [string] $DeploymentId,
        [string] $Version,
        [string] $Environment,
        [string] $Timestamp,
        [string] $Status = 'success'
    )
    return [pscustomobject][ordered]@{
        eventId = $Id
        eventType = $Type
        revision = $Revision
        buildId = $BuildId
        deploymentId = $DeploymentId
        version = $Version
        environment = $Environment
        timestamp = $Timestamp
        status = $Status
        source = 'unit-test-fixture'
    }
}

$revisionV1 = '1111111111111111111111111111111111111111'
$revisionV2 = '2222222222222222222222222222222222222222'
$revisionOther = '3333333333333333333333333333333333333333'
$start = [DateTimeOffset]::Parse('2026-01-01T00:00:00Z')
$end = [DateTimeOffset]::Parse('2026-01-02T00:00:00Z')
$events = @(
    (New-TestEvent 'commit-v1' 'commit' $revisionV1 '' '' '' '' '2026-01-01T00:00:00Z'),
    (New-TestEvent 'build-v1' 'build' $revisionV1 'build-v1' '' '' '' '2026-01-01T00:05:00Z'),
    (New-TestEvent 'deployment-v1' 'deployment' $revisionV1 'build-v1' 'deploy-v1' 'V1' 'recette' '2026-01-01T00:10:00Z'),
    (New-TestEvent 'commit-v2' 'commit' $revisionV2 '' '' '' '' '2026-01-01T00:00:00Z'),
    (New-TestEvent 'build-v2' 'build' $revisionV2 'build-v2' '' '' '' '2026-01-01T00:04:00Z'),
    (New-TestEvent 'deployment-v2' 'deployment' $revisionV2 'build-v2' 'deploy-v2' 'V2' 'recette' '2026-01-01T00:13:00Z'),
    (New-TestEvent 'failed-deployment' 'deployment' $revisionV2 'build-v2' 'deploy-failed' 'V2' 'recette' '2026-01-01T00:14:00Z' 'failure'),
    (New-TestEvent 'staging-deployment' 'deployment' $revisionV2 'build-v2' 'deploy-staging' 'V2' 'staging' '2026-01-01T00:15:00Z'),
    (New-TestEvent 'outside-deployment' 'deployment' $revisionV2 'build-v2' 'deploy-outside' 'V2' 'recette' '2026-01-02T00:00:00Z')
)

$metrics = Get-DeliveryMetrics -Events ($events + $events[5]) -PeriodStart $start -PeriodEnd $end
Assert-Equal $metrics.commitsObserved 2 'Commit count must be distinct by revision.'
Assert-Equal $metrics.buildsExecuted 2 'Build count must be distinct by buildId.'
Assert-Equal $metrics.successfulRecipeDeployments 2 'Only unique successful recette deployments in the half-open period count.'
Assert-Equal $metrics.deploymentFrequencyPerDay 2 'Frequency is successful recette deployments per observation day.'
Assert-Equal $metrics.eligibleLeadTimeSamples 1 'V1 must not enter the Lead Time sample.'

$v1Result = $metrics.leadTimeRows | Where-Object { $_.version -eq 'V1' }
$v2Result = $metrics.leadTimeRows | Where-Object { $_.version -eq 'V2' }
Assert-Equal $v1Result.eligible $false 'V1 must be explicitly excluded.'
Assert-Equal $v1Result.exclusionReason.Contains('explicitly excluded') $true 'V1 must include an explicit exclusion reason.'
Assert-Equal $v2Result.leadTimeMinutes '13.00' 'V2 must calculate to 13 minutes for the supplied reference case.'
Assert-Equal $v2Result.eligible $true 'A valid V2 commit/build/deployment chain must be eligible.'

$mismatchedRevisionEvents = @($events) + @(
    (New-TestEvent 'deployment-mismatch' 'deployment' $revisionOther 'build-v2' 'deploy-mismatch' 'V3' 'recette' '2026-01-01T00:20:00Z')
)
Assert-Throws {
    Get-DeliveryMetrics -Events $mismatchedRevisionEvents -PeriodStart $start -PeriodEnd $end | Out-Null
} 'A deployment must not associate with a build from another revision.'

$missingBuildEvents = @(
    (New-TestEvent 'commit-missing-build' 'commit' $revisionV2 '' '' '' '' '2026-01-01T00:00:00Z'),
    (New-TestEvent 'deployment-missing-build' 'deployment' $revisionV2 'not-recorded' 'deploy-no-build' 'V2' 'recette' '2026-01-01T00:13:00Z')
)
$missingBuildMetrics = Get-DeliveryMetrics -Events $missingBuildEvents -PeriodStart $start -PeriodEnd $end
Assert-Equal $missingBuildMetrics.successfulRecipeDeployments 1 'A successful evidenced recette deployment counts even without its build event.'
Assert-Equal $missingBuildMetrics.eligibleLeadTimeSamples 0 'A deployment without its matching build must not produce Lead Time.'
Assert-Equal $missingBuildMetrics.leadTimeRows[0].eligible $false 'Missing build linkage must leave the sample ineligible.'

$duplicateDeploymentEvents = @($events) + @(
    (New-TestEvent 'duplicate-deployment-event' 'deployment' $revisionV2 'build-v2' 'deploy-v2' 'V2' 'recette' '2026-01-01T00:13:00Z')
)
$duplicateDeploymentMetrics = Get-DeliveryMetrics -Events $duplicateDeploymentEvents -PeriodStart $start -PeriodEnd $end
Assert-Equal $duplicateDeploymentMetrics.successfulRecipeDeployments 2 'A repeated deploymentId must count once even with a different eventId.'
$conflictingDeploymentEvents = @($events) + @(
    (New-TestEvent 'conflicting-deployment-event' 'deployment' $revisionV2 'build-v2' 'deploy-v2' 'V2' 'recette' '2026-01-01T00:14:00Z')
)
Assert-Throws {
    Get-DeliveryMetrics -Events $conflictingDeploymentEvents -PeriodStart $start -PeriodEnd $end | Out-Null
} 'Conflicting records for one deploymentId must be rejected.'

$incompleteEventPath = Join-Path $env:TEMP ("c06-incomplete-" + [Guid]::NewGuid().ToString('N') + '.jsonl')
try {
    $incomplete = $events[0] | Select-Object * -ExcludeProperty buildId
    $incomplete | ConvertTo-Json -Compress | Set-Content -LiteralPath $incompleteEventPath -Encoding UTF8
    Assert-Throws {
        Read-DeliveryEvents -LiteralPath $incompleteEventPath | Out-Null
    } 'Incomplete event records must be rejected.'

    $withoutOffset = $events[0] | Select-Object *
    $withoutOffset.timestamp = '2026-01-01T00:00:00'
    Assert-Throws {
        ConvertTo-DeliveryEvent -InputObject $withoutOffset | Out-Null
    } 'Event timestamps without an explicit ISO-8601 offset must be rejected.'
} finally {
    Remove-Item -LiteralPath $incompleteEventPath -Force -ErrorAction SilentlyContinue
}

$exportPath = Join-Path $env:TEMP ("c06-export-" + [Guid]::NewGuid().ToString('N') + '.jsonl')
try {
    Export-DeliveryEvents -Events $events -LiteralPath $exportPath
    $roundTrip = @(Read-DeliveryEvents -LiteralPath $exportPath)
    Assert-Equal $roundTrip.Count $events.Count 'JSONL export must preserve all event records.'
} finally {
    Remove-Item -LiteralPath $exportPath -Force -ErrorAction SilentlyContinue
}

$currentSnapshot = [pscustomobject]@{
    phase = 'after'
    periodStart = $start.ToString('o')
    periodEnd = $end.ToString('o')
    executedAt = '2026-01-02T01:00:00Z'
    commitsObserved = 2
    buildsExecuted = 2
    successfulRecipeDeployments = 2
    eligibleLeadTimeSamples = 1
    averageLeadTimeMinutes = 13
    deploymentFrequencyPerDay = 2
    cacheState = 'warm'
}
$comparison = @(New-DeliveryComparisonRows -CurrentSnapshot $currentSnapshot)
Assert-Equal $comparison[0].resultStatus 'NOT_AVAILABLE' 'A missing before run must not be presented as measured.'
Assert-Equal $comparison[1].cacheState 'warm' 'The after run must preserve its observed cache state.'
Assert-Equal $comparison[1].commitsObserved 2 'The comparison must preserve the measured commit sample count.'
Assert-Equal $comparison[1].buildsExecuted 2 'The comparison must preserve the measured build sample count.'
$beforeSnapshot = $currentSnapshot | Select-Object *
$beforeSnapshot.phase = 'before'
$beforeRunComparison = @(New-DeliveryComparisonRows -CurrentSnapshot $beforeSnapshot)
Assert-Equal $beforeRunComparison[0].resultStatus 'OBSERVED' 'A before execution must be visible in its own comparison file.'
Assert-Equal $beforeRunComparison[1].resultStatus 'NOT_AVAILABLE' 'An after execution must not be fabricated during a before run.'
$comparisonWithBaseline = @(New-DeliveryComparisonRows -CurrentSnapshot $currentSnapshot -BeforeSnapshot $beforeSnapshot)
Assert-Equal $comparisonWithBaseline[0].resultStatus 'OBSERVED' 'A supplied before snapshot must be included.'
$unequalBeforeSnapshot = $beforeSnapshot | Select-Object *
$unequalBeforeSnapshot.periodStart = '2026-01-01T12:00:00Z'
Assert-Throws {
    New-DeliveryComparisonRows -CurrentSnapshot $currentSnapshot -BeforeSnapshot $unequalBeforeSnapshot | Out-Null
} 'Before and after periods of different duration must not be compared.'
Assert-Throws {
    New-DeliveryComparisonRows -CurrentSnapshot $currentSnapshot -BeforeSnapshot $currentSnapshot | Out-Null
} 'An after-run snapshot must not be accepted as the before-run baseline.'

Write-Host "Delivery Metrics unit tests passed: $script:assertionCount assertions."
