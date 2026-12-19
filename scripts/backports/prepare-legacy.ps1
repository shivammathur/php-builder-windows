param([Parameter(Mandatory)][ValidateSet('5.3','5.4','5.5')][string]$Series)
$ErrorActionPreference = 'Stop'
$patch = "php$($Series.Replace('.', ''))-msvc-compat.patch"
git apply --whitespace=nowarn "$PSScriptRoot/$patch"
if ($LASTEXITCODE -ne 0) { throw "Unable to apply $patch" }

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
