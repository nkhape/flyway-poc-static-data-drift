-- ============================================================================
-- test-filter-scenarios.sql
-- Tests that filters work correctly (should NOT show as drift)
-- ============================================================================

WHENEVER SQLERROR EXIT FAILURE
SET DEFINE OFF
SET SERVEROUTPUT ON

ALTER SESSION SET CURRENT_SCHEMA = demo_insurance;

PROMPT === FILTER TEST 1: Revert previous change ===
UPDATE ref_coverage_type SET base_annual_premium = 350 WHERE coverage_code = 'HOME_BLDG';
COMMIT;

PROMPT === FILTER TEST 2: Change a FILTERED column (should NOT be detected as drift) ===
UPDATE ref_coverage_type SET internal_notes = 'Changed in this environment' WHERE coverage_code = 'MOTOR_TPL';
COMMIT;
SELECT coverage_code, internal_notes FROM ref_coverage_type WHERE coverage_code = 'MOTOR_TPL';

PROMPT === FILTER TEST 3: Verify row filter on CFG_SETTING (ENVIRONMENT rows should not be detected) ===
-- Note: According to flyway.toml, CFG_SETTING is listed but no row filter is configured yet
-- So ENVIRONMENT rows WILL show as changes. We can test this.
-- For now, let's just show the current ENVIRONMENT settings
SELECT setting_key, setting_value, setting_scope FROM cfg_setting WHERE setting_scope = 'ENVIRONMENT' ORDER BY setting_key;
