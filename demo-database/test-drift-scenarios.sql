-- ============================================================================
-- test-drift-scenarios.sql
-- Tests various drift scenarios one by one
-- Run this as SYSTEM user connected to DEV1 PDB
-- ============================================================================

WHENEVER SQLERROR EXIT FAILURE
SET DEFINE OFF
SET SERVEROUTPUT ON

ALTER SESSION SET CURRENT_SCHEMA = demo_insurance;

PROMPT === SCENARIO 1: UNDO previous changes ===
DELETE FROM ref_country WHERE country_code = 'XX';
COMMIT;

PROMPT === SCENARIO 2: Changed value in REF_COVERAGE_TYPE ===
UPDATE ref_coverage_type SET base_annual_premium = base_annual_premium + 10 WHERE coverage_code = 'HOME_BLDG';
COMMIT;
SELECT coverage_code, base_annual_premium FROM ref_coverage_type WHERE coverage_code = 'HOME_BLDG';

PROMPT === SCENARIO 3: Missing row (DELETE from REF_CLAIM_STATUS) ===
-- Note: Don't actually delete yet, just show what would happen
-- DELETE FROM ref_claim_status WHERE status_code = 'CLOSED';
-- For now, let's demonstrate the changed value detection works

SELECT COUNT(*) AS ref_coverage_type_rows FROM ref_coverage_type;
