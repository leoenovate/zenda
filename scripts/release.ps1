<#
.SYNOPSIS
  Builds and publishes a Zenda release with over-the-air updates.

.DESCRIPTION
  Every release gets a unique, increasing build number (minutes since
  2024-01-01 UTC) and is stamped into the app with --dart-define. The web
  build also gets build/web/zenda-version.json, the manifest every running
  app polls. When it is deployed to Cloudflare, open apps switch to it:
  at start-up / reopen and on resume immediately, otherwise on the next
  navigation or after a short idle period (never under an open dialog).

  Android apps read the "android" block of the same manifest and offer a
  one-tap install of the newer APK (hosted in an R2 bucket).

.EXAMPLE
  ./scripts/release.ps1 -Deploy                      # web → app.shaka.rw
  ./scripts/release.ps1 -Deploy -Env staging         # web → zenda-app-staging.*.workers.dev
  ./scripts/release.ps1 -Version 1.1.0 -Notes "Shift calendar" -Deploy
  ./scripts/release.ps1 -Target all -R2Bucket zenda-releases -ApkBaseUrl https://dl.shaka.rw -Deploy
#>
param(
  [ValidateSet('web', 'android', 'all')] [string]$Target = 'web',
  [string]$Version,
  [string]$Notes = '',
  [switch]$Deploy,
  [string]$Env = '',
  [string]$ManifestUrl = 'https://app.shaka.rw/zenda-version.json',
  [string]$R2Bucket = '',
  [string]$ApkBaseUrl = '',
  [string]$Flutter = '',
  [string]$Wrangler = ''
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Say($text) { Write-Host "==> $text" -ForegroundColor Cyan }

# --- tools -------------------------------------------------------------------
if (-not $Flutter) {
  $Flutter = (Get-Command flutter -ErrorAction SilentlyContinue).Source
  if (-not $Flutter -and (Test-Path 'C:\flutter\bin\flutter.bat')) { $Flutter = 'C:\flutter\bin\flutter.bat' }
  if (-not $Flutter) { throw 'Flutter not found. Pass -Flutter <path to flutter.bat>.' }
}
function Invoke-Wrangler {
  param([string[]]$WranglerArgs)
  if ($Wrangler) { & $Wrangler @WranglerArgs }
  elseif (Get-Command wrangler -ErrorAction SilentlyContinue) { & wrangler @WranglerArgs }
  else { & npx --yes wrangler@4 @WranglerArgs }
  if ($LASTEXITCODE -ne 0) { throw "wrangler $($WranglerArgs -join ' ') failed" }
}

# --- version + build number --------------------------------------------------
if (-not $Version) {
  $line = Select-String -Path (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)' | Select-Object -First 1
  if (-not $line) { throw 'Could not read version from pubspec.yaml; pass -Version.' }
  $Version = $line.Matches[0].Groups[1].Value
}
$now = [DateTime]::UtcNow
$epoch = [DateTime]::new(2024, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
$build = [int][Math]::Floor(($now - $epoch).TotalMinutes)

# What is live now (keeps the other platform's block, and keeps builds increasing).
$live = $null
try {
  $live = Invoke-RestMethod -Uri "$($ManifestUrl)?t=$([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())" -TimeoutSec 15
  if ($live -isnot [psobject] -or -not $live.web) { $live = $null }
} catch { $live = $null }
$liveMax = 0
foreach ($block in @($live.web, $live.android)) { if ($block -and $block.build -gt $liveMax) { $liveMax = [int]$block.build } }
if ($build -le $liveMax) { $build = $liveMax + 1 }

$builtAt = $now.ToString('yyyy-MM-ddTHH:mm:ssZ')
Say "Zenda v$Version, build $build ($builtAt)"

$defines = @(
  "--dart-define=ZENDA_VERSION=$Version",
  "--dart-define=ZENDA_BUILD=$build",
  "--dart-define=ZENDA_BUILT_AT=$builtAt",
  "--dart-define=ZENDA_UPDATE_URL=$ManifestUrl",
  '--build-name', $Version,
  '--build-number', "$build"
)

$release = [ordered]@{ version = $Version; build = $build; builtAt = $builtAt }
if ($Notes) { $release.notes = $Notes }

$webBlock = if ($live) { $live.web } else { $null }
$androidBlock = if ($live) { $live.android } else { $null }

# --- android -----------------------------------------------------------------
if ($Target -in @('android', 'all')) {
  if (-not $R2Bucket -or -not $ApkBaseUrl) {
    throw 'Android releases need -R2Bucket and -ApkBaseUrl (public URL of that bucket): the APK is larger than the 25 MiB static-asset limit.'
  }
  Say 'Building Android APK'
  # Flutter 3.47 wants AGP >= 8.11.1; the project still pins 8.9.1, which
  # builds fine, so skip that version gate until AGP is upgraded.
  & $Flutter build apk --release --android-skip-build-dependency-validation @defines
  if ($LASTEXITCODE -ne 0) { throw 'flutter build apk failed' }
  $apk = Join-Path $root 'build\app\outputs\flutter-apk\app-release.apk'
  $key = "android/zenda-$Version-$build.apk"
  Say "Uploading $key to R2 bucket $R2Bucket"
  Invoke-Wrangler @('r2', 'object', 'put', "$R2Bucket/$key", '--file', $apk, '--content-type', 'application/vnd.android.package-archive', '--remote')
  $androidBlock = [ordered]@{}
  foreach ($k in $release.Keys) { $androidBlock[$k] = $release[$k] }
  $androidBlock.url = "$($ApkBaseUrl.TrimEnd('/'))/$key"
}

# --- web ---------------------------------------------------------------------
if ($Target -in @('web', 'all')) {
  Say 'Building web'
  # --no-wasm-dry-run: the optional WebAssembly check can hang for hours.
  & $Flutter build web --release --no-wasm-dry-run @defines
  if ($LASTEXITCODE -ne 0) { throw 'flutter build web failed' }
  $webBlock = $release
}

# --- manifest ----------------------------------------------------------------
$manifest = [ordered]@{ app = 'zenda' }
if ($webBlock) { $manifest.web = $webBlock }
if ($androidBlock) { $manifest.android = $androidBlock }
$webDir = Join-Path $root 'build\web'
if (Test-Path $webDir) {
  $json = $manifest | ConvertTo-Json -Depth 5
  [IO.File]::WriteAllText((Join-Path $webDir 'zenda-version.json'), $json, [Text.UTF8Encoding]::new($false))
  Say "Wrote build/web/zenda-version.json"
  Write-Host $json
} elseif ($Deploy) {
  throw 'build/web is missing: run a web release first (the manifest is served from it).'
}

# --- deploy ------------------------------------------------------------------
if ($Deploy) {
  $wArgs = @('deploy')
  if ($Env) { $wArgs += @('--env', $Env) }
  Say "Deploying to Cloudflare$(if ($Env) { " ($Env)" })"
  Invoke-Wrangler $wArgs
  Say "Live. Open apps switch to v$Version (build $build) automatically."
} else {
  Say 'Built only. Add -Deploy to publish.'
}
