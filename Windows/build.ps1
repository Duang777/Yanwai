# Run in an x64 VS Developer PowerShell with the Windows SDK and Swift installed.
# Build only. No registration, installation, downloads or activation.
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root ".build/windows"
foreach ($tool in "cl.exe", "swiftc.exe") {
    Get-Command $tool -ErrorAction Stop | Out-Null
}
if ($env:VSCMD_ARG_TGT_ARCH -ne "x64") {
    throw "An x64 VS Developer PowerShell is required."
}
New-Item -ItemType Directory -Path $out -Force | Out-Null
$files = Get-Content (Join-Path $PSScriptRoot "CoreSources.txt") | ForEach-Object {
    Join-Path $root "Core/$_.swift"
}
$files += Join-Path $PSScriptRoot "Engine.swift"
Push-Location $out
try {
    $cpp = Join-Path $PSScriptRoot "TextService.cpp"
    $exports = Join-Path $PSScriptRoot "Yanwai.def"
    & cl.exe /nologo /std:c++17 /EHsc /MD /utf-8 /W4 /O2 /c /D_WIN32_WINNT=0x0A00 /DUNICODE /D_UNICODE $cpp
    if ($LASTEXITCODE) { throw "TSF compilation failed" }
    $flags = @("-Xlinker", "/DEF:$exports", "-Xlinker", "/IMPLIB:Yanwai.lib")
    foreach ($lib in "ole32", "oleaut32", "user32", "gdi32", "uuid", "comctl32") {
        $flags += @("-Xlinker", "$lib.lib")
    }
    & swiftc.exe -swift-version 6 -parse-as-library -O -emit-library -module-name YanwaiEngine @files TextService.obj @flags -o Yanwai.dll
    if ($LASTEXITCODE) { throw "Swift engine or TSF link failed" }
    & cl.exe /nologo /std:c++17 /EHsc /MD /utf-8 /W4 /UNDEBUG (Join-Path $PSScriptRoot "Tests/Memory.cpp") Yanwai.lib /Fe:Memory.exe
    if ($LASTEXITCODE) { throw "Memory test compilation failed" }
    $utf8 = [System.Text.UTF8Encoding]::new($false, $true)
    foreach ($file in "Resources/Pinyin.tsv", "Keyboard/Context.tsv", "Keyboard/Extended.tsv") {
        $text = [System.IO.File]::ReadAllText((Join-Path $root $file), $utf8)
        $destination = Join-Path $out (Split-Path -Leaf $file)
        [System.IO.File]::WriteAllText($destination, $text.Replace("`r`n", "`n"), $utf8)
    }
    Write-Output "Built $out/Yanwai.dll and Memory.exe. Nothing registered."
} finally {
    Pop-Location
}
