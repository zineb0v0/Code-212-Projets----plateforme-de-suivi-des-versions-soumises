param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Start', 'Finish')]
    [string] $Mode,
    [string] $BuildStatus
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$reportDirectory = Join-Path $repoRoot 'docs/reports/chantier-06'
$contextPath = Join-Path $reportDirectory 'run-context.json'
$executionLogPath = Join-Path $reportDirectory 'execution.log'
$modulePath = Join-Path $PSScriptRoot 'DeliveryMetrics.psm1'
Import-Module -Name $modulePath -Force

function Write-JsonFile {
    param($Value, [string] $LiteralPath, [int] $Depth = 8)

    $parent = Split-Path -Parent $LiteralPath
    if (-not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    $Value | ConvertTo-Json -Depth $Depth |
        Set-Content -LiteralPath $LiteralPath -Encoding UTF8
}

function Write-ExecutionLog {
    param([string] $Message)

    $line = "$(Get-Date -Format o) $Message"
    Add-Content -LiteralPath $executionLogPath -Value $line -Encoding UTF8
    Write-Host $line
}

function Resolve-OptionalInputPath {
    param([string] $Value, [string] $Description)

    if (-not $Value -or -not $Value.Trim()) { return '' }
    $candidate = if ([System.IO.Path]::IsPathRooted($Value)) {
        $Value
    } else {
        Join-Path $repoRoot $Value
    }
    if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
        throw "$Description does not exist: $candidate"
    }
    return (Resolve-Path -LiteralPath $candidate).Path
}

function Get-LocalMavenCacheState {
    $mavenRepository = Join-Path $env:USERPROFILE '.m2\repository'
    if (-not (Test-Path -LiteralPath $mavenRepository -PathType Container)) {
        return 'cold'
    }
    $firstEntry = Get-ChildItem -LiteralPath $mavenRepository -Force -ErrorAction Stop |
        Select-Object -First 1
    if ($firstEntry) { return 'warm' }
    return 'cold'
}

function Get-GitRevision {
    $revision = & git -C $repoRoot rev-parse HEAD
    if ($LASTEXITCODE -ne 0 -or $revision -notmatch '^(?:[0-9a-fA-F]{40}|[0-9a-fA-F]{64})$') {
        throw 'Could not determine the current full Git revision.'
    }
    return $revision.Trim().ToLowerInvariant()
}

function Get-CommitEvent {
    param([string] $Revision)

    $gitLine = & git -C $repoRoot show -s '--format=%H%x09%cI' $Revision 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $gitLine) { return $null }
    $parts = ([string] $gitLine).Split("`t")
    if ($parts.Count -ne 2 -or $parts[0] -ne $Revision) {
        throw "Could not parse Git commit timestamp for revision '$Revision'."
    }
    return [pscustomobject][ordered]@{
        eventId = "commit:$Revision"
        eventType = 'commit'
        revision = $Revision
        buildId = ''
        deploymentId = ''
        version = ''
        environment = ''
        timestamp = $parts[1]
        status = 'success'
        source = 'git'
    }
}

function Get-CommitsInPeriod {
    param([DateTimeOffset] $Start, [DateTimeOffset] $End)

    $since = $Start.ToUniversalTime().ToString('o')
    $until = $End.ToUniversalTime().ToString('o')
    $lines = @(& git -C $repoRoot log "--since=$since" "--until=$until" '--format=%H%x09%cI' HEAD)
    if ($LASTEXITCODE -ne 0) { throw 'Could not enumerate commits in the observation period.' }

    $events = [System.Collections.Generic.List[object]]::new()
    foreach ($line in $lines) {
        if (-not $line) { continue }
        $parts = ([string] $line).Split("`t")
        if ($parts.Count -ne 2) { throw "Could not parse Git log entry: $line" }
        $commitTime = [DateTimeOffset]::Parse(
            $parts[1],
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind
        )
        if ($commitTime -lt $Start -or $commitTime -ge $End) { continue }
        $events.Add([pscustomobject][ordered]@{
            eventId = "commit:$($parts[0].ToLowerInvariant())"
            eventType = 'commit'
            revision = $parts[0].ToLowerInvariant()
            buildId = ''
            deploymentId = ''
            version = ''
            environment = ''
            timestamp = $parts[1]
            status = 'success'
            source = 'git'
        })
    }
    return @($events.ToArray())
}

