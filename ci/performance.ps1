$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$configPath = Join-Path $PSScriptRoot 'performance-config.json'
$reportDirectory = Join-Path $repoRoot 'docs/reports/chantier-05'
$config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
$gitRevision = (& git -C $repoRoot rev-parse --short=12 HEAD).Trim()
if ($LASTEXITCODE -ne 0) { throw 'Could not determine the source revision' }
$treeStatus = & git -C $repoRoot status --porcelain --untracked-files=all
if ($LASTEXITCODE -ne 0) { throw 'Could not determine whether the source tree has local changes' }
if ($treeStatus) { $gitRevision += '-dirty' }
$runId = (Get-Date -Format 'yyyyMMddHHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
$stableName = "c05-stable-$runId"
$degradedName = "c05-degraded-$runId"
$imageTag = "code212-projets-performance:c05-$runId"
$executionPath = Join-Path $reportDirectory 'execution.log'
$decisionLogPath = Join-Path $reportDirectory 'decision-log.jsonl'
$startedContainers = [System.Collections.Generic.List[string]]::new()
$runResults = [System.Collections.Generic.List[object]]::new()
$decisionResults = [System.Collections.Generic.List[object]]::new()
$imageBuilt = $false

New-Item -ItemType Directory -Force -Path $reportDirectory | Out-Null
Set-Content -LiteralPath $executionPath -Value '' -Encoding UTF8
Set-Content -LiteralPath $decisionLogPath -Value '' -Encoding UTF8

function Write-RunLog([string] $Message) {
    $line = "$(Get-Date -Format o) $Message"
    Write-Host $line
    Add-Content -LiteralPath $executionPath -Value $line -Encoding UTF8
}

function Invoke-Docker([string[]] $Arguments) {
    $output = & docker @Arguments
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        throw "docker $($Arguments -join ' ') failed with exit code $exitCode`n$($output -join [Environment]::NewLine)"
    }
    return $output
}

function Get-PublishedHealthUrl([string] $ContainerName) {
    $deadline = (Get-Date).AddSeconds(10)
    while ((Get-Date) -lt $deadline) {
        $mappings = Invoke-Docker @('port', $ContainerName, '8080/tcp')
        if ($mappings) {
            $mapping = ([string] ($mappings | Select-Object -First 1)).Trim()
            if ($mapping -match ':(\d+)$') {
                return "http://127.0.0.1:$($Matches[1])/health"
            }
        }
        Start-Sleep -Milliseconds 200
    }
    throw "Docker did not publish the health port for container $ContainerName"
}

function Wait-ForVariant([string] $Url, [string] $ExpectedVersion) {
    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) {
        try {
            $response = Invoke-RestMethod -Method Get -Uri $Url -TimeoutSec 3
            if ($response.status -eq 'UP' -and $response.version -eq $ExpectedVersion -and $response.variant -eq $ExpectedVersion) {
                return $response
            }
        } catch { }
        Start-Sleep -Milliseconds 200
    }
    throw "Container did not expose healthy variant '$ExpectedVersion' at $Url"
}

function Invoke-Load([string] $Url, [string] $Version) {
    $classpath = (Join-Path $repoRoot 'target/classes') + ';' + (Join-Path $repoRoot 'target/lib/*')
    $arguments = @(
        '-cp', $classpath,
        'ma.uca.code212.projets.performance.PerformanceLoadGenerator',
        $Url, $Version, $gitRevision,
        [string] $config.requestCount,
        [string] $config.concurrency,
        [string] ([long] $config.observationDurationSeconds * 1000),
        [string] $config.requestTimeoutSeconds
    )
    $json = & java @arguments
    if ($LASTEXITCODE -ne 0) { throw "Load generator failed for $Version" }
    return ($json | ConvertFrom-Json)
}

function Get-Decision($Metrics) {
    $arguments = @(
        '-cp', ((Join-Path $repoRoot 'target/classes') + ';' + (Join-Path $repoRoot 'target/lib/*')),
        'ma.uca.code212.projets.performance.PerformanceGateCli',
        [string] $Metrics.version,
        [string] $Metrics.revision,
        [string] $Metrics.totalRequests,
        [string] $Metrics.successfulRequests,
        [string] $Metrics.errors,
        [string] $Metrics.meanLatencyMillis,
        [string] $Metrics.p95LatencyMillis,
        [string] $Metrics.observationDurationMillis,
        [string] $config.maximumP95LatencyMillis,
        [string] $config.minimumRequests,
        [string] ([long] $config.observationDurationSeconds * 1000)
    )
    $json = & java @arguments
    if ($LASTEXITCODE -ne 0) { throw "Performance gate evaluator failed for $($Metrics.version)" }
    return ($json | ConvertFrom-Json)
}

