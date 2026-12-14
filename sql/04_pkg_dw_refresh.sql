-- =============================================================================
-- File        : 04_pkg_dw_refresh.sql
-- Project     : Northgate Retail BI
-- Author      : Erinder Simakaj
-- Description : PL/SQL package PKG_DW_REFRESH.
--               Runs five data-quality checks, blocks the materialised view
--               refresh if any FAIL-severity check fails, and schedules itself
--               every Monday at 06:00 via DBMS_SCHEDULER.
--
-- Architecture principle:
--   Bad data must NEVER refresh the reporting layer. A dashboard showing
--   last week's correct numbers is preferable to one showing this week's
--   wrong ones. ETL_RUN_LOG always records what happened; DQ_LOG records
--   which specific check failed and how many rows were affected.
--
-- Run as: RETAIL_DW @ localhost:1521/FREEPDB1
-- =============================================================================

-- ─────────────────────────────────────────────────────────────────────────────
-- PACKAGE SPECIFICATION
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE PACKAGE pkg_dw_refresh AS

  -- Entry point: run all DQ checks then conditionally refresh MV_SALES_MONTHLY.
  -- Raises ORA-20001 if any FAIL-severity check failed.
  -- Commits ETL_RUN_LOG and DQ_LOG via autonomous transactions so the log
  -- is durable even if the calling session rolls back.
  PROCEDURE refresh_all;

END pkg_dw_refresh;
/

-- ─────────────────────────────────────────────────────────────────────────────
-- PACKAGE BODY
-- ─────────────────────────────────────────────────────────────────────────────
CREATE OR REPLACE PACKAGE BODY pkg_dw_refresh AS

  -- ---------------------------------------------------------------------------
  -- log_run: update ETL_RUN_LOG status and finished_at.
  -- PRAGMA AUTONOMOUS_TRANSACTION: writes survive a main-transaction rollback.
  -- ---------------------------------------------------------------------------
  PROCEDURE log_run (
    p_run_id IN NUMBER,
    p_status IN VARCHAR2,
    p_msg    IN VARCHAR2
  ) IS
    PRAGMA AUTONOMOUS_TRANSACTION;
  BEGIN
    UPDATE etl_run_log
       SET status      = p_status,
           message     = SUBSTR(p_msg, 1, 4000),
           finished_at = SYSTIMESTAMP
     WHERE run_id = p_run_id;
    COMMIT;
  END log_run;

  -- ---------------------------------------------------------------------------
  -- record_check: insert one DQ_LOG row per check invocation.
  -- PRAGMA AUTONOMOUS_TRANSACTION: written independently of main tx.
  -- ---------------------------------------------------------------------------
  PROCEDURE record_check (
    p_run_id NUMBER,
    p_name   VARCHAR2,
    p_sev    VARCHAR2,
    p_failed NUMBER
  ) IS
    PRAGMA AUTONOMOUS_TRANSACTION;
  BEGIN
    INSERT INTO dq_log (run_id, check_name, severity, rows_failed, status)
    VALUES (
      p_run_id,
      p_name,
      p_sev,
      p_failed,
      CASE WHEN p_failed = 0 THEN 'PASS' ELSE p_sev END
    );
    COMMIT;
  END record_check;

  -- ---------------------------------------------------------------------------
  -- run_dq_checks: execute all five quality checks.
  -- Returns the count of FAIL-severity checks that did not pass.
  -- ---------------------------------------------------------------------------
  FUNCTION run_dq_checks (p_run_id NUMBER) RETURN NUMBER IS
    v_cnt   NUMBER;
    v_fails NUMBER := 0;
  BEGIN
    -- CHECK 1 · NET_AMOUNT_ARITHMETIC (FAIL)
    -- NET_AMOUNT must equal GROSS_AMOUNT - DISCOUNT_AMOUNT within 1p.
    -- A breach means data was loaded incorrectly or manipulated.
    SELECT COUNT(*)
      INTO v_cnt
      FROM fact_sales
     WHERE ABS(net_amount - (gross_amount - discount_amount)) > 0.01;
    record_check(p_run_id, 'NET_AMOUNT_ARITHMETIC', 'FAIL', v_cnt);
    IF v_cnt > 0 THEN v_fails := v_fails + 1; END IF;

    -- CHECK 2 · QTY_POSITIVE (FAIL)
    -- Returns are out of scope; no negative or zero quantities should exist.
    SELECT COUNT(*)
      INTO v_cnt
      FROM fact_sales
     WHERE qty <= 0;
    record_check(p_run_id, 'QTY_POSITIVE', 'FAIL', v_cnt);
    IF v_cnt > 0 THEN v_fails := v_fails + 1; END IF;

    -- CHECK 3 · NO_FUTURE_DATES (FAIL)
    -- No transaction should be dated after today. Indicates a system clock
    -- issue or erroneous batch load.
    SELECT COUNT(*)
      INTO v_cnt
      FROM fact_sales f
      JOIN dim_date d ON d.date_key = f.date_key
     WHERE d.cal_date > TRUNC(SYSDATE);
    record_check(p_run_id, 'NO_FUTURE_DATES', 'FAIL', v_cnt);
    IF v_cnt > 0 THEN v_fails := v_fails + 1; END IF;

    -- CHECK 4 · NEGATIVE_MARGIN_LINES (WARN)
    -- Lines where net_amount < cost_amount indicate clearance pricing or
    -- errors. Permitted, but always worth visibility before a trading meeting.
    SELECT COUNT(*)
      INTO v_cnt
      FROM fact_sales
     WHERE net_amount < cost_amount;
    record_check(p_run_id, 'NEGATIVE_MARGIN_LINES', 'WARN', v_cnt);
    -- WARN: does not increment v_fails; MV refresh proceeds.

    -- CHECK 5 · SNAPSHOT_COMPLETE (FAIL)
    -- The latest inventory snapshot must cover every store × active-product
    -- combination. A shortfall means the nightly feed dropped rows.
    SELECT (SELECT COUNT(*) FROM dim_store)
           * (SELECT COUNT(*) FROM dim_product WHERE is_active = 'Y')
           - COUNT(*)
      INTO v_cnt
      FROM fact_inventory
     WHERE snapshot_date_key = (SELECT MAX(snapshot_date_key) FROM fact_inventory);
    record_check(p_run_id, 'SNAPSHOT_COMPLETE', 'FAIL', ABS(v_cnt));
    IF v_cnt <> 0 THEN v_fails := v_fails + 1; END IF;

    RETURN v_fails;
  END run_dq_checks;

  -- ---------------------------------------------------------------------------
  -- refresh_all: public entry point.
  -- ---------------------------------------------------------------------------
  PROCEDURE refresh_all IS
    v_run_id NUMBER;
    v_fails  NUMBER;
  BEGIN
    -- Open the run log entry
    INSERT INTO etl_run_log (status)
    VALUES ('RUNNING')
    RETURNING run_id INTO v_run_id;
    COMMIT;

    -- Run data-quality checks
    v_fails := run_dq_checks(v_run_id);

    -- Block refresh on any FAIL-severity check failure
    IF v_fails > 0 THEN
      log_run(
        v_run_id,
        'FAILED',
        v_fails || ' blocking DQ check(s) failed. MV_SALES_MONTHLY not refreshed. '
        || 'See DQ_LOG where run_id = ' || v_run_id
      );
      RAISE_APPLICATION_ERROR(
        -20001,
        'DQ failed for run_id ' || v_run_id
        || '. See DQ_LOG for details.'
      );
    END IF;

    -- All FAIL-severity checks passed: refresh the MV
    DBMS_MVIEW.REFRESH(
      list          => 'MV_SALES_MONTHLY',
      method        => 'C',           -- Complete refresh
      atomic_refresh => TRUE           -- Keeps the old data until new is ready
    );

    log_run(v_run_id, 'SUCCESS', 'All DQ checks passed. MV_SALES_MONTHLY refreshed.');

  EXCEPTION
    WHEN OTHERS THEN
      -- Log any unexpected error that is not our own DQ raise
      IF SQLCODE <> -20001 THEN
        log_run(v_run_id, 'FAILED', SQLERRM);
      END IF;
      RAISE;
  END refresh_all;

