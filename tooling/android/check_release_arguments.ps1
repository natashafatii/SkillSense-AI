$ErrorActionPreference = 'Stop'
$builder = Join-Path $PSScriptRoot 'build_release.ps1'
& $builder -ApiBaseUrl 'https://staging.example.test/api' -BuildNumber 2 -ValidateOnly
foreach ($url in @('http://staging.example.test/api','https://user:secret@staging.example.test/api','https://staging.example.test/api?ticket=private','https://staging.example.test')) {
    $rejected = $false
    try { & $builder -ApiBaseUrl $url -BuildNumber 2 -ValidateOnly } catch { $rejected = $true }
    if (-not $rejected) { throw 'Unsafe release URL accepted.' }
}
foreach ($number in @(0,-1)) {
    $rejected = $false
    try { & $builder -ApiBaseUrl 'https://staging.example.test/api' -BuildNumber $number -ValidateOnly } catch { $rejected = $true }
    if (-not $rejected) { throw 'Invalid release version accepted.' }
}
Write-Output 'PASS: release URL and version argument checks.'