function Write-CsvFile {
    param(
        [object[]] $Rows,
        [string] $LiteralPath,
        [string] $Header
    )

    if ($Rows.Count -gt 0) {
        $Rows | Export-Csv -LiteralPath $LiteralPath -NoTypeInformation -Encoding UTF8
    } else {
        Set-Content -LiteralPath $LiteralPath -Value $Header -Encoding UTF8
    }
}

if ($Mode -eq 'Start') {
    New-Item -ItemType Directory -Force -Path $reportDirectory | Out-Null
    Set-Content -LiteralPath $executionLogPath -Value '' -Encoding UTF8

    $phase = if ($env:C06_PHASE) { $env:C06_PHASE.Trim().ToLowerInvariant() } else { 'after' }
    if ($phase -notin @('before', 'after')) { throw "C06_PHASE must be 'before' or 'after'." }
    $days = 7
    if ($env:C06_OBSERVATION_DAYS) {
        $parsedDays = 0
        if (-not [int]::TryParse($env:C06_OBSERVATION_DAYS, [ref] $parsedDays) -or $parsedDays -lt 1) {
            throw 'C06_OBSERVATION_DAYS must be a positive integer.'
        }
        $days = $parsedDays
    }

    $startText = $env:C06_PERIOD_START_UTC
    $endText = $env:C06_PERIOD_END_UTC
    if ([bool] $startText -ne [bool] $endText) {
        throw 'Set both C06_PERIOD_START_UTC and C06_PERIOD_END_UTC, or leave both empty.'
    }
    if ($startText) {
        $periodStart = [DateTimeOffset]::Parse(
            $startText,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind
        ).ToUniversalTime()
        $periodEnd = [DateTimeOffset]::Parse(
            $endText,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind
        ).ToUniversalTime()
        if ($periodEnd -le $periodStart) { throw 'The observation end must be after its start.' }
    } else {
        $periodEnd = $null
        $periodStart = [DateTimeOffset]::UtcNow.AddDays(-$days)
    }

    $workingTreeDirty = [bool] (& git -C $repoRoot status --porcelain --untracked-files=all)
    $buildId = if ($env:BUILD_TAG) {
        $env:BUILD_TAG.Trim()
    } elseif ($env:JOB_NAME -and $env:BUILD_NUMBER) {
        "$($env:JOB_NAME)#$($env:BUILD_NUMBER)"
    } else {
        'local-' + [Guid]::NewGuid().ToString('N')
    }
    $context = [ordered]@{
        runId = $buildId
        phase = $phase
        buildId = $buildId
        revision = Get-GitRevision
        startedAt = [DateTimeOffset]::UtcNow.ToString('o')
        periodStart = $periodStart.ToString('o')
        periodEnd = if ($periodEnd) { $periodEnd.ToString('o') } else { '' }
        periodDays = $days
        cacheState = Get-LocalMavenCacheState
        workingTreeDirty = $workingTreeDirty
        historicalEventsPath = Resolve-OptionalInputPath $env:C06_HISTORICAL_EVENTS_PATH 'Historical events file'
        deploymentEventsPath = Resolve-OptionalInputPath $env:C06_DEPLOYMENT_EVENTS_PATH 'Deployment events file'
        beforeSnapshotPath = Resolve-OptionalInputPath $env:C06_BEFORE_SNAPSHOT_PATH 'Before-run snapshot'
    }
    Write-JsonFile -Value $context -LiteralPath $contextPath
    Write-ExecutionLog "START phase=$phase buildId=$buildId revision=$($context.revision) cacheState=$($context.cacheState)"
    Write-ExecutionLog "OBSERVATION start=$($context.periodStart) end=$(if ($context.periodEnd) { $context.periodEnd } else { 'finish-time' })"
    Write-Host "Delivery Metrics context created: $contextPath"
    exit 0
}

