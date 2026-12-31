$ErrorActionPreference = 'Stop'

foreach ($commandName in @('java', 'mvn', 'docker', 'git')) {
    if (-not (Get-Command $commandName -ErrorAction SilentlyContinue)) {
        throw "Required command is not installed or not on PATH: $commandName"
    }
    Write-Host "Found $commandName at $((Get-Command $commandName).Source)"
}

if ($PSVersionTable.PSVersion -lt [Version]'5.1') {
    throw "Windows PowerShell 5.1 or later is required; detected $($PSVersionTable.PSVersion)."
}

$javaDetails = @(& $env:ComSpec /d /c 'java -XshowSettings:properties -version 2>&1')
if ($LASTEXITCODE -ne 0) { throw 'Could not inspect the Java runtime selected by PATH.' }
$javaVersionLine = $javaDetails | Where-Object { $_ -match 'version "\d+' } | Select-Object -First 1
$javaVersionMatch = [regex]::Match([string] $javaVersionLine, 'version "(?<major>\d+)(?:\.[^"]*)?"')
$javaHomeLine = $javaDetails | Where-Object { $_ -match '^\s*java\.home\s*=' } | Select-Object -First 1
if (-not $javaVersionMatch.Success -or -not $javaHomeLine) {
    throw "Could not read Java version and java.home from: $javaVersionLine"
}
$javaMajor = [int] $javaVersionMatch.Groups['major'].Value
$javaHome = ([string] $javaHomeLine -replace '^\s*java\.home\s*=\s*', '').Trim()
if ($javaMajor -ne 21) { throw "Jenkins agent must use JDK 21; detected Java $javaMajor ($javaHome)." }

$mavenDetails = @(& $env:ComSpec /d /c 'mvn -version 2>&1')
if ($LASTEXITCODE -ne 0) { throw 'Could not inspect the Java runtime used by Maven.' }
$mavenJavaLine = $mavenDetails | Where-Object { $_ -match '^Java version:' } | Select-Object -First 1
$mavenJavaMatch = [regex]::Match(
    [string] $mavenJavaLine,
    '^Java version:\s*(?<major>\d+)(?:\.[^, ]*)?,.*\bruntime:\s*(?<home>.+?)\s*$'
)
if (-not $mavenJavaMatch.Success) { throw "Could not parse Maven Java runtime from: $mavenJavaLine" }
$mavenJavaMajor = [int] $mavenJavaMatch.Groups['major'].Value
$mavenJavaHome = $mavenJavaMatch.Groups['home'].Value.Trim()
if ($mavenJavaMajor -ne 21) {
    throw "Maven must use JDK 21; detected Java $mavenJavaMajor ($mavenJavaHome)."
}
$normalizedJavaHome = [System.IO.Path]::GetFullPath($javaHome).TrimEnd('\')
$normalizedMavenJavaHome = [System.IO.Path]::GetFullPath($mavenJavaHome).TrimEnd('\')
if (-not [string]::Equals(
        $normalizedJavaHome,
        $normalizedMavenJavaHome,
        [System.StringComparison]::OrdinalIgnoreCase
    )) {
    throw "PATH Java and Maven use different JDKs: java.home=$normalizedJavaHome; Maven=$normalizedMavenJavaHome."
}

$pomPath = Join-Path $PSScriptRoot '..\pom.xml'
[xml] $pom = Get-Content -LiteralPath $pomPath -Raw
$releaseNode = $pom.SelectSingleNode("//*[local-name()='maven.compiler.release']")
if (-not $releaseNode) { throw 'Could not read maven.compiler.release from pom.xml.' }
if ($releaseNode.InnerText -ne '17') {
    throw "pom.xml must configure Java release 17; detected '$($releaseNode.InnerText)'."
}

$dockerInfo = & docker info --format '{{.OSType}}/{{.ServerVersion}}'
if ($LASTEXITCODE -ne 0 -or -not $dockerInfo) {
    throw 'Docker CLI is installed but the Docker daemon is unavailable.'
}

Write-Host "Environment ready: PowerShell=$($PSVersionTable.PSVersion), JDK=$javaMajor, Maven JDK=$mavenJavaMajor, compiler release=17, Docker=$dockerInfo"
