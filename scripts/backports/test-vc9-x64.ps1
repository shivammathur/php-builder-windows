param(
    [Parameter(Mandatory)][ValidateSet('5.3.29','5.4.45')][string]$Version,
    [Parameter(Mandatory)][ValidateSet('ts','nts')][string]$Ts
)
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot/test-package.ps1" -Version $Version -Arch x64 -Ts $Ts
$dir = Join-Path $env:RUNNER_TEMP "check-$Version-x64-$Ts"
$files = @(Get-ChildItem -LiteralPath $dir -File -Recurse | Where-Object Extension -in '.exe','.dll')
foreach ($file in $files) {
    $bytes = [IO.File]::ReadAllBytes($file.FullName)
    $offset = [BitConverter]::ToInt32($bytes, 0x3c)
    if ([BitConverter]::ToUInt32($bytes, $offset) -ne 0x4550 -or [BitConverter]::ToUInt16($bytes, $offset + 4) -ne 0x8664) {
        throw "Unexpected image architecture in $($file.Name)"
    }
}
Write-Host "Checked $($files.Count) packaged AMD64 images"
$required = @('ext/php_interbase.dll','ext/php_pdo_firebird.dll','libenchant_ispell.dll','libenchant_myspell.dll',
              'ext/php_enchant.dll','libenchant.dll','glib-2.dll','gmodule-2.dll','libintl.dll')
if ($Ts -eq 'ts') {
    $required += @('php5apache2_2.dll','php5apache2_2_filter.dll','php5apache2_4.dll')
}
foreach ($file in $required) {
    if (!(Test-Path -LiteralPath (Join-Path $dir $file))) { throw "Missing $file" }
}
# Exercise only the packaged runtime, without a fallback to the build tree.
Push-Location $dir
try {
    $modules = 'bz2','curl','enchant','gd2','gettext','gmp','imap','intl','ldap','openssl','pgsql','pdo_pgsql','snmp','tidy','xsl'
    $flags = @('-n','-d',"extension_dir=$dir\ext")
    foreach ($name in $modules) { $flags += @('-d',"extension=php_$name.dll") }
    $source = @'
<?php
if (imap_base64('VkM5') !== 'VC9' || !is_array(ldap_explode_dn('cn=test,dc=example', 0))) exit(2);
if (!is_bool(snmp_get_quick_print()) || pg_unescape_bytea('VC9') !== 'VC9' || !in_array('pgsql', PDO::getAvailableDrivers())) exit(3);
if (!enchant_broker_init() || gmp_strval(gmp_mul(6, 7)) !== '42' || !tidy_parse_string('<p>VC9</p>')) exit(4);
if (!curl_init() || strlen(openssl_random_pseudo_bytes(8)) !== 8 || INTL_ICU_VERSION !== '49.1.2') exit(5);
if (!imagecreatetruecolor(2, 2) || !class_exists('XSLTProcessor') || gettext('VC9') !== 'VC9') exit(6);
if (bzdecompress(bzcompress('VC9')) !== 'VC9' || gzuncompress(gzcompress('VC9')) !== 'VC9') exit(7);
echo 'PASS ', PHP_VERSION, ' ', implode(' ', get_loaded_extensions()), PHP_EOL;
'@
    Set-Content -Path check.php -Value $source -Encoding ascii
    $output = & .\php.exe @flags check.php 2>&1
    $exit = $LASTEXITCODE
    $output | ForEach-Object { Write-Host $_ }
    if ($exit -or ($output -join ' ') -match 'Warning:|Fatal error:' -or ($output -join ' ') -notmatch 'PASS ') {
        throw "Packaged PHP extension tests failed ($exit)"
    }
} finally {
    Pop-Location
}