if (-not (Test-Path -LiteralPath $contextPath -PathType Leaf)) {
    throw "Delivery Metrics run context is missing: $contextPath"
}
$context = Get-Content -LiteralPath $contextPath -Raw -Encoding UTF8 | ConvertFrom-Json
$finishTime = [DateTimeOffset]::UtcNow
if ($context.periodEnd) {
    $periodStart = [DateTimeOffset]::Parse($context.periodStart)
    $periodEnd = [DateTimeOffset]::Parse($context.periodEnd)
} else {
    $periodEnd = $finishTime.AddTicks(1)
    $periodStart = $periodEnd.AddDays(-[int] $context.periodDays)
}
if ($periodEnd -le $periodStart) { throw 'The observation period is not positive.' }

$statusText = if ($BuildStatus) { $BuildStatus } elseif ($env:C06_BUILD_STATUS) { $env:C06_BUILD_STATUS } else { '' }
if (-not $statusText) { throw 'Provide the observed Jenkins/Maven build status in BuildStatus or C06_BUILD_STATUS.' }
$buildStatus = switch ($statusText.Trim().ToLowerInvariant()) {
    { $_ -in @('success', 'successful') } { 'success'; break }
    { $_ -in @('unstable') } { 'unstable'; break }
    { $_ -in @('aborted', 'cancelled', 'canceled') } { 'aborted'; break }
    default { 'failure' }
}

$events = [System.Collections.Generic.List[object]]::new()
$events.AddRange([object[]] (Get-CommitsInPeriod -Start $periodStart -End $periodEnd))
$historicalEventsProvided = [bool] $context.historicalEventsPath
if ($context.historicalEventsPath) {
    $events.AddRange([object[]] (Read-DeliveryEvents -LiteralPath $context.historicalEventsPath))
}
$deploymentEventsProvided = [bool] $context.deploymentEventsPath
if ($context.deploymentEventsPath) {
    $deploymentEvents = @(Read-DeliveryEvents -LiteralPath $context.deploymentEventsPath)
    foreach ($event in $deploymentEvents) {
        if ($event.eventType -ne 'deployment') {
            throw "Deployment source contains a non-deployment event: $($event.eventId)"
        }
        $events.Add($event)
    }
}

$events.Add([pscustomobject][ordered]@{
    eventId = "build:$($context.buildId)"
    eventType = 'build'
    revision = $context.revision
    buildId = $context.buildId
    deploymentId = ''
    version = ''
    environment = ''
    timestamp = $finishTime.ToString('o')
    status = $buildStatus
    source = if ($env:BUILD_TAG) { 'jenkins' } else { 'powershell-local' }
})

$revisionsToResolve = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
$null = $revisionsToResolve.Add($context.revision)
foreach ($event in $events) {
    if ($event.eventType -eq 'deployment') { $null = $revisionsToResolve.Add($event.revision) }
}
$knownCommitRevisions = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($event in $events) {
    if ($event.eventType -eq 'commit') { $null = $knownCommitRevisions.Add($event.revision) }
}
foreach ($revision in $revisionsToResolve) {
    if ($knownCommitRevisions.Contains($revision)) { continue }
    $commitEvent = Get-CommitEvent -Revision $revision
    if ($commitEvent) { $events.Add($commitEvent) }
}

$eventPath = Join-Path $reportDirectory 'delivery-events.jsonl'
Export-DeliveryEvents -Events $events.ToArray() -LiteralPath $eventPath
$normalizedEvents = @(Read-DeliveryEvents -LiteralPath $eventPath)
$metrics = Get-DeliveryMetrics -Events $normalizedEvents -PeriodStart $periodStart -PeriodEnd $periodEnd

