param([switch]$KeepBuild)
$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
# cjpm 1.0.5 on Windows can fail when the project path contains non-ASCII characters.
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$stage = Join-Path $tempRoot ('cjdiag-check-' + [guid]::NewGuid().ToString('N'))
if ($stage -match '[^\x20-\x7e]') {
    throw 'cjpm 1.0.5 needs an ASCII-only temporary path. Point TEMP to an English folder before retrying.'
}
$null = New-Item -ItemType Directory -Path $stage
Write-Host "Build directory: $stage"
foreach ($relative in @('src', 'examples')) {
    $folder = Join-Path $project $relative
    foreach ($file in Get-ChildItem -LiteralPath $folder -Recurse -File) {
        if ($file.FullName -match '[\\/]target[\\/]' -or $file.Extension -notin '.cj','.toml','.txt','.json') { continue }
        $path = Join-Path $stage $file.FullName.Substring($project.Length + 1)
        $null = New-Item -ItemType Directory -Force -Path (Split-Path $path -Parent)
        Copy-Item -LiteralPath $file.FullName -Destination $path
    }
}
Copy-Item -LiteralPath (Join-Path $project 'cjpm.toml') -Destination $stage
Push-Location $stage
try {
    cjpm build --skip-script
    if ($LASTEXITCODE -ne 0) { throw 'Library build failed' }
    # Do not launch std.testrunner.exe on Windows. CI runs the full suite on Linux.
    $expected = @{
        editor = @('"kind":"quickfix"','"version":7','"newText":"3"')
        cli = @('--verify','--json','--stdin')
        batch = @('cjdiag-batch','--json','--demo')
        arguments = @('add(2, 3)','Int64','invalid=true stale=true')
        decisions = @('print_number','print_text','println("three")','stale=true')
        review = @('verified 2/3','var count: Int64 = 3','stale=true')
        singlefile = @('three','count: Int64 = 3','compile_passed')
        firstlook = @('cjdiag','input.cj','Int64','String')
        quickstart = @('Array.slice','len: Int64','"character":29')
        inspect = @('sema_wrong_number_of_arguments','input.cj:3:30')
        lookup = @('log-range','row-cut','Log.cut')
        export = @('"version":"2.1.0"','"startColumn":30')
    }
    foreach ($name in @('firstlook','quickstart','inspect','lookup','export','cli','editor','singlefile','review','decisions','arguments','batch')) {
        $example = Get-Item -LiteralPath (Join-Path 'examples' $name)
        Push-Location $example.FullName
        try {
            cjpm build --skip-script
            if ($LASTEXITCODE -ne 0) { throw "Build failed: $name" }
            $output = & (Join-Path $example.FullName 'target/release/bin/main.exe')
            if ($LASTEXITCODE -ne 0) { throw "Example failed: $name (exit $LASTEXITCODE)" }
            foreach ($marker in $expected[$name]) {
                if (-not ($output -join "`n").Contains($marker)) { throw "Missing $marker in $name" }
            }
            if ($name -eq 'firstlook' -or $name -eq 'quickstart') { Write-Output $output }
            Write-Output "PASS  $name"
        } finally { Pop-Location }
    }
} finally {
    Pop-Location
    if (-not $KeepBuild) {
        $item = Get-Item -LiteralPath $stage
        if ($item.FullName -eq $stage -and $item.Parent.FullName -eq $tempRoot.TrimEnd('\','/') -and
            $item.Name -match '^cjdiag-check-[a-f0-9]{32}$' -and -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Remove-Item -LiteralPath $item.FullName -Recurse -Force
        }
    }
}
