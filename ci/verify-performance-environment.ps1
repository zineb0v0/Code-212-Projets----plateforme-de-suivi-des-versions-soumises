$ErrorActionPreference = 'Stop'

foreach ($commandName in @('java', 'mvn', 'docker')) {
    if (-not (Get-Command $commandName -ErrorAction SilentlyContinue)) {
        throw "Required command is not installed or not on PATH: $commandName"
    }
    Write-Host "Found $commandName at $((Get-Command $commandName).Source)"
}

$pomPath = Join-Path $PSScriptRoot '..\pom.xml'
[xml] $pom = Get-Content -LiteralPath $pomPath -Raw
$releaseNode = $pom.SelectSingleNode("//*[local-name()='maven.compiler.release']")
if (-not $releaseNode -or $releaseNode.InnerText -notmatch '^\d+$') {
    throw "Could not read maven.compiler.release from $pomPath"
}
$targetJavaMajor = [int] $releaseNode.InnerText

$javaDetails = @(& $env:ComSpec /d /c 'java -XshowSettings:properties -version 2>&1')
if ($LASTEXITCODE -ne 0) {
    throw 'Could not inspect the Java runtime selected by PATH'
}
$javaVersionLine = $javaDetails | Where-Object { $_ -match 'version "\d+' } | Select-Object -First 1
$javaVersionMatch = [regex]::Match([string] $javaVersionLine, 'version "(?<major>\d+)(?:\.[^"]*)?"')
$javaHomeLine = $javaDetails | Where-Object { $_ -match '^\s*java\.home\s*=' } | Select-Object -First 1
if (-not $javaVersionMatch.Success -or -not $javaHomeLine) {
    throw "Could not read Java version and java.home from: $javaVersionLine"
}
$javaMajor = [int] $javaVersionMatch.Groups['major'].Value
$javaHome = ([string] $javaHomeLine -replace '^\s*java\.home\s*=\s*', '').Trim()
if ($javaMajor -lt $targetJavaMajor) {
    throw "Java $targetJavaMajor or later is required by pom.xml; detected Java $javaMajor ($javaHome)"
}
Write-Host "PATH Java: major=$javaMajor home=$javaHome (Maven compiler release=$targetJavaMajor)"

$mavenDetails = @(& $env:ComSpec /d /c 'mvn -version 2>&1')
if ($LASTEXITCODE -ne 0) {
    throw 'Could not inspect the Java runtime used by Maven'
}
$mavenJavaLine = $mavenDetails | Where-Object { $_ -match '^Java version:' } | Select-Object -First 1
$mavenJavaMatch = [regex]::Match([string] $mavenJavaLine, '^Java version:\s*(?<major>\d+)(?:\.[^, ]*)?,.*\bruntime:\s*(?<home>.+?)\s*$')
if (-not $mavenJavaMatch.Success) {
    throw "Could not parse Maven Java runtime from: $mavenJavaLine"
}
$mavenJavaMajor = [int] $mavenJavaMatch.Groups['major'].Value
$mavenJavaHome = $mavenJavaMatch.Groups['home'].Value.Trim()
if ($mavenJavaMajor -lt $targetJavaMajor) {
    throw "Maven must use Java $targetJavaMajor or later; detected Java $mavenJavaMajor ($mavenJavaHome)"
}
$normalizedJavaHome = [System.IO.Path]::GetFullPath($javaHome).TrimEnd('\')
$normalizedMavenJavaHome = [System.IO.Path]::GetFullPath($mavenJavaHome).TrimEnd('\')
if (-not [string]::Equals($normalizedJavaHome, $normalizedMavenJavaHome, [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "PATH Java and Maven use different JDKs: java.home=$normalizedJavaHome; Maven runtime=$normalizedMavenJavaHome"
}
Write-Host "Maven Java: major=$mavenJavaMajor home=$mavenJavaHome (same JDK as PATH Java)."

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