function Start-Variant([string] $Name, $VariantConfig) {
    Write-RunLog "Starting isolated container variant=$($VariantConfig.version) delayMs=$($VariantConfig.responseDelayMillis)"
    $null = Invoke-Docker @(
        'run', '--detach', '--name', $Name,
        '--label', 'code212.chantier=05', '--label', "code212.run=$runId",
        '--publish', '127.0.0.1::8080',
        '--env', "APP_PORT=8080",
        '--env', "APP_VERSION=$($VariantConfig.version)",
        '--env', "APP_VARIANT=$($VariantConfig.version)",
        '--env', "APP_RESPONSE_DELAY_MS=$($VariantConfig.responseDelayMillis)",
        '--env', "APP_DEPLOYMENT_REVISION=$gitRevision",
        $imageTag
    )
    $startedContainers.Add($Name)
    return Get-PublishedHealthUrl $Name
}

try {
    Write-RunLog 'SIMULATION DU DÉPLOIEMENT PROGRESSIF — DEUX CONTENEURS LOCAUX.'
    Write-RunLog 'One application image; same GET /health workload, request count, concurrency and observation window for both variants.'
    $null = Invoke-Docker @('info', '--format', '{{.OSType}}/{{.ServerVersion}}')
    Write-RunLog "Building local image $imageTag from the project Dockerfile."
    $null = Invoke-Docker @('build', '--tag', $imageTag, '--file', (Join-Path $repoRoot 'Dockerfile'), $repoRoot)
    $imageBuilt = $true

    $runPlan = @(
        @{ Name = $stableName; Config = $config.stable },
        @{ Name = $degradedName; Config = $config.degraded }
    )
    foreach ($plan in $runPlan) {
        $url = Start-Variant $plan.Name $plan.Config
        $null = Wait-ForVariant $url $plan.Config.version
        Write-RunLog "Load start version=$($plan.Config.version) requests=$($config.requestCount) concurrency=$($config.concurrency) observationSeconds=$($config.observationDurationSeconds) endpoint=$url"
        $metrics = Invoke-Load $url $plan.Config.version
        $decision = Get-Decision $metrics
        $runResults.Add([pscustomobject]@{ metrics = $metrics; decision = $decision })
        $decisionResults.Add($decision)
        Add-Content -LiteralPath $decisionLogPath -Value ($decision | ConvertTo-Json -Compress -Depth 8) -Encoding UTF8
        Write-RunLog ("RESULT version={0} total={1} success={2} errors={3} errorRate={4:P2} meanMs={5:N2} p95Ms={6:N2} thresholdMs={7} decision={8}" -f $metrics.version, $metrics.totalRequests, $metrics.successfulRequests, $metrics.errors, $metrics.errorRate, $metrics.meanLatencyMillis, $metrics.p95LatencyMillis, $decision.thresholdMillis, $decision.decision)
    }

    $stableUrl = Get-PublishedHealthUrl $stableName
    $stableResponse = Invoke-RestMethod -Method Get -Uri $stableUrl -TimeoutSec 5
    if ($stableResponse.status -ne 'UP' -or $stableResponse.version -ne 'stable' -or $stableResponse.variant -ne 'stable') {
        throw 'Stable container did not remain accessible after candidate rejection'
    }
    $stableCheck = [ordered]@{
        timestamp = (Get-Date).ToString('o')
        endpoint = $stableUrl
        accessibleAfterCandidateRejection = $true
        response = $stableResponse
    }
    Write-RunLog 'STABLE_ACCESSIBLE_AFTER_CANDIDATE_REJECTION status=UP version=stable'

    $stableDecision = $decisionResults[0]
    $degradedDecision = $decisionResults[1]
    if ($stableDecision.decision -ne 'ACCEPTED') { throw "Stable variant expected ACCEPTED; got $($stableDecision.decision)" }
    if ($degradedDecision.decision -ne 'REJECTED') { throw "Degraded variant expected REJECTED; got $($degradedDecision.decision)" }
    if ($stableDecision.totalRequests -ne $config.requestCount -or $degradedDecision.totalRequests -ne $config.requestCount) {
        throw 'Both variants must complete exactly the configured request count'
    }
    if ($stableDecision.observationDurationMillis -lt ([long] $config.observationDurationSeconds * 1000) -or
        $degradedDecision.observationDurationMillis -lt ([long] $config.observationDurationSeconds * 1000)) {
        throw 'Both variants must complete the full observation duration before a decision'
    }

    $results = [ordered]@{
        runId = $runId
        executionMode = 'SIMULATION DU DÉPLOIEMENT PROGRESSIF — DEUX CONTENEURS LOCAUX'
        sourceRevision = $gitRevision
        image = $imageTag
        configuration = $config
        runs = @($runResults)
        stableAvailabilityAfterRejection = $stableCheck
        completedAt = (Get-Date).ToString('o')
    }
    $results | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $reportDirectory 'performance-results.json') -Encoding UTF8
    $config | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $reportDirectory 'configuration.json') -Encoding UTF8

    $csvRows = foreach ($result in $runResults) {
        [pscustomobject]@{
            version = $result.metrics.version
            revision = $result.metrics.revision
            totalRequests = $result.metrics.totalRequests
            successfulRequests = $result.metrics.successfulRequests
            errors = $result.metrics.errors
            errorRate = $result.metrics.errorRate
            meanLatencyMillis = $result.metrics.meanLatencyMillis
            p95LatencyMillis = $result.metrics.p95LatencyMillis
            thresholdMillis = $result.decision.thresholdMillis
            observationDurationMillis = $result.metrics.observationDurationMillis
            decision = $result.decision.decision
        }
    }
    $csvRows | Export-Csv -LiteralPath (Join-Path $reportDirectory 'performance-comparison.csv') -NoTypeInformation -Encoding UTF8

    $stable = $runResults[0]
    $degraded = $runResults[1]
    $report = @"
