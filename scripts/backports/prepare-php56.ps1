$ErrorActionPreference = 'Stop'

# The VC11 SDK uses OpenSSL 1.0 and compiles C declarations in C89 mode.
git apply --whitespace=nowarn "$PSScriptRoot/php56-vc11.patch"
if ($LASTEXITCODE -ne 0) { throw 'Unable to apply the PHP 5.6 VC11 changes' }

# Preserve the original month name bytes regardless of the compiler code page.
$file = (Resolve-Path 'ext/calendar/jewish.c').Path
$source = [IO.File]::ReadAllText($file, [Text.Encoding]::Latin1)
$escaped = [regex]::Replace($source, '"[\xe0-\xfa '']+"', {
    param($literal)
    [regex]::Replace($literal.Value, '[\xe0-\xfa]', {
        param($letter)
        '\' + [Convert]::ToString([int][char]$letter.Value, 8)
    })
})
if ($escaped -cmatch '[^\x00-\x7f]') { throw 'Unexpected calendar source encoding' }
[IO.File]::WriteAllText($file, $escaped, [Text.Encoding]::ASCII)
