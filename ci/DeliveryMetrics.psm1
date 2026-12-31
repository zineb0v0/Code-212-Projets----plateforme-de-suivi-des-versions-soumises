$ErrorActionPreference = 'Stop'

function ConvertTo-DeliveryEvent {
    param(
        [Parameter(Mandatory = $true)]
        $InputObject,
        [int] $LineNumber = 0
    )

    $requiredFields = @(
        'eventId', 'eventType', 'revision', 'buildId', 'deploymentId',
        'version', 'environment', 'timestamp', 'status'
    )
    foreach ($field in $requiredFields) {
        if ($null -eq $InputObject.PSObject.Properties[$field]) {
            throw "Delivery event is missing required field '$field' at line $LineNumber."
        }
    }

    $eventId = ([string] $InputObject.eventId).Trim()
    $eventType = ([string] $InputObject.eventType).Trim().ToLowerInvariant()
    $revision = ([string] $InputObject.revision).Trim().ToLowerInvariant()
    $buildId = ([string] $InputObject.buildId).Trim()
    $deploymentId = ([string] $InputObject.deploymentId).Trim()
    $version = ([string] $InputObject.version).Trim()
    $environment = ([string] $InputObject.environment).Trim().ToLowerInvariant()
    $timestampText = ([string] $InputObject.timestamp).Trim()
    $status = ([string] $InputObject.status).Trim().ToLowerInvariant()
    $source = if ($null -ne $InputObject.PSObject.Properties['source']) {
        ([string] $InputObject.source).Trim()
    } else {
        'unspecified'
    }

    if (-not $eventId) { throw "Delivery event has an empty eventId at line $LineNumber." }
    if ($eventType -notin @('commit', 'build', 'deployment')) {
        throw "Unsupported delivery event type '$eventType' at line $LineNumber."
    }
    if ($revision -notmatch '^(?:[0-9a-f]{40}|[0-9a-f]{64})$') {
        throw "Invalid revision SHA at line ${LineNumber}: '$revision'."
    }
    if ($status -notin @('success', 'failure', 'unstable', 'aborted')) {
        throw "Unsupported event status '$status' at line $LineNumber."
    }
    if ($timestampText -notmatch '(?:Z|[+-]\d{2}:\d{2})$') {
        throw "Timestamp must include an ISO-8601 UTC offset at line $LineNumber."
    }

    $timestamp = [DateTimeOffset]::MinValue
    $parsed = [DateTimeOffset]::TryParse(
        $timestampText,
        [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::RoundtripKind,
        [ref] $timestamp
    )
    if (-not $parsed) {
        throw "Invalid ISO-8601 timestamp at line ${LineNumber}: '$timestampText'."
    }

    if ($eventType -eq 'commit') {
        if ($status -ne 'success' -or $buildId -or $deploymentId -or $version -or $environment) {
            throw "Commit event fields are inconsistent at line $LineNumber."
        }
    } elseif (-not $buildId) {
        throw "Event '$eventId' requires a buildId at line $LineNumber."
    }

    if ($eventType -eq 'deployment') {
        if (-not $deploymentId -or -not $version -or -not $environment) {
            throw "Deployment event '$eventId' is incomplete at line $LineNumber."
        }
    } elseif ($deploymentId) {
        throw "Non-deployment event '$eventId' must not have a deploymentId at line $LineNumber."
    }

    return [pscustomobject][ordered]@{
        eventId = $eventId
        eventType = $eventType
        revision = $revision
        buildId = $buildId
        deploymentId = $deploymentId
        version = $version
        environment = $environment
        timestamp = $timestamp.ToUniversalTime().ToString('o')
        status = $status
        source = $source
    }
}

function Read-DeliveryEvents {
    param(
        [Parameter(Mandatory = $true)]
        [string] $LiteralPath
    )

    if (-not (Test-Path -LiteralPath $LiteralPath -PathType Leaf)) {
        throw "Delivery event file does not exist: $LiteralPath"
    }

    $events = [System.Collections.Generic.List[object]]::new()
    $lineNumber = 0
    foreach ($line in Get-Content -LiteralPath $LiteralPath -Encoding UTF8) {
        $lineNumber++
        if (-not $line.Trim()) { continue }
        try {
            $inputObject = $line | ConvertFrom-Json -ErrorAction Stop
        } catch {
            throw "Invalid JSON in delivery event file at line $lineNumber`: $($_.Exception.Message)"
        }
        $events.Add((ConvertTo-DeliveryEvent -InputObject $inputObject -LineNumber $lineNumber))
    }
    return @($events.ToArray())
}

function Export-DeliveryEvents {
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Events,
        [Parameter(Mandatory = $true)]
        [string] $LiteralPath
    )

    $parent = Split-Path -Parent $LiteralPath
    if ($parent -and -not (Test-Path -LiteralPath $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }

    $normalized = @($Events | ForEach-Object { ConvertTo-DeliveryEvent -InputObject $_ })
    $lines = @($normalized | ForEach-Object { $_ | ConvertTo-Json -Compress -Depth 5 })
    [System.IO.File]::WriteAllLines(
        [System.IO.Path]::GetFullPath($LiteralPath),
        [string[]] $lines,
        (New-Object System.Text.UTF8Encoding($false))
    )
}

function Get-DeliveryEventFingerprint {
    param($Event)

    return [pscustomobject][ordered]@{
        eventType = $Event.eventType
        revision = $Event.revision
        buildId = $Event.buildId
        deploymentId = $Event.deploymentId
        version = $Event.version
        environment = $Event.environment
        timestamp = $Event.timestamp
        status = $Event.status
        source = $Event.source
    } | ConvertTo-Json -Compress -Depth 4
}

function Get-DeliveryMetrics {
    param(
        [Parameter(Mandatory = $true)]
        [object[]] $Events,
        [Parameter(Mandatory = $true)]
        [DateTimeOffset] $PeriodStart,
        [Parameter(Mandatory = $true)]
        [DateTimeOffset] $PeriodEnd,
        [string[]] $ExcludedLeadTimeVersions = @('V1')
    )

    if ($PeriodEnd -le $PeriodStart) {
        throw 'Observation period end must be later than its start.'
    }

    $byEventId = @{}
    $normalizedEvents = [System.Collections.Generic.List[object]]::new()
    foreach ($item in $Events) {
        $event = ConvertTo-DeliveryEvent -InputObject $item
        $fingerprint = Get-DeliveryEventFingerprint $event
        if ($byEventId.ContainsKey($event.eventId)) {
            if ($byEventId[$event.eventId].Fingerprint -ne $fingerprint) {
                throw "Conflicting delivery events share eventId '$($event.eventId)'."
            }
            continue
        }
        $byEventId[$event.eventId] = @{ Fingerprint = $fingerprint; Event = $event }
        $normalizedEvents.Add($event)
    }

    $commitsByRevision = @{}
    $buildsById = @{}
    $deploymentsById = @{}
    foreach ($event in $normalizedEvents) {
        if ($event.eventType -eq 'commit') {
            if ($commitsByRevision.ContainsKey($event.revision)) {
                if ($commitsByRevision[$event.revision].timestamp -ne $event.timestamp) {
                    throw "Conflicting commit timestamps for revision '$($event.revision)'."
                }
                continue
            }
            $commitsByRevision[$event.revision] = $event
        } elseif ($event.eventType -eq 'build') {
            $fingerprint = Get-DeliveryEventFingerprint $event
            if ($buildsById.ContainsKey($event.buildId)) {
                if ((Get-DeliveryEventFingerprint $buildsById[$event.buildId]) -ne $fingerprint) {
                    throw "Conflicting build events share buildId '$($event.buildId)'."
                }
                continue
            }
            $buildsById[$event.buildId] = $event
        } elseif ($event.eventType -eq 'deployment') {
            $fingerprint = Get-DeliveryEventFingerprint $event
            if ($deploymentsById.ContainsKey($event.deploymentId)) {
                if ((Get-DeliveryEventFingerprint $deploymentsById[$event.deploymentId]) -ne $fingerprint) {
                    throw "Conflicting deployment events share deploymentId '$($event.deploymentId)'."
                }
                continue
            }
            $deploymentsById[$event.deploymentId] = $event
        }
    }

    foreach ($deployment in $deploymentsById.Values) {
        if ($buildsById.ContainsKey($deployment.buildId)) {
            $build = $buildsById[$deployment.buildId]
            if ($build.revision -ne $deployment.revision) {
                throw "Deployment '$($deployment.deploymentId)' and build '$($deployment.buildId)' refer to different revisions."
            }
            if ($deployment.status -eq 'success' -and $build.status -ne 'success') {
                throw "Successful deployment '$($deployment.deploymentId)' references a non-successful build."
            }
        }
    }

    $start = $PeriodStart.ToUniversalTime()
    $end = $PeriodEnd.ToUniversalTime()
    $inPeriod = {
        param($Event)
        $eventTime = [DateTimeOffset]::Parse(
            $Event.timestamp,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind
        )
        return $eventTime -ge $start -and $eventTime -lt $end
    }

    $commitsObserved = @($commitsByRevision.Values | Where-Object {
        $_.eventType -eq 'commit' -and (& $inPeriod $_)
    }).Count
    $buildsExecuted = @($buildsById.Values | Where-Object {
        $_.eventType -eq 'build' -and (& $inPeriod $_)
    }).Count
    $successfulDeployments = @($deploymentsById.Values | Where-Object {
        $_.eventType -eq 'deployment' -and $_.environment -eq 'recette' -and
        $_.status -eq 'success' -and (& $inPeriod $_)
    })

    $leadTimeRows = [System.Collections.Generic.List[object]]::new()
    $eligibleLeadTimes = [System.Collections.Generic.List[double]]::new()
    foreach ($deployment in ($successfulDeployments | Sort-Object timestamp, deploymentId)) {
        $commit = $null
        $build = $null
        $reason = ''
        $minutes = $null

        if ($ExcludedLeadTimeVersions -contains $deployment.version) {
            $reason = "Version $($deployment.version) is explicitly excluded by the C06 Lead Time rule."
        } elseif (-not $buildsById.ContainsKey($deployment.buildId)) {
            $reason = "No build event matches buildId '$($deployment.buildId)'."
        } else {
            $build = $buildsById[$deployment.buildId]
            if (-not $commitsByRevision.ContainsKey($deployment.revision)) {
                $reason = "No commit event matches revision '$($deployment.revision)'."
            } else {
                $commit = $commitsByRevision[$deployment.revision]
                $commitTime = [DateTimeOffset]::Parse($commit.timestamp)
                $buildTime = [DateTimeOffset]::Parse($build.timestamp)
                $deploymentTime = [DateTimeOffset]::Parse($deployment.timestamp)
                if ($build.status -ne 'success') {
                    $reason = "Build '$($build.buildId)' did not succeed."
                } elseif ($commitTime -gt $buildTime -or $buildTime -gt $deploymentTime) {
                    $reason = 'Commit, build, and deployment timestamps are not in chronological order.'
                } else {
                    $minutes = [Math]::Round(($deploymentTime - $commitTime).TotalMinutes, 2)
                    $eligibleLeadTimes.Add([double] $minutes)
                }
            }
        }

        $leadTimeRows.Add([pscustomobject][ordered]@{
            deploymentId = $deployment.deploymentId
            revision = $deployment.revision
            buildId = $deployment.buildId
            version = $deployment.version
            environment = $deployment.environment
            deployedAt = $deployment.timestamp
            commitAt = if ($commit) { $commit.timestamp } else { '' }
            buildCompletedAt = if ($build) { $build.timestamp } else { '' }
            leadTimeMinutes = if ($null -ne $minutes) { $minutes.ToString('0.00', [Globalization.CultureInfo]::InvariantCulture) } else { '' }
            eligible = ($null -ne $minutes)
            exclusionReason = $reason
        })
    }

    $periodDays = ($end - $start).TotalDays
    $leadTimeAverage = if ($eligibleLeadTimes.Count -gt 0) {
        [Math]::Round((($eligibleLeadTimes | Measure-Object -Average).Average), 2)
    } else {
        $null
    }
    $frequencyPerDay = [Math]::Round(($successfulDeployments.Count / $periodDays), 4)

    return [pscustomobject][ordered]@{
        periodStart = $start.ToString('o')
        periodEnd = $end.ToString('o')
        periodDays = [Math]::Round($periodDays, 6)
        commitsObserved = $commitsObserved
        buildsExecuted = $buildsExecuted
        successfulRecipeDeployments = $successfulDeployments.Count
        eligibleLeadTimeSamples = $eligibleLeadTimes.Count
        averageLeadTimeMinutes = $leadTimeAverage
        deploymentFrequencyPerDay = $frequencyPerDay
        leadTimeRows = @($leadTimeRows.ToArray())
        deploymentIds = @($successfulDeployments | ForEach-Object { $_.deploymentId } | Sort-Object -Unique)
    }
}

function New-DeliveryComparisonRows {
    param(
        [Parameter(Mandatory = $true)]
        $CurrentSnapshot,
        $BeforeSnapshot
    )

    if ($BeforeSnapshot) {
        if ($BeforeSnapshot.phase -ne 'before') {
            throw "The comparison snapshot must have phase='before'."
        }
        $beforeStart = [DateTimeOffset]::Parse($BeforeSnapshot.periodStart)
        $beforeEnd = [DateTimeOffset]::Parse($BeforeSnapshot.periodEnd)
        $currentStart = [DateTimeOffset]::Parse($CurrentSnapshot.periodStart)
        $currentEnd = [DateTimeOffset]::Parse($CurrentSnapshot.periodEnd)
        if ([Math]::Abs((($beforeEnd - $beforeStart) - ($currentEnd - $currentStart)).TotalSeconds) -gt 1) {
            throw 'Before and after snapshots must use observation windows of equal duration (within one second).'
        }
    }

    $beforeData = if ($BeforeSnapshot) { $BeforeSnapshot } elseif ($CurrentSnapshot.phase -eq 'before') { $CurrentSnapshot } else { $null }
    $beforeRow = if ($beforeData) {
        [pscustomobject][ordered]@{
            phase = 'before'
            observationStart = $beforeData.periodStart
            observationEnd = $beforeData.periodEnd
            executedAt = $beforeData.executedAt
            commitsObserved = $beforeData.commitsObserved
            buildsExecuted = $beforeData.buildsExecuted
            successfulRecipeDeployments = $beforeData.successfulRecipeDeployments
            eligibleLeadTimeSamples = $beforeData.eligibleLeadTimeSamples
            averageLeadTimeMinutes = $beforeData.averageLeadTimeMinutes
            deploymentFrequencyPerDay = $beforeData.deploymentFrequencyPerDay
            cacheState = $beforeData.cacheState
            resultStatus = 'OBSERVED'
        }
    } else {
        [pscustomobject][ordered]@{
            phase = 'before'
            observationStart = ''
            observationEnd = ''
            executedAt = ''
            commitsObserved = ''
            buildsExecuted = ''
            successfulRecipeDeployments = ''
            eligibleLeadTimeSamples = ''
            averageLeadTimeMinutes = ''
            deploymentFrequencyPerDay = ''
            cacheState = 'not recorded'
            resultStatus = 'NOT_AVAILABLE'
        }
    }

    $afterRow = if ($CurrentSnapshot.phase -eq 'after') {
        [pscustomobject][ordered]@{
            phase = 'after'
            observationStart = $CurrentSnapshot.periodStart
            observationEnd = $CurrentSnapshot.periodEnd
            executedAt = $CurrentSnapshot.executedAt
            commitsObserved = $CurrentSnapshot.commitsObserved
            buildsExecuted = $CurrentSnapshot.buildsExecuted
            successfulRecipeDeployments = $CurrentSnapshot.successfulRecipeDeployments
            eligibleLeadTimeSamples = $CurrentSnapshot.eligibleLeadTimeSamples
            averageLeadTimeMinutes = $CurrentSnapshot.averageLeadTimeMinutes
            deploymentFrequencyPerDay = $CurrentSnapshot.deploymentFrequencyPerDay
            cacheState = $CurrentSnapshot.cacheState
            resultStatus = 'OBSERVED'
        }
    } else {
        [pscustomobject][ordered]@{
            phase = 'after'
            observationStart = ''
            observationEnd = ''
            executedAt = ''
            commitsObserved = ''
            buildsExecuted = ''
            successfulRecipeDeployments = ''
            eligibleLeadTimeSamples = ''
            averageLeadTimeMinutes = ''
            deploymentFrequencyPerDay = ''
            cacheState = 'not recorded'
            resultStatus = 'NOT_AVAILABLE'
        }
    }

    return @($beforeRow, $afterRow)
}

Export-ModuleMember -Function ConvertTo-DeliveryEvent, Read-DeliveryEvents, Export-DeliveryEvents, Get-DeliveryMetrics, New-DeliveryComparisonRows
