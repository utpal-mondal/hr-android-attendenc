# Builds an APK that installs as an UPDATE over the previous one (no uninstall).
#
# Android only updates in place when the new APK has:
#   1. the same package name (com.matainja.hr)
#   2. the same signing key (the release key from android/key.properties)
#   3. a version code (+N in pubspec.yaml) no lower than the installed one
#
# This script bumps +N, builds a release APK (signed with the release key,
# with 32- and 64-bit ARM code for every real phone, compressed) and copies it to build/hrm_matainja_<version>.apk.
#
# Usage (from the project root):
#   .\tool\build_release_apk.ps1              # 1.0.0+8  -> 1.0.0+9
#   .\tool\build_release_apk.ps1 -Name 1.0.1  # 1.0.0+8  -> 1.0.1+9

param([string]$Name)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

if (-not (Test-Path 'android/key.properties')) {
    throw 'android/key.properties is missing: without the release key the APK cannot update the installed app.'
}

$pubspec = Join-Path $root 'pubspec.yaml'
$text = [IO.File]::ReadAllText($pubspec)
$m = [regex]::Match($text, '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+([0-9]+)\s*$')
if (-not $m.Success) { throw 'Could not find "version: x.y.z+N" in pubspec.yaml' }

$versionName = $m.Groups[1].Value
if ($Name) { $versionName = $Name }
$buildNumber = [int]$m.Groups[2].Value + 1
$newLine = "version: $versionName+$buildNumber"

$text = $text.Substring(0, $m.Index) + $newLine + $text.Substring($m.Index + $m.Length)
[IO.File]::WriteAllText($pubspec, $text, (New-Object System.Text.UTF8Encoding($false)))
Write-Host "pubspec.yaml -> $newLine"

# Small APK: real phones only (32- and 64-bit ARM; x86_64 is just for
# emulators), and the Dart debug symbols are kept out of the APK in
# build/symbols/<version> (needed only to read crash stack traces).
$symbols = "build/symbols/$versionName+$buildNumber"
flutter build apk --release --target-platform android-arm,android-arm64 --split-debug-info=$symbols
if ($LASTEXITCODE -ne 0) { throw "flutter build failed (exit $LASTEXITCODE)" }

$out = Join-Path $root "build/hrm_matainja_$versionName+$buildNumber.apk"
Copy-Item 'build/app/outputs/flutter-apk/app-release.apk' $out -Force
Write-Host ''
Write-Host "Share this file: $out"
Write-Host 'It installs as an update over any earlier release APK.'
