-- ============================================================================
-- reset-to-baseline.sql
-- Resets DEMO_INSURANCE back to its original baseline state
-- ============================================================================

WHENEVER SQLERROR EXIT FAILURE
SET DEFINE OFF
SET SERVEROUTPUT ON

ALTER SESSION SET CURRENT_SCHEMA = demo_insurance;

PROMPT === Resetting to baseline ===

-- Undo the internal_notes change
UPDATE ref_coverage_type SET internal_notes = NULL WHERE coverage_code = 'MOTOR_TPL' AND internal_notes = 'Changed in this environment';

-- Verify baseline
SELECT COUNT(*) AS ref_country_rows FROM ref_country;
SELECT COUNT(*) AS ref_claim_status_rows FROM ref_claim_status;
SELECT COUNT(*) AS ref_coverage_type_rows FROM ref_coverage_type;
SELECT COUNT(*) AS cfg_setting_rows FROM cfg_setting;

COMMIT;
PROMPT === Baseline reset complete ===
