<#
.SYNOPSIS
    Simple test - completely reset database, then test
#>

$env:DRIFT_TARGET_USER = 'demo_insurance'
# Note: Set DRIFT_TARGET_PASSWORD environment variable before running this script
if (-not $env:DRIFT_TARGET_PASSWORD) {
    Write-Host "ERROR: DRIFT_TARGET_PASSWORD environment variable must be set" -ForegroundColor Red
    exit 2
}

Write-Host ""
Write-Host "============================================================================" -ForegroundColor Cyan
Write-Host "SIMPLE TEST: Reset Database + Test Script" -ForegroundColor Cyan
Write-Host "============================================================================" -ForegroundColor Cyan
Write-Host ""

# Step 0: Completely reset database to baseline
Write-Host "STEP 0: Resetting database to clean baseline..." -ForegroundColor Yellow
Write-Host ""

$resetSql = @"
ALTER SESSION SET CURRENT_SCHEMA = demo_insurance;
DELETE FROM ref_country WHERE country_code = 'XX';
COMMIT;
"@

$null = echo $resetSql | sqlplus -L system/$($env:DRIFT_TARGET_PASSWORD)@//localhost:1521/DEV1 2>&1

Write-Host "✅ Database reset" -ForegroundColor Green
Write-Host ""

# Step 1: Test with CLEAN database (should show no drift)
Write-Host "STEP 1: Testing with CLEAN database (expect exit code 0)" -ForegroundColor Yellow
Write-Host ""

$output1 = & .\Test-StaticDataDrift.ps1 `
  -Tag 'v1.0.0' `
  -TargetUrl 'jdbc:oracle:thin:@//localhost:1521/DEV1' `
  -Schema 'DEMO_INSURANCE' `
  -RepoPath '.' 2>&1

$exitCode1 = $LASTEXITCODE

Write-Host $output1 | Select-String "No drift|DRIFT|exit"

if ($exitCode1 -eq 0) {
    Write-Host "✅ PASS: No drift detected (clean database)" -ForegroundColor Green
} else {
    Write-Host "❌ FAIL: Expected exit code 0, got $exitCode1" -ForegroundColor Red
}

Write-Host ""

# Step 2: Introduce drift
Write-Host "STEP 2: Introducing drift (adding extra country XX)..." -ForegroundColor Yellow
Write-Host ""

$insertSql = @"
ALTER SESSION SET CURRENT_SCHEMA = demo_insurance;
INSERT INTO ref_country VALUES ('XX', 'Testland', 'Other', 'Y');
COMMIT;
SELECT COUNT(*) FROM ref_country;
"@

$insertResult = echo $insertSql | sqlplus -L system/$($env:DRIFT_TARGET_PASSWORD)@//localhost:1521/DEV1 2>&1
Write-Host $insertResult | Select-String "row|[0-9]+$" | Select-Object -Last 1

Write-Host "✅ Drift introduced" -ForegroundColor Green
Write-Host ""

# Step 3: Test with DRIFT (should show drift)
Write-Host "STEP 3: Testing with DRIFT (expect exit code 1)" -ForegroundColor Yellow
Write-Host ""

$output2 = & .\Test-StaticDataDrift.ps1 `
  -Tag 'v1.0.0' `
  -TargetUrl 'jdbc:oracle:thin:@//localhost:1521/DEV1' `
  -Schema 'DEMO_INSURANCE' `
  -RepoPath '.' 2>&1

$exitCode2 = $LASTEXITCODE

Write-Host $output2 | Select-String "No drift|DRIFT|exit"

if ($exitCode2 -eq 1) {
    Write-Host "✅ PASS: Drift detected" -ForegroundColor Green
} else {
    Write-Host "❌ FAIL: Expected exit code 1, got $exitCode2" -ForegroundColor Red
}

Write-Host ""

# Summary
Write-Host "============================================================================" -ForegroundColor Cyan
Write-Host "SUMMARY" -ForegroundColor Cyan
Write-Host "============================================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "Test 1 (Clean DB):   Exit code $exitCode1 $(if ($exitCode1 -eq 0) {'✅ PASS'} else {'❌ FAIL'})"
Write-Host "Test 2 (With Drift): Exit code $exitCode2 $(if ($exitCode2 -eq 1) {'✅ PASS'} else {'❌ FAIL'})"
Write-Host ""

if ($exitCode1 -eq 0 -and $exitCode2 -eq 1) {
    Write-Host "🎉 ALL TESTS PASSED!" -ForegroundColor Green
    exit 0
} else {
    Write-Host "⚠️  Some tests failed" -ForegroundColor Red
    exit 1
}
