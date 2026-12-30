# Promotion is allowed only for the digest recorded by this build.
$p = Get-Content target/provenance.json -Raw | ConvertFrom-Json
$sha = (git rev-parse HEAD).Trim()
$candidate = $env:CANDIDATE_DIGEST
if ([string]::IsNullOrWhiteSpace($candidate)) { $candidate = $p.digest }
$candidate = $candidate.Trim()

Write-Output "expected : $($p.digest)"
Write-Output "candidate: $candidate"
if ($p.commit -ne $sha) { throw 'REFUSED: provenance is for another commit' }
if ($candidate -ne $p.digest) { throw 'REFUSED: digest differs from the attested image' }
Write-Output "ACCEPTED: commit $sha, build $($p.buildNumber)"