END pkg_dw_refresh;
/

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 2 · DBMS_SCHEDULER JOB
-- Runs every Monday at 06:00. Power BI scheduled refresh runs at 07:00,
-- leaving a one-hour buffer for the DQ + MV refresh to complete.
-- ─────────────────────────────────────────────────────────────────────────────
BEGIN
  -- Drop the job if it already exists (makes this script idempotent on re-run)
  BEGIN
    DBMS_SCHEDULER.DROP_JOB(job_name => 'JOB_DW_REFRESH', force => TRUE);
  EXCEPTION
    WHEN OTHERS THEN NULL;   -- job did not exist; ignore
  END;

  DBMS_SCHEDULER.CREATE_JOB(
    job_name        => 'JOB_DW_REFRESH',
    job_type        => 'STORED_PROCEDURE',
    job_action      => 'PKG_DW_REFRESH.REFRESH_ALL',
    start_date      => NEXT_DAY(TRUNC(SYSDATE), 'MONDAY')
                       + INTERVAL '6' HOUR,
    repeat_interval => 'FREQ=WEEKLY;BYDAY=MON;BYHOUR=6;BYMINUTE=0',
    enabled         => TRUE,
    comments        => 'Northgate Retail BI weekly DQ + MV refresh. Must complete before Power BI scheduled refresh at 07:00.'
  );
END;
/

-- ─────────────────────────────────────────────────────────────────────────────
-- SECTION 3 · GRANT READ ACCESS ON LOG TABLES TO RETAIL_RO
-- Allows RETAIL_RO to monitor refresh status without schema-owner access.
-- ─────────────────────────────────────────────────────────────────────────────
GRANT SELECT ON etl_run_log TO retail_ro;
GRANT SELECT ON dq_log      TO retail_ro;

PROMPT ================================================================
PROMPT  PKG_DW_REFRESH compiled. JOB_DW_REFRESH scheduled (Mon 06:00).
PROMPT  To run manually: EXEC pkg_dw_refresh.refresh_all;
PROMPT  To check results: SELECT * FROM etl_run_log ORDER BY started_at DESC;
PROMPT                    SELECT * FROM dq_log WHERE run_id = <id>;
PROMPT ================================================================
