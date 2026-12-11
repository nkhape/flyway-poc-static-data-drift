-- ============================================================================
-- drop-demo-database.sql
-- Removes the DEMO_INSURANCE schema and everything in it.
-- Run as SYSTEM (or another DBA user) connected to the same PDB.
-- Disconnect any sessions logged in as DEMO_INSURANCE first.
-- (create-demo-database.sql also does this automatically when you re-run it.)
-- ============================================================================

DROP USER demo_insurance CASCADE;
