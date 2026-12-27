$ErrorActionPreference = 'Stop'
$project = Split-Path $PSScriptRoot -Parent
# cjpm 1.0.5 on Windows can fail when the project path contains non-ASCII characters.
$stage = Join-Path ([IO.Path]::GetTempPath()) ('cjdiag-check-' + [guid]::NewGuid().ToString('N'))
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
    foreach ($example in Get-ChildItem examples -Directory) {
        Push-Location $example.FullName
        try {
            cjpm run --skip-script
            if ($LASTEXITCODE -ne 0) { throw "Example failed: $($example.Name)" }
        } finally { Pop-Location }
    }
} finally { Pop-Location }
