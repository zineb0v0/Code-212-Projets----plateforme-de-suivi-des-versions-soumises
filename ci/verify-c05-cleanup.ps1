$ErrorActionPreference = 'Stop'
$containers = & docker ps -a --filter 'label=code212.chantier=05' --format '{{.ID}} {{.Names}}'
if ($LASTEXITCODE -ne 0) {
    throw 'Could not inspect Docker after the C05 scenario'
}
if ($containers) {
    throw "C05 containers remain after cleanup: $($containers -join ', ')"
}
Write-Host 'No C05 containers remain.'
