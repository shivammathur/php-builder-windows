param(
    [Parameter(Mandatory)][string]$Version,
    [Parameter(Mandatory)][ValidateSet('x64','x86')][string]$Arch,
    [Parameter(Mandatory)][ValidateSet('ts','nts')][string]$Ts
)
$ErrorActionPreference = 'Stop'
$thread = if ($Ts -eq 'nts') { '-nts' } else { '' }
$packages = @(Get-ChildItem artifacts -File -Filter "php-$Version$thread-Win32-*-$Arch.zip")
if ($packages.Count -ne 1) { throw "Expected one PHP $Version $Arch $Ts binary package" }
$binary = $packages[0]
$suffix = $binary.Name.Substring(4)
foreach ($name in @($binary.Name, "php-debug-pack-$suffix", "php-devel-pack-$suffix", "php-test-pack-$Version.zip")) {
    $file = Get-Item -LiteralPath "artifacts/$name"
    & 7z t $file.FullName | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Damaged ZIP: $name" }
}
if ([version]$Version -ge [version]'7.2.0') {
    foreach ($format in 'spdx','cdx') {
        $null = Get-Content -Raw "$($binary.FullName).$format.json" | ConvertFrom-Json -AsHashtable
    }
}

$dir = Join-Path $env:RUNNER_TEMP "check-$Version-$Arch-$Ts"
[IO.Compression.ZipFile]::ExtractToDirectory($binary.FullName, $dir)
$oci = if ($Version -match '^5\.[345]\.') {
    @('ext/php_oci8.dll', 'ext/php_oci8_11g.dll')
} elseif ($Version.StartsWith('8.')) {
    'ext/php_oci8_19.dll'
} else {
    'ext/php_oci8_12c.dll'
}
foreach ($entry in @('php.exe','php-cgi.exe','ext/php_pdo_oci.dll') + $oci) {
    $bytes = [IO.File]::ReadAllBytes((Join-Path $dir $entry))
    $pe = [BitConverter]::ToInt32($bytes, 0x3c)
    $machine = [BitConverter]::ToUInt16($bytes, $pe + 4)
    $expected = if ($Arch -eq 'x64') { 0x8664 } else { 0x014c }
    if ($machine -ne $expected) { throw "Wrong architecture for $entry" }
}
$result = & "$dir/php.exe" -n -r 'echo PHP_VERSION, "-", (PHP_ZTS ? "ts" : "nts");'
if ($LASTEXITCODE -ne 0 -or ($result -join '') -cne "$Version-$Ts") {
    throw "Unexpected runtime (exit $LASTEXITCODE): $result"
}
& "$dir/php.exe" -n -v
if ($LASTEXITCODE -ne 0) { throw 'Unable to run the packaged CLI' }
$hash = (Get-FileHash $binary.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
Write-Host "VERIFIED $Version $Arch $Ts $env:BACKPORT_COMMIT $hash $($binary.Name)"
