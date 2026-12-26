param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('doctor', 'check', 'analyze', 'test', 'android', 'preview', 'harmony', 'harmony-device', 'harmony-app', 'smoke')]
    [string]$Action,
    [string]$FlutterSdk = $env:EYPA_FLUTTER_SDK,
    [string]$OfficialFlutterSdk = $env:EYPA_OFFICIAL_FLUTTER_SDK,
    [string]$DevEcoHome = $env:DEVECO_HOME,
    [string]$PubCache = $env:PUB_CACHE,
    [ValidateSet('ohos-arm64', 'ohos-x64')]
    [string]$HarmonyTarget = 'ohos-arm64'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$appRoot = Join-Path $repoRoot 'apps\eypa_flutter'
$pin = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'toolchains.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$version = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'version.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$requestedFlutterSdk = $FlutterSdk
if (!$OfficialFlutterSdk) { $OfficialFlutterSdk = Join-Path $env:USERPROFILE 'flutter' }
if (!$FlutterSdk) {
    $FlutterSdk = Join-Path $env:USERPROFILE 'flutter-ohos'
}
if ($Action -notlike 'harmony*' -and !$requestedFlutterSdk) { $FlutterSdk = $OfficialFlutterSdk }
$expectedRevision = if ($Action -like 'harmony*') { $pin.flutterOhos.revision } else { $pin.flutterOfficial.revision }
$flutter = Join-Path $FlutterSdk 'bin\flutter.bat'
if (!(Test-Path -LiteralPath $flutter)) { throw 'Flutter SDK executable is missing.' }
$env:PATH = "$(Join-Path $FlutterSdk 'bin');$env:PATH"
$revision = & git -C $FlutterSdk rev-parse HEAD
if ($revision -ne $expectedRevision) { throw 'Flutter SDK revision does not match the selected toolchain pin.' }
if (!$PubCache) { $PubCache = Join-Path $repoRoot ($(if ($Action -like 'harmony*') { '.cache\pub-ohos' } else { '.cache\pub-official' })) }
$resolvedCache = [IO.Path]::GetFullPath($PubCache)
if ([IO.Path]::GetPathRoot($resolvedCache) -ne [IO.Path]::GetPathRoot($appRoot)) {
    throw 'On Windows, PUB_CACHE and the project must be on the same drive for Hvigor and Kotlin incremental compilation.'
}
$env:PUB_CACHE = $resolvedCache
if (!$env:GRADLE_USER_HOME) { $env:GRADLE_USER_HOME = Join-Path $repoRoot '.cache\gradle' }
# Keep project build/dependency caches local, while sharing Wrapper distributions.
$wrapperCache = Join-Path $env:GRADLE_USER_HOME 'wrapper'
if (!(Test-Path -LiteralPath $wrapperCache)) {
    $sharedWrapper = Join-Path $env:USERPROFILE '.gradle\wrapper'
    New-Item -ItemType Directory -Path $sharedWrapper -Force | Out-Null
    New-Item -ItemType Directory -Path $env:GRADLE_USER_HOME -Force | Out-Null
    New-Item -ItemType Junction -Path $wrapperCache -Target $sharedWrapper | Out-Null
}
$env:GIT_CONFIG_COUNT = '1'
$env:GIT_CONFIG_KEY_0 = 'core.longpaths'
$env:GIT_CONFIG_VALUE_0 = 'true'
$env:GIT_LFS_SKIP_SMUDGE = '1'
if (!$DevEcoHome -and (Test-Path -LiteralPath 'C:\Program Files\Huawei\DevEco Studio')) {
    $DevEcoHome = 'C:\Program Files\Huawei\DevEco Studio'
}
if ($DevEcoHome) {
    $env:DEVECO_SDK_HOME = Join-Path $DevEcoHome 'sdk'
    $env:HOS_SDK_HOME = $env:DEVECO_SDK_HOME
    $env:NODE_HOME = Join-Path $DevEcoHome 'tools\node'
    $env:PATH = "$env:NODE_HOME;$(Join-Path $DevEcoHome 'tools\ohpm\bin');$(Join-Path $DevEcoHome 'tools\hvigor\bin');$env:PATH"
}
if ($Action -like 'harmony*' -and !$DevEcoHome) { throw 'HarmonyOS build requires DevEco Studio and HarmonyOS SDK.' }
if ($Action -like 'harmony*') { $env:JAVA_HOME = Join-Path $DevEcoHome 'jbr' }
$signingTool = Join-Path $PSScriptRoot 'harmony_signing.cjs'
if ($Action -like 'harmony*') {
    & node $signingTool init
    if ($LASTEXITCODE -ne 0) { throw 'Could not initialize the local HarmonyOS build profile.' }
}
$pubspec = Get-Content -LiteralPath (Join-Path $appRoot 'pubspec.yaml') -Raw -Encoding UTF8
if ($pubspec -notmatch ('(?m)^version: ' + [Regex]::Escape($version.pubspecVersion) + '\s*$')) {
    throw 'pubspec.yaml version does not match tools/version.json.'
}
$lockPath = Join-Path $appRoot 'pubspec.lock'
$ohosLockPath = Join-Path $appRoot 'pubspec.ohos.lock'
$androidProperties = Join-Path $appRoot 'android\local.properties'
$originalAndroid = $null
$originalLock = $null
if ($Action -like 'harmony*') {
    if (!(Test-Path -LiteralPath $ohosLockPath)) {
        throw 'HarmonyOS requires apps/eypa_flutter/pubspec.ohos.lock.'
    }
    # Flutter OH also updates the Android host's SDK selection during pub get.
    if (Test-Path -LiteralPath $androidProperties) {
        $originalAndroid = [IO.File]::ReadAllBytes($androidProperties)
    }
    $originalLock = [IO.File]::ReadAllBytes($lockPath)
    [IO.File]::Copy($ohosLockPath, $lockPath, $true)
}
function Invoke-Flutter([string[]]$FlutterArguments) {
    $previousErrorPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $flutter @FlutterArguments 2>&1 | ForEach-Object { $_.ToString() }
        $commandExitCode = $LASTEXITCODE
    } finally { $ErrorActionPreference = $previousErrorPreference }
    if ($commandExitCode -ne 0) { throw "Flutter command failed (exit $commandExitCode)." }
}
Push-Location $appRoot
try {
    if ($Action -eq 'doctor') { Invoke-Flutter @('doctor', '-v'); return }
    Invoke-Flutter @('pub', 'get', '--enforce-lockfile')
    switch ($Action) {
        'check' {
            & (Join-Path $FlutterSdk 'bin\dart.bat') format --output=none --set-exit-if-changed lib test integration_test verification
            if ($LASTEXITCODE -ne 0) { throw 'Dart formatting check failed.' }
            Invoke-Flutter @('analyze', '--no-pub')
            Invoke-Flutter @('test', '--no-pub')
        }
        'analyze' { Invoke-Flutter @('analyze', '--no-pub') }
        'test' { Invoke-Flutter @('test', '--no-pub') }
        'android' { Invoke-Flutter @('build', 'apk', '--flavor', 'dev', '--release', '--build-name', $version.displayVersion, '--build-number', "$($version.versionCode)") }
        'preview' { Invoke-Flutter @('build', 'web', '--release', '--no-wasm-dry-run', '--dart-define=EYPA_DEMO=true') }
        'harmony' {
            $profilePath = Join-Path $appRoot 'ohos\build-profile.json5'
            $originalProfile = [IO.File]::ReadAllBytes($profilePath)
            try {
                & node $signingTool strip
                if ($LASTEXITCODE -ne 0) { throw 'Could not prepare an unsigned HarmonyOS build.' }
                Invoke-Flutter @('build', 'hap', '--debug', '--no-codesign', '--target-platform', $HarmonyTarget, '--build-name', $version.displayVersion, '--build-number', "$($version.versionCode)")
            } finally {
                # Keep the IDE's local signing setup intact, including after failure.
                [IO.File]::WriteAllBytes($profilePath, $originalProfile)
            }
        }
        'harmony-device' {
            & node $signingTool configure
            if ($LASTEXITCODE -ne 0) { throw 'Local HarmonyOS signing configuration is missing.' }
            Invoke-Flutter @('build', 'hap', '--release', '--target-platform', $HarmonyTarget, '--build-name', $version.displayVersion, '--build-number', "$($version.versionCode)")
        }
        'harmony-app' {
            & node $signingTool configure
            if ($LASTEXITCODE -ne 0) { throw 'Local HarmonyOS signing configuration is missing.' }
            Invoke-Flutter @('build', 'app', '--release', '--target-platform', $HarmonyTarget, '--build-name', $version.displayVersion, '--build-number', "$($version.versionCode)")
        }
        'smoke' { Invoke-Flutter @('test', '--no-pub', '--dart-define=EYPA_LIVE_SMOKE=true', 'verification/live_api_smoke_test.dart') }
    }
} finally {
    Pop-Location
    if ($null -ne $originalLock) {
        [IO.File]::WriteAllBytes($lockPath, $originalLock)
        if ($null -ne $originalAndroid) {
            [IO.File]::WriteAllBytes($androidProperties, $originalAndroid)
        } elseif (Test-Path -LiteralPath $androidProperties) {
            Remove-Item -LiteralPath $androidProperties
        }
    }
}
