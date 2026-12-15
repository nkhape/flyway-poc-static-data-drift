param(
    [string]$WorktreePath,
    [string]$ConfigFile = "flyway/flyway.toml",
    [string]$Source = "schemaModel",
    [string]$Target = "target_v4_1_0"
)

Write-Host "WorktreePath: $WorktreePath"
Write-Host "ConfigFile: $ConfigFile"

if (Test-Path $WorktreePath) {
    Push-Location $WorktreePath
    Write-Host "Current location: $(Get-Location)"
    Write-Host "Config file exists: $(Test-Path $ConfigFile)"

    # Test 1: Run flyway with minimal parameters
    Write-Host ""
    Write-Host "Test 1: Minimal command"
    $result = & flyway diff 2>&1
    Write-Host "Result: $result"
    Write-Host "Exit code: $LASTEXITCODE"

    Pop-Location
} else {
    Write-Host "WorktreePath does not exist: $WorktreePath"
}