$leadTimePath = Join-Path $reportDirectory 'lead-time-results.csv'
Write-CsvFile -Rows @($metrics.leadTimeRows) -LiteralPath $leadTimePath `
    -Header 'deploymentId,revision,buildId,version,environment,deployedAt,commitAt,buildCompletedAt,leadTimeMinutes,eligible,exclusionReason'

$frequency = [ordered]@{
    observationStart = $metrics.periodStart
    observationEnd = $metrics.periodEnd
    observationDays = $metrics.periodDays
    successfulUniqueRecipeDeployments = $metrics.successfulRecipeDeployments
    frequency = $metrics.deploymentFrequencyPerDay
    unit = 'successful recette deployments per day'
    calculation = 'Unique successful deploymentId values with environment=recette and deployment timestamp in [start,end), divided by period days.'
    deploymentIds = $metrics.deploymentIds
}
Write-JsonFile -Value $frequency -LiteralPath (Join-Path $reportDirectory 'deployment-frequency.json')

$snapshot = [ordered]@{
    runId = $context.runId
    phase = $context.phase
    executedAt = $finishTime.ToString('o')
    buildId = $context.buildId
    buildStatus = $buildStatus
    revision = $context.revision
    periodStart = $metrics.periodStart
    periodEnd = $metrics.periodEnd
    periodDays = $metrics.periodDays
    commitsObserved = $metrics.commitsObserved
    buildsExecuted = $metrics.buildsExecuted
    successfulRecipeDeployments = $metrics.successfulRecipeDeployments
    eligibleLeadTimeSamples = $metrics.eligibleLeadTimeSamples
    averageLeadTimeMinutes = $metrics.averageLeadTimeMinutes
    deploymentFrequencyPerDay = $metrics.deploymentFrequencyPerDay
    cacheState = $context.cacheState
    workingTreeDirty = [bool] $context.workingTreeDirty
}
$snapshotPath = Join-Path $reportDirectory 'execution-snapshot.json'
Write-JsonFile -Value $snapshot -LiteralPath $snapshotPath

$beforeSnapshot = $null
if ($context.beforeSnapshotPath) {
    $beforeSnapshot = Get-Content -LiteralPath $context.beforeSnapshotPath -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($beforeSnapshot.phase -ne 'before') {
        throw "Before snapshot must have phase='before': $($context.beforeSnapshotPath)"
    }
}
$comparisonRows = @(New-DeliveryComparisonRows -CurrentSnapshot $snapshot -BeforeSnapshot $beforeSnapshot)
Write-CsvFile -Rows $comparisonRows -LiteralPath (Join-Path $reportDirectory 'before-after-comparison.csv') `
    -Header 'phase,observationStart,observationEnd,executedAt,commitsObserved,buildsExecuted,successfulRecipeDeployments,eligibleLeadTimeSamples,averageLeadTimeMinutes,deploymentFrequencyPerDay,cacheState,resultStatus'

$configuration = [ordered]@{
    runId = $context.runId
    phase = $context.phase
    buildStatus = $buildStatus
    buildId = $context.buildId
    revision = $context.revision
    observationStart = $metrics.periodStart
    observationEnd = $metrics.periodEnd
    observationDays = $metrics.periodDays
    eventSchema = 'JSONL with eventId, eventType, revision, buildId, deploymentId, version, environment, timestamp, status, source.'
    timestampRule = 'ISO-8601 with offset; observation interval is half-open [start,end).'
    excludedLeadTimeVersions = @('V1')
    deploymentFrequencyRule = 'Count distinct successful deploymentId values in environment recette; failed and non-recette events do not count.'
    leadTimeRule = 'Deployment timestamp minus commit timestamp, matched by exact revision SHA and the deployment buildId; requires successful build and chronological commit/build/deployment.'
    cacheState = $context.cacheState
    cacheStateMeaning = 'warm means the default Windows Maven local repository was non-empty before this run; cold means absent or empty. This is not a cache hit ratio.'
    workingTreeDirty = [bool] $context.workingTreeDirty
    historicalEventsProvided = $historicalEventsProvided
    deploymentEventsProvided = $deploymentEventsProvided
    beforeSnapshotProvided = [bool] $beforeSnapshot
    referenceCsvAvailable = $false
    referenceCsvNote = 'No C06 reference CSV was present in the inspected repository.'
}
Write-JsonFile -Value $configuration -LiteralPath (Join-Path $reportDirectory 'configuration.json')

