param(
    [ValidateSet('Demo', 'Apply', 'Verify', 'Rollback', 'Stop')]
    [string] $Mode = 'Demo',
    [ValidateSet('V2', 'V3')]
    [string] $Version = 'V2'
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$stateDirectory = Join-Path $repoRoot 'target/gitops'
$statePath = Join-Path $stateDirectory 'state.json'
$eventsPath = Join-Path $repoRoot 'docs/reports/chantier-04/deployment-events.jsonl'
$logPath = Join-Path $repoRoot 'docs/reports/chantier-04/execution.log'
$jarPath = Join-Path $repoRoot 'target/projets-1.0.0.jar'
$healthUrl = 'http://127.0.0.1:18080/health'
$port = 18080

New-Item -ItemType Directory -Force -Path $stateDirectory | Out-Null
New-Item -ItemType Directory -Force -Path (Split-Path $eventsPath) | Out-Null

function Write-RunLog([string] $Message) {
    $line = "$(Get-Date -Format o) $Message"
    [Console]::WriteLine($line)
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
}

function Get-Manifest([string] $TargetVersion) {
    $versionDirectory = $TargetVersion.ToLowerInvariant()
    $deploymentPath = Join-Path $repoRoot "gitops/testing/$versionDirectory/deployment.yaml"
    $servicePath = Join-Path $repoRoot "gitops/testing/$versionDirectory/service.yaml"
    if (-not (Test-Path -LiteralPath $deploymentPath) -or -not (Test-Path -LiteralPath $servicePath)) {
        throw "GitOps manifests missing for $TargetVersion"
    }

    $deployment = Get-Content -LiteralPath $deploymentPath -Raw
    $service = Get-Content -LiteralPath $servicePath -Raw
    $imageMatch = [regex]::Match($deployment, '(?m)^\s*image:\s*([^\s]+)\s*$')
    $healthProbeCount = [regex]::Matches($deployment, '(?m)^\s*path:\s*/health\s*$').Count
    if (-not $imageMatch.Success -or $healthProbeCount -lt 2) {
        throw "Manifest for $TargetVersion has no digest image or both /health probes"
    }
    if ($deployment -notmatch '(?m)^\s*code212\.io/mode:\s*local-process-simulation\s*$') {
        throw "Manifest for $TargetVersion is not marked as a local simulation"
    }
    if ($service -notmatch '(?m)^kind:\s*Service\s*$' -or $service -notmatch '(?m)^\s*targetPort:\s*http\s*$') {
        throw "Service manifest for $TargetVersion is invalid for the local HTTP service"
    }

    $image = $imageMatch.Groups[1].Value
    if ($image -notmatch '@(sha256:[0-9a-f]{64})$') {
        throw "Image must use a full immutable SHA256 digest: $image"
    }
    $digest = $Matches[1]
    if ($deployment -notmatch ('(?m)^\s*value:\s*"' + [regex]::Escape($digest) + '"\s*$')) {
        throw "APP_IMAGE_DIGEST does not match the deployment image reference for $TargetVersion"
    }
    if ($deployment -notmatch ('(?m)^\s*value:\s*"' + [regex]::Escape($image) + '"\s*$')) {
        throw "APP_IMAGE_REFERENCE does not match the deployment image for $TargetVersion"
    }
    if ($deployment -notmatch ('(?m)^\s*value:\s*"' + $TargetVersion + '"\s*$')) {
        throw "APP_VERSION does not match the GitOps directory for $TargetVersion"
    }

    return [pscustomobject]@{
        Version = $TargetVersion
        DeploymentPath = $deploymentPath
        ServicePath = $servicePath
        Image = $image
        Digest = $digest
    }
}

function Get-GitRevision {
    $revision = (& git -C $repoRoot rev-parse HEAD 2>$null)
    if ($LASTEXITCODE -ne 0) { return 'unavailable' }
    return $revision.Trim()
}

function Stop-SavedServer {
    if (-not (Test-Path -LiteralPath $statePath)) { return }
    try {
        $saved = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
        $processId = [int] $saved.processId
        $process = Get-Process -Id $processId -ErrorAction SilentlyContinue
        $sameProcess = $process -and $process.ProcessName -like 'java*'
        if ($sameProcess -and $saved.processStartedAt) {
            $sameProcess = $process.StartTime.ToString('o') -eq [string] $saved.processStartedAt
        }
        if ($sameProcess) {
            Stop-Process -Id $processId -Force
            Write-RunLog "STOPPED prior local application processId=$processId"
        }
    } catch {
        Write-RunLog "Prior process cleanup skipped: $($_.Exception.Message)"
    }
}

function Save-State($State) {
    $State | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $statePath -Encoding UTF8
}

function Write-Event($State, [string] $Action, $Health) {
    $event = [ordered]@{
        timestamp = (Get-Date).ToString('o')
        action = $Action
        mode = 'LOCAL_PROCESS_SIMULATION'
        deploymentRevision = $State.deploymentRevision
        gitRevision = $State.gitRevision
        version = $State.version
        desiredImage = $State.desiredImage
        actualImage = $State.actualImage
        actualDigest = $State.actualDigest
        healthy = $true
        health = $Health
    }
    Add-Content -LiteralPath $eventsPath -Value ($event | ConvertTo-Json -Compress -Depth 8) -Encoding UTF8
}

function Invoke-HealthCheck([string] $ExpectedVersion, [string] $ExpectedDigest, [string] $ExpectedImage, [int] $ExpectedRevision) {
    $response = Invoke-RestMethod -Method Get -Uri $healthUrl -TimeoutSec 4
    if ($response.status -ne 'UP') { throw "Health endpoint returned status '$($response.status)'" }
    if ($response.version -ne $ExpectedVersion) {
        throw "Health endpoint version mismatch: expected=$ExpectedVersion actual=$($response.version)"
    }
    if ($response.imageDigest -ne $ExpectedDigest) {
        throw "Actual image digest mismatch: expected=$ExpectedDigest actual=$($response.imageDigest)"
    }
    if ($response.imageReference -ne $ExpectedImage) {
        throw "Actual image reference mismatch: expected=$ExpectedImage actual=$($response.imageReference)"
    }
    if ([string] $response.deploymentRevision -ne [string] $ExpectedRevision) {
        throw "Deployment revision mismatch: expected=$ExpectedRevision actual=$($response.deploymentRevision)"
    }
    return $response
}

function Start-Version([string] $TargetVersion, [string] $Action) {
    if (-not (Test-Path -LiteralPath $jarPath)) {
        throw "Application JAR not found; run mvn package first: $jarPath"
    }
    $manifest = Get-Manifest $TargetVersion
    Stop-SavedServer

    $previousState = $null
    if (Test-Path -LiteralPath $statePath) {
        try { $previousState = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json } catch { }
    }
    $nextRevision = if ($previousState) { [int] $previousState.deploymentRevision + 1 } else { 1 }
    $stdoutPath = Join-Path $stateDirectory "$($TargetVersion.ToLowerInvariant()).stdout.log"
    $stderrPath = Join-Path $stateDirectory "$($TargetVersion.ToLowerInvariant()).stderr.log"
    $envNames = @('APP_PORT', 'APP_VERSION', 'APP_IMAGE_DIGEST', 'APP_IMAGE_REFERENCE', 'APP_DEPLOYMENT_REVISION')
    $oldValues = @{}
    foreach ($name in $envNames) { $oldValues[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
    try {
        $env:APP_PORT = [string] $port
        $env:APP_VERSION = $TargetVersion
        $env:APP_IMAGE_DIGEST = $manifest.Digest
        $env:APP_IMAGE_REFERENCE = $manifest.Image
        $env:APP_DEPLOYMENT_REVISION = [string] $nextRevision
        $process = Start-Process -FilePath (Get-Command java).Source -ArgumentList @('-jar', $jarPath) `
            -PassThru -WindowStyle Hidden -RedirectStandardOutput $stdoutPath -RedirectStandardError $stderrPath
    } finally {
        foreach ($name in $envNames) {
            [Environment]::SetEnvironmentVariable($name, $oldValues[$name], 'Process')
        }
    }

    $health = $null
    $deadline = (Get-Date).AddSeconds(15)
    while ((Get-Date) -lt $deadline) {
        if ($process.HasExited) {
            $errorText = if (Test-Path $stderrPath) { Get-Content -LiteralPath $stderrPath -Raw } else { '' }
            throw "Application exited before becoming healthy. $errorText"
        }
        try {
            $health = Invoke-HealthCheck $TargetVersion $manifest.Digest $manifest.Image $nextRevision
            break
        } catch {
            Start-Sleep -Milliseconds 250
        }
    }
    if (-not $health) {
        Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
        throw "HTTP health verification timed out at $healthUrl"
    }

    $state = [ordered]@{
        mode = 'LOCAL_PROCESS_SIMULATION'
        deploymentRevision = $nextRevision
        gitRevision = Get-GitRevision
        version = $TargetVersion
        manifest = (Resolve-Path $manifest.DeploymentPath).Path
        desiredImage = $manifest.Image
        actualImage = $health.imageReference
        actualDigest = $health.imageDigest
        processId = [int] $health.processId
        processStartedAt = (Get-Process -Id ([int] $health.processId)).StartTime.ToString('o')
        endpoint = $healthUrl
        healthy = $true
        deployedAt = (Get-Date).ToString('o')
    }
    Save-State $state
    Write-Event $state $Action $health
    Write-RunLog "$Action revision=$nextRevision git=$($state.gitRevision) version=$TargetVersion"
    Write-RunLog "DESIRED image=$($manifest.Image)"
    Write-RunLog "ACTUAL  image=$($health.imageDigest)"
    Write-RunLog "HEALTH  HTTP 200 status=$($health.status) version=$($health.version)"
    return $state
}

function Verify-Current {
    if (-not (Test-Path -LiteralPath $statePath)) { throw 'No GitOps deployment state exists; apply a version first' }
    $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
    $health = Invoke-HealthCheck $state.version $state.actualDigest $state.desiredImage ([int] $state.deploymentRevision)
    if ($state.actualImage -ne $state.desiredImage) { throw 'Desired and actual image references differ' }
    Write-RunLog "VERIFIED revision=$($state.deploymentRevision) git=$($state.gitRevision) version=$($state.version)"
    Write-RunLog "HEALTH  HTTP 200 actualImage=$($state.actualImage) actualDigest=$($state.actualDigest)"
    return $health
}

if ($Mode -eq 'Demo') {
    Stop-SavedServer
    Set-Content -LiteralPath $eventsPath -Value '' -Encoding UTF8
    Set-Content -LiteralPath $logPath -Value '' -Encoding UTF8
    Remove-Item -LiteralPath $statePath -ErrorAction SilentlyContinue
    Write-RunLog 'MODE=LOCAL_PROCESS_SIMULATION; Kubernetes and Argo CD are not being used.'
    Write-RunLog 'Digest values in these manifests are deterministic simulation identifiers, not registry image digests.'
    $null = Start-Version 'V2' 'APPLY'
    $null = Verify-Current
    $null = Start-Version 'V3' 'APPLY_CANDIDATE'
    $null = Verify-Current
    Write-RunLog 'ROLLBACK restoring the prior GitOps configuration: V2'
    $null = Start-Version 'V2' 'ROLLBACK'
    $null = Verify-Current
    Write-RunLog "FINAL healthy endpoint=$healthUrl"
} elseif ($Mode -eq 'Apply') {
    $null = Start-Version $Version 'APPLY'
    $null = Verify-Current
} elseif ($Mode -eq 'Verify') {
    $null = Verify-Current
} elseif ($Mode -eq 'Rollback') {
    if (-not (Test-Path -LiteralPath $statePath)) { throw 'No deployment state to roll back' }
    $previous = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
    $rollbackVersion = if ($previous.version -eq 'V3') { 'V2' } else { 'V3' }
    Write-RunLog "ROLLBACK restoring previous GitOps configuration: $rollbackVersion"
    $null = Start-Version $rollbackVersion 'ROLLBACK'
    $null = Verify-Current
} elseif ($Mode -eq 'Stop') {
    Stop-SavedServer
    Remove-Item -LiteralPath $statePath -ErrorAction SilentlyContinue
    Write-RunLog 'STOPPED local GitOps simulation application.'
}
