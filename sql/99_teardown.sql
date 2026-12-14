-- =============================================================================
-- File        : 99_teardown.sql
-- Project     : Northgate Retail BI
-- Author      : Erinder Simakaj
-- Description : Complete teardown script. Removes all objects created by the
--               01–04 scripts in reverse dependency order.
--
-- WARNING: This script is DESTRUCTIVE. All data will be lost permanently.
--          Run only in a development or testing environment.
--
-- Run as   : SYSDBA (for the DROP USER at the end), or as RETAIL_DW for all
--            object-level drops (the CASCADE in DROP USER also drops them).
--            Running the full script as SYSDBA is the safest approach.
--
-- Usage    : @99_teardown.sql
-- =============================================================================

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 1 · SAFETY PROMPT
-- Uncomment the two PROMPT lines if running interactively; they give the DBA
-- one last chance to abort before irreversible damage is done.
-- ─────────────────────────────────────────────────────────────────────────────
PROMPT ================================================================
PROMPT  WARNING: Northgate Retail BI TEARDOWN
PROMPT  This will DROP the RETAIL_DW schema and RETAIL_RO user.
PROMPT  ALL DATA WILL BE PERMANENTLY LOST.
PROMPT  Press Ctrl-C to abort now.
PROMPT ================================================================

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 2 · DROP SCHEDULER JOB
-- Must be dropped before the owning user is dropped; also makes the teardown
-- safe to re-run on a partially configured instance.
-- ─────────────────────────────────────────────────────────────────────────────
BEGIN
  DBMS_SCHEDULER.DROP_JOB(
    job_name  => 'RETAIL_DW.JOB_DW_REFRESH',
    force     => TRUE
  );
  DBMS_OUTPUT.PUT_LINE('JOB_DW_REFRESH dropped.');
EXCEPTION
  WHEN OTHERS THEN
    -- Ignore if already absent
    DBMS_OUTPUT.PUT_LINE('JOB_DW_REFRESH not found (ignored).');
END;
/

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 3 · DROP OBJECTS IN DEPENDENCY ORDER
-- Although DROP USER CASCADE removes everything, listing objects explicitly
-- gives visibility and allows partial teardown if needed.
-- ─────────────────────────────────────────────────────────────────────────────

-- Package
DROP PACKAGE RETAIL_DW.PKG_DW_REFRESH;

-- Materialised View
DROP MATERIALIZED VIEW RETAIL_DW.MV_SALES_MONTHLY;

-- Views (no data, drop order does not matter)
DROP VIEW RETAIL_DW.VW_SALES_YOY;
DROP VIEW RETAIL_DW.VW_INVENTORY_HEALTH;

-- Fact tables (reference dims via FK — drop facts first)
DROP TABLE RETAIL_DW.FACT_SALES      CASCADE CONSTRAINTS PURGE;
DROP TABLE RETAIL_DW.FACT_INVENTORY  CASCADE CONSTRAINTS PURGE;

-- Log tables (reference each other via FK)
DROP TABLE RETAIL_DW.DQ_LOG          CASCADE CONSTRAINTS PURGE;
DROP TABLE RETAIL_DW.ETL_RUN_LOG     CASCADE CONSTRAINTS PURGE;

-- Dimension tables (no remaining FK dependencies after facts are gone)
DROP TABLE RETAIL_DW.DIM_DATE        CASCADE CONSTRAINTS PURGE;
DROP TABLE RETAIL_DW.DIM_STORE       CASCADE CONSTRAINTS PURGE;
DROP TABLE RETAIL_DW.DIM_PRODUCT     CASCADE CONSTRAINTS PURGE;

-- Staging tables (created and populated by 02_generate_data.sql)
DROP TABLE RETAIL_DW.STG_TXN         PURGE;
DROP TABLE RETAIL_DW.STG_LINE        PURGE;

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 4 · DROP USERS
-- CASCADE removes all objects owned by the user and invalidates all grants.
-- ─────────────────────────────────────────────────────────────────────────────
DROP USER RETAIL_RO  CASCADE;
DROP USER RETAIL_DW  CASCADE;

PROMPT ================================================================
PROMPT  Teardown complete. RETAIL_DW and RETAIL_RO have been removed.
PROMPT  Re-run 00_create_users.sql to start fresh.
PROMPT ================================================================
