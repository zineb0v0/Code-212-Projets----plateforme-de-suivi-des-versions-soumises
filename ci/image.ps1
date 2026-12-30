# Build and push the image, then record which commit and build produced which digest.
$repo = 'localhost:5000/code212-projets'
$sha = (git rev-parse HEAD).Trim()
$image = "${repo}:$sha"

docker build -t $image .
if ($LASTEXITCODE -ne 0) { throw 'docker build failed' }
docker push $image
if ($LASTEXITCODE -ne 0) { throw 'docker push failed' }

$digests = docker inspect --format '{{json .RepoDigests}}' $image | ConvertFrom-Json
$ref = $digests | Where-Object { $_.StartsWith("$repo@") } | Select-Object -First 1
if (-not $ref) { throw 'No registry digest found' }
$digest = $ref.Split('@')[1]

[ordered]@{ commit = $sha; buildNumber = [int]$env:BUILD_NUMBER; image = $repo; digest = $digest } |
    ConvertTo-Json | Set-Content -Path target/provenance.json -Encoding ascii
Write-Output "PUBLISHED $repo@$digest"