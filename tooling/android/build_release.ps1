param(
    [Parameter(Mandatory = $true)][string]$ApiBaseUrl,
    [Parameter(Mandatory = $true)][ValidateRange(1, 2100000000)][int]$BuildNumber,
    [ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+$')][string]$BuildName = '1.0.0',
    [string]$ClerkPublishableKey = $env:CLERK_PUBLISHABLE_KEY,
    [switch]$Production,
    [switch]$ValidateOnly
)
$ErrorActionPreference = 'Stop'
# Reuse staging URL policy; signing validation is enforced by Gradle itself.
& (Join-Path $PSScriptRoot 'build_staging.ps1') -ApiBaseUrl $ApiBaseUrl -ValidateOnly
if ($Production -and $ClerkPublishableKey -cnotmatch '^pk_live_[A-Za-z0-9+/]+={0,2}$') {
    throw 'Production requires a live Clerk publishable key.'
}
if ($ClerkPublishableKey -and $ClerkPublishableKey -cnotmatch '^pk_(test|live)_[A-Za-z0-9+/]+={0,2}$') {
    throw 'Invalid Clerk publishable key.'
}
$authDefines = @()
if ($ClerkPublishableKey) { $authDefines += "--dart-define=CLERK_PUBLISHABLE_KEY=$ClerkPublishableKey" }
if (-not $Production) { $authDefines += '--dart-define=SKILLSENSE_STAGING=true' }
if ($ValidateOnly) { return }
$frontendRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
Push-Location $frontendRoot
try {
    & flutter build apk --release @authDefines "--dart-define=API_BASE_URL=$($ApiBaseUrl.TrimEnd('/'))" "--build-name=$BuildName" "--build-number=$BuildNumber"
    if ($LASTEXITCODE -ne 0) { throw "Android signed release build failed (exit $LASTEXITCODE)." }
    Write-Output (Join-Path $frontendRoot 'build/app/outputs/flutter-apk/app-release.apk')
} finally { Pop-Location }
