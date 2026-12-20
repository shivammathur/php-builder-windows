<#
.Synopsis
Installs PHP for Windows.
.Description
Installs stable PHP 8.0 through 8.6 or downloads a nightly build for newer versions.
.Parameter Architecture
The architecture of the PHP to be installed (x86 for 32-bit, x64 for 64-bit).
.Parameter ThreadSafe
A boolean value to indicate if the Thread-Safe version should be installed or not.
You usually install the ThreadSafe version if you plan to use PHP with Apache, or the NonThreadSafe version if you'll use PHP in CGI mode.
.Parameter Path
The path of the directory where PHP will be installed.
.Parameter Version
The PHP version
 #>
param (
  [Parameter(Mandatory, Position = 1)]
  [ValidateSet('x86', 'x64')]
  [string] $Architecture,
  [Parameter(Mandatory, Position = 2)]
  [bool] $ThreadSafe,
  [Parameter(Mandatory, Position = 3)]
  [ValidateLength(1, [int]::MaxValue)]
  [string] $Path,
  [Parameter(Position = 4)]
  [ValidateLength(1, [int]::MaxValue)]
  [string] $Version = '8.6'
)

function Get-File($Url, $FallbackUrl, $OutFile, $Retries = 3, $TimeoutSec = 0, $Download) {
  foreach ($uri in @($Url) * $Retries + $FallbackUrl) {
    try {
      if ($Download) {
        return [IO.File]::WriteAllBytes($OutFile, $Download.GetAwaiter().GetResult())
      }
      return Invoke-WebRequest $uri -OutFile $OutFile -TimeoutSec $TimeoutSec -UseBasicParsing -ErrorAction Stop
    } catch {
      if ($uri -eq $FallbackUrl) { throw }
      $Download = $null
    }
  }
}

$Path = (New-Item -ItemType Directory -Path $Path -Force).FullName
$ts = if ($ThreadSafe) { 'ts' } else { 'nts' }
$desktop = $PSVersionTable.PSEdition -eq 'Desktop'
if ($desktop) { Add-Type -AssemblyName System.Net.Http }
$client = [Net.Http.HttpClient]::new()
try {
  $client.Timeout = [TimeSpan]::FromSeconds(30)
  $extensions = foreach ($name in 'xdebug', 'pcov') {
    $file = "php${Version}_${ts}_${Architecture}_$name.dll"
    $url = "https://github.com/shivammathur/php-extensions-windows/releases/latest/download/$file"
    @{
      Url = $url
      FallbackUrl = "https://artifacts.php-extensions-windows.setup-php.com/$file"
      OutFile = "$Path\ext\php_$name.dll"
      Download = $client.GetByteArrayAsync($url)
      TimeoutSec = 30
    }
  }

  if ($Version -match '^8\.[0-6](?!\d)') {
    Install-Php -Version $Version -Architecture $Architecture -ThreadSafe $ThreadSafe -InstallVC -Path $Path -TimeZone UTC -InitialPhpIni Production -Force
  } else {
    $suffix = if (!$ThreadSafe) { '-nts' }
    $file = "php-$Version.0-dev$suffix-Win32-vs18-$Architecture.zip"
    $repo = "shivammathur/php-builder-windows"
    $zip = "$Path\master.zip"
    Get-File "https://github.com/$repo/releases/download/php$Version/$file" "https://dl.cloudsmith.io/public/$repo/raw/files/$file" $zip
    if ($desktop) {
      Expand-Archive $zip $Path -Force
    } else {
      [IO.Compression.ZipFile]::ExtractToDirectory($zip, $Path, $true)
    }
    Remove-Item $zip
    Copy-Item $Path\php.ini-production $Path\php.ini
  }
  foreach ($extension in $extensions) { Get-File @extension }
} finally {
  $client.Dispose()
}
Move-Item -Path $Path\ext\php_oci8*.dll -Destination $Path\ext\php_oci8.dll -Force
$ini_content = @(
  "extension_dir=$Path\ext"
  "default_charset=UTF-8"
  "opcache.enable=1"
  "opcache.jit_buffer_size=256M"
  "opcache.jit=1235"
)
if ($Version -lt [version]'8.5') {
  $ini_content += "zend_extension=php_opcache.dll"
} elseif (Test-Path $Path\ext\php_opcache.dll) {
  Remove-Item $Path\ext\php_opcache.dll -Force
}
Add-Content -Path $Path\php.ini -Value ($ini_content -join [Environment]::NewLine)