$summary = [ordered]@{
    generatedAt = $finishTime.ToString('o')
    runId = $context.runId
    phase = $context.phase
    buildStatus = $buildStatus
    observationStart = $metrics.periodStart
    observationEnd = $metrics.periodEnd
    observationDays = $metrics.periodDays
    commitsObserved = $metrics.commitsObserved
    buildsExecuted = $metrics.buildsExecuted
    successfulRecipeDeployments = $metrics.successfulRecipeDeployments
    eligibleLeadTimeSamples = $metrics.eligibleLeadTimeSamples
    averageLeadTimeMinutes = $metrics.averageLeadTimeMinutes
    deploymentFrequencyPerDay = $metrics.deploymentFrequencyPerDay
    cacheState = $context.cacheState
    beforeComparisonStatus = if ($beforeSnapshot) { 'OBSERVED' } else { 'NOT_AVAILABLE' }
    referenceCsvAvailable = $false
    actualRecipeDeploymentEventsProvided = $deploymentEventsProvided
}
Write-JsonFile -Value $summary -LiteralPath (Join-Path $reportDirectory 'metrics-summary.json')

$leadTimeText = if ($null -ne $metrics.averageLeadTimeMinutes) {
    "$($metrics.averageLeadTimeMinutes) minutes sur $($metrics.eligibleLeadTimeSamples) echantillon(s) de livraison admissible(s)"
} else {
    'N/D (aucun echantillon de livraison admissible enregistre)'
}
$beforeText = if ($beforeSnapshot) {
    "Execution avant observee : commits=$($beforeSnapshot.commitsObserved), builds=$($beforeSnapshot.buildsExecuted), livraisons reussies en recette=$($beforeSnapshot.successfulRecipeDeployments), echantillons Lead Time admissibles=$($beforeSnapshot.eligibleLeadTimeSamples), Lead Time moyen=$($beforeSnapshot.averageLeadTimeMinutes), Deployment Frequency=$($beforeSnapshot.deploymentFrequencyPerDay)/jour, cache=$($beforeSnapshot.cacheState), periode=$($beforeSnapshot.periodStart) a $($beforeSnapshot.periodEnd), execution=$($beforeSnapshot.executedAt)."
} else {
    'Execution avant amelioration : NON DISPONIBLE; aucun snapshot historique avant n a ete fourni.'
}
$deploymentCoverageText = if ($deploymentEventsProvided -or $historicalEventsProvided) {
    'Les evenements de deploiement proviennent de la source configuree; seuls les enregistrements recette reussis et valides sont comptes.'
} else {
    'Aucune source historique ou evenement de deploiement recette n a ete fourni. Le zero indique uniquement zero evenement dans cette entree, et ne prouve pas qu aucune livraison n a eu lieu ailleurs.'
}
$report = @"
# Chantier 06 — Delivery Metrics

## Objectif et méthode

Le rapport mesure les commits observés, les builds et les livraisons en recette à partir d'événements JSONL horodatés. Le Lead Time est calculé par livraison : ``(deployment.timestamp - commit.timestamp)`` en minutes, avec le SHA exact commun à l'événement commit, au build et au déploiement. Une livraison n'est éligible que si son build référencé a réussi et si les horodatages suivent commit → build → déploiement. Les événements incomplets, les références contradictoires et les doublons conflictuels sont rejetés. V1 est explicitement exclue du Lead Time selon la règle C06; elle reste comptable dans la fréquence si une livraison réussie en recette est observée.

La Deployment Frequency est ``nombre de deploymentId distincts réussis en recette / durée de la période en jours``. Les échecs, les autres environnements et les doublons du même déploiement sont exclus. Période semi-ouverte : ``[$($metrics.periodStart), $($metrics.periodEnd))`` ($($metrics.periodDays) jours).

## Résultats observés