# Chantier 05 — résultats observés

**Mode :** SIMULATION DU DÉPLOIEMENT PROGRESSIF — DEUX CONTENEURS LOCAUX. Ce résultat ne provient pas d’un cluster Kubernetes ni d’Argo Rollouts.

Révision source : ``$gitRevision``. Image locale construite : ``$imageTag``. Les deux conteneurs utilisent la même image et le même endpoint ``GET /health``. Chacun a reçu $($config.requestCount) requêtes à concurrence $($config.concurrency), sur une fenêtre d’observation de $($config.observationDurationSeconds) secondes.

| Version | Succès | Échecs | Erreur | Moyenne (ms) | P95 (ms) | Seuil (ms) | Décision |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| stable | $($stable.metrics.successfulRequests) | $($stable.metrics.errors) | $($stable.metrics.errorRate.ToString('P2')) | $([Math]::Round($stable.metrics.meanLatencyMillis, 2)) | $([Math]::Round($stable.metrics.p95LatencyMillis, 2)) | $($stable.decision.thresholdMillis) | $($stable.decision.decision) |
| degraded | $($degraded.metrics.successfulRequests) | $($degraded.metrics.errors) | $($degraded.metrics.errorRate.ToString('P2')) | $([Math]::Round($degraded.metrics.meanLatencyMillis, 2)) | $([Math]::Round($degraded.metrics.p95LatencyMillis, 2)) | $($degraded.decision.thresholdMillis) | $($degraded.decision.decision) |

La règle utilise le P95 avec un maximum de $($config.maximumP95LatencyMillis) ms; toute erreur HTTP entraîne aussi un rejet. Le seuil est un garde-fou d’exercice local, pas un SLO de production. La variante dégradée ajoute $($config.degraded.responseDelayMillis) ms par réponse. La stable a été interrogée de nouveau après le rejet et a répondu ``UP``.

``target/provenance.json`` was absent. The image was built locally from the project Dockerfile; its exercise tag is not a registry digest or C03 provenance.

Le script limite son nettoyage aux conteneurs et à l’image unique de cette exécution; le journal ``execution.log`` en trace le résultat. Les nombres mesurés et les décisions horodatées sont dans ``performance-results.json`` et ``decision-log.jsonl``.
"@
    Set-Content -LiteralPath (Join-Path $reportDirectory 'observed-results.md') -Value $report -Encoding UTF8
    Write-RunLog 'EXPECTED SCENARIO COMPLETE: stable ACCEPTED, degraded REJECTED, stable remains UP.'
} finally {
    $cleanupFailed = $false
    foreach ($containerName in $startedContainers) {
        try {
            $null = Invoke-Docker @('rm', '--force', $containerName)
            Write-RunLog "CLEANUP removed container=$containerName"
        } catch {
            Write-RunLog "CLEANUP ERROR container=$containerName error=$($_.Exception.Message)"
            $cleanupFailed = $true
        }
    }
    if ($imageBuilt) {
        try {
            $null = Invoke-Docker @('image', 'rm', $imageTag)
            Write-RunLog "CLEANUP removed image=$imageTag"
        } catch {
            Write-RunLog "CLEANUP ERROR image=$imageTag error=$($_.Exception.Message)"
            $cleanupFailed = $true
        }
    }
    if ($cleanupFailed) { throw 'One or more C05 Docker resources could not be removed' }
}
