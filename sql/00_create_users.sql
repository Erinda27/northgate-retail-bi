-- =============================================================================
-- File        : 00_create_users.sql
-- Project     : Northgate Retail BI
-- Author      : Erinder Simakaj
-- Description : Create the RETAIL_DW owner schema and RETAIL_RO read-only
--               account. Run once as SYSDBA / a DBA account connected to
--               FREEPDB1.
-- Usage       : sqlplus sys/password@localhost:1521/FREEPDB1 as sysdba
--               @00_create_users.sql
-- =============================================================================

-- ── Owner schema ─────────────────────────────────────────────────────────────
CREATE USER retail_dw
  IDENTIFIED BY "&dw_password"
  DEFAULT TABLESPACE users
  TEMPORARY TABLESPACE temp
  QUOTA UNLIMITED ON users;

GRANT CREATE SESSION      TO retail_dw;
GRANT CREATE TABLE        TO retail_dw;
GRANT CREATE VIEW         TO retail_dw;
GRANT CREATE MATERIALIZED VIEW TO retail_dw;
GRANT CREATE PROCEDURE    TO retail_dw;
GRANT CREATE SEQUENCE     TO retail_dw;
GRANT CREATE JOB          TO retail_dw;    -- required for DBMS_SCHEDULER
GRANT EXECUTE ON DBMS_SCHEDULER TO retail_dw;
GRANT EXECUTE ON DBMS_MVIEW     TO retail_dw;
GRANT EXECUTE ON DBMS_STATS     TO retail_dw;
GRANT EXECUTE ON DBMS_RANDOM    TO retail_dw;

-- ── Read-only consumer (BI tools, Excel VBA) ─────────────────────────────────
CREATE USER retail_ro
  IDENTIFIED BY "&ro_password"
  DEFAULT TABLESPACE users
  TEMPORARY TABLESPACE temp;

GRANT CREATE SESSION TO retail_ro;

-- ── Grant SELECT on all DW objects to RETAIL_RO after the schema is built ────
-- Run this block after 01_ddl.sql and 03_views.sql have executed:
--
--   GRANT SELECT ON retail_dw.dim_date          TO retail_ro;
--   GRANT SELECT ON retail_dw.dim_store         TO retail_ro;
--   GRANT SELECT ON retail_dw.dim_product       TO retail_ro;
--   GRANT SELECT ON retail_dw.fact_sales        TO retail_ro;
--   GRANT SELECT ON retail_dw.fact_inventory    TO retail_ro;
--   GRANT SELECT ON retail_dw.mv_sales_monthly  TO retail_ro;
--   GRANT SELECT ON retail_dw.vw_sales_yoy      TO retail_ro;
--   GRANT SELECT ON retail_dw.vw_inventory_health TO retail_ro;
--   GRANT SELECT ON retail_dw.etl_run_log       TO retail_ro;
--   GRANT SELECT ON retail_dw.dq_log            TO retail_ro;
--
-- Or run the convenience block below (copy, paste, uncomment):
--
-- BEGIN
--   FOR obj IN (
--     SELECT object_name, object_type
--     FROM   all_objects
--     WHERE  owner = 'RETAIL_DW'
--     AND    object_type IN ('TABLE','VIEW','MATERIALIZED VIEW')
--   ) LOOP
--     EXECUTE IMMEDIATE
--       'GRANT SELECT ON retail_dw.' || obj.object_name
--       || ' TO retail_ro';
--   END LOOP;
-- END;
-- /

PROMPT ================================================================
PROMPT  Users RETAIL_DW and RETAIL_RO created successfully.
PROMPT  Next step: connect as RETAIL_DW and run 01_ddl.sql
PROMPT ================================================================