- Exécution ``$($context.runId)``; phase ``$($context.phase)``; statut du build ``$buildStatus``; révision ``$($context.revision)``.
- Commits observés : $($metrics.commitsObserved); builds exécutés : $($metrics.buildsExecuted); livraisons recette réussies enregistrées : $($metrics.successfulRecipeDeployments).
- Lead Time moyen : $leadTimeText.
- Deployment Frequency : $($metrics.deploymentFrequencyPerDay) livraisons recette réussies/jour ($($metrics.successfulRecipeDeployments) livraison(s) enregistrée(s) sur $($metrics.periodDays) jours).
- Cache Maven avant exécution : ``$($context.cacheState)`` (état du dépôt Maven local, pas un taux de hits).
- $deploymentCoverageText

## Comparaison avant / apres

$beforeText

Exécution courante : commits=$($metrics.commitsObserved), builds=$($metrics.buildsExecuted), livraisons recette réussies=$($metrics.successfulRecipeDeployments), échantillons Lead Time=$($metrics.eligibleLeadTimeSamples), Lead Time moyen=$($metrics.averageLeadTimeMinutes), Deployment Frequency=$($metrics.deploymentFrequencyPerDay)/jour, cache=$($context.cacheState), période=$($metrics.periodStart) à $($metrics.periodEnd), exécutée=$($finishTime.ToString('o')).

Le depot inspecte ne contenait pas le PDF de reference ni le CSV C06 annonce. Le test unitaire verifie l'arithmetique de 13 minutes sur une fixture synthetique, mais cela ne constitue pas une mesure V2 issue du CSV. Le V2=13 minutes doit etre confirme apres ajout du vrai fichier de reference et de ses evenements.

## Limites et reproduction

Aucune execution anterieure avant amelioration n'est enregistree; le fichier de comparaison marque ce cote ``NOT_AVAILABLE`` au lieu d'inventer des valeurs. Pour une comparaison objective, lancer une execution ``before`` et une execution ``after`` sur la meme duree et fournir a la seconde le ``execution-snapshot.json`` reel de la premiere via ``C06_BEFORE_SNAPSHOT_PATH``. Les evenements de deploiement doivent provenir du systeme qui confirme reellement la mise en recette et etre fournis via ``C06_DEPLOYMENT_EVENTS_PATH`` ou ``C06_HISTORICAL_EVENTS_PATH``. Un succes Maven seul n'est jamais traite comme une livraison.

Depuis la racine du depot, executer ``powershell.exe -NoProfile -ExecutionPolicy Bypass -File ci\\measure-delivery-metrics.ps1 -Mode Start``, lancer le build, puis executer le meme script en mode ``Finish`` avec ``C06_BUILD_STATUS=success`` ou ``failure``. Fixer ``C06_OBSERVATION_DAYS`` (defaut 7) ou fournir les deux bornes UTC ``C06_PERIOD_START_UTC`` et ``C06_PERIOD_END_UTC``. Ajouter les donnees d'evenements reelles avant ``Finish``. Les fichiers detailles sont ``delivery-events.jsonl``, ``lead-time-results.csv``, ``deployment-frequency.json``, ``before-after-comparison.csv``, ``execution-snapshot.json``, ``metrics-summary.json``, ``configuration.json`` et ``execution.log``.
"@
Set-Content -LiteralPath (Join-Path $reportDirectory 'observed-results.md') -Value $report -Encoding UTF8

Write-ExecutionLog "FINISH status=$buildStatus commits=$($metrics.commitsObserved) builds=$($metrics.buildsExecuted) recipeDeployments=$($metrics.successfulRecipeDeployments)"
Write-ExecutionLog "LEAD_TIME eligibleSamples=$($metrics.eligibleLeadTimeSamples) averageMinutes=$($metrics.averageLeadTimeMinutes)"
Write-ExecutionLog "DEPLOYMENT_FREQUENCY value=$($metrics.deploymentFrequencyPerDay) unit=successful-recette-deployments-per-day"
Write-ExecutionLog "ARTIFACTS directory=$reportDirectory"
Write-Host "Delivery Metrics results generated: $reportDirectory"
