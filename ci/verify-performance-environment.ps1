$ErrorActionPreference = 'Stop'

foreach ($commandName in @('java', 'mvn', 'docker')) {
    if (-not (Get-Command $commandName -ErrorAction SilentlyContinue)) {
        throw "Required command is not installed or not on PATH: $commandName"
    }
    Write-Host "Found $commandName at $((Get-Command $commandName).Source)"
}

$javaVersionOutput = (& $env:ComSpec /d /c 'java -version 2>&1' | Select-Object -First 1).ToString()
if ($javaVersionOutput -notmatch 'version "17(?:\.|"|\+)') {
    throw "Java 17 is required; detected: $javaVersionOutput"
}
Write-Host $javaVersionOutput

$dockerInfo = & docker info --format '{{.OSType}}/{{.ServerVersion}}'
if ($LASTEXITCODE -ne 0 -or -not $dockerInfo) {
    throw 'Docker CLI is installed but the local Docker daemon is unavailable'
}
Write-Host "Docker daemon available: $dockerInfo"

if (Get-Command kubectl -ErrorAction SilentlyContinue) {
    $context = & $env:ComSpec /d /c 'kubectl config current-context 2>NUL'
    if ($LASTEXITCODE -eq 0 -and $context) {
        Write-Host "Kubernetes context exists: $context (C05 still uses isolated local containers)."
    } else {
        Write-Host 'No Kubernetes context is configured; execution will use local containers only.'
    }
} else {
    Write-Host 'kubectl is not installed; execution will use local containers only.'
}
