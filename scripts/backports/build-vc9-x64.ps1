param(
    [Parameter(Mandatory)][ValidateSet('5.3.29', '5.4.45')][string]$Version,
    [Parameter(Mandatory)][ValidateSet('ts','nts')][string]$Ts
)
$ErrorActionPreference = 'Stop'
$root = (Get-Location).Path
$series = $Version.Substring(0, 3)
$deps = "$root\kit\deps"
$tools = "$root\builder\php\BuildPhp"
$inventory = Get-Content "$root\kit\inventory.json" -Raw | ConvertFrom-Json -AsHashtable
if ($inventory.series -ne $series -or !$inventory.sha256.Count) { throw 'Incorrect SDK' }
foreach ($entry in $inventory.sha256.GetEnumerator()) {
    $file = Join-Path $deps $entry.Key
    if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $entry.Value) {
        throw "Incorrect dependency digest for $file"
    }
}
Write-Host "Checked $($inventory.sha256.Count) SDK files"
& "$root\winlibs\scripts\vc9\setup.ps1" environment
if ($LASTEXITCODE) { throw 'Cannot initialize VC9' }

# Oracle supplies a separate architecture-specific SDK for the legacy extensions.
. "$tools\private\Get-File.ps1"
. "$tools\private\Get-OciSdk.ps1"
. "$tools\private\Get-OciBuildConfiguration.ps1"
Get-OciSdk -Arch x64 -PhpVersion $Version
$oci = Get-OciBuildConfiguration -PhpVersion $Version -SdkDirectory "$root\instantclient\sdk"
$env:BISON_SIMPLE = "$root\sdk\bin\bison.simple"
$env:PATH = "$deps\bin;$root\sdk\bin;$env:PATH"
$env:INCLUDE = "$deps\include;$env:INCLUDE"
$env:LIB = "$deps\lib;$env:LIB"
$env:CPU = 'AMD64'
New-Item -ItemType Directory -Path obj,artifacts | Out-Null
Push-Location src
try {
    if ((git rev-parse HEAD) -cne $env:BACKPORT_COMMIT) { throw 'Incorrect backport revision' }
    & "$PSScriptRoot\prepare-legacy.ps1" -Series $series
    # mkdist enumerates PHP's direct imports. GLib also needs the SDK's gettext DLL.
    $mkdist = (Resolve-Path 'win32/build/mkdist.php').Path
    $dist = [IO.File]::ReadAllText($mkdist, [Text.Encoding]::Latin1)
    $marker = '$ENCHANT_DLLS = array('
    if (!$dist.Contains($marker)) { throw 'Unexpected PHP package layout' }
    $dist = $dist.Replace($marker, $marker + "'libintl.dll', 'libenchant.dll',")
    [IO.File]::WriteAllText($mkdist, $dist, [Text.Encoding]::Latin1)
    & cmd /d /c buildconf.bat
    if ($LASTEXITCODE) { throw 'buildconf failed' }
    $config = Get-Content "$tools\config\php5\config.$Ts.bat" -Raw
    $config.Replace('%*', (($oci -join ' ') + " `"--with-php-build=$deps`"")) |
        Set-Content -Encoding ascii config.bat
    & cmd /d /c config.bat
    if ($LASTEXITCODE) { throw 'configure failed' }
    & "$tools\runner\prepare-legacy.ps1"
    $text = Get-Content Makefile -Raw
    $text = $text -replace '(?m)^(LIBS_CURL\s*=[^\r\n]+)', '$1 libssh2_a.lib crypt32.lib advapi32.lib user32.lib normaliz.lib ws2_32.lib'
    $text = $text -replace '(?m)^(CFLAGS_GD\s*=[^\r\n]+)', '$1 /DFOR_MSW'
    $text = $text -replace '(?m)^(LIBS_(?:IMAP|SNMP|LDAP)\s*=[^\r\n]+)', '$1 ws2_32.lib advapi32.lib user32.lib iphlpapi.lib netapi32.lib'
    Set-Content Makefile $text -Encoding ascii -NoNewline
    & nmake /nologo /k
    if ($LASTEXITCODE) { throw 'nmake failed' }
    & nmake /nologo snap
    if ($LASTEXITCODE) { throw 'nmake snap failed' }
} finally {
    Pop-Location
}
Get-ChildItem obj -Recurse -Filter 'php-*.zip' -File | Copy-Item -Destination artifacts
