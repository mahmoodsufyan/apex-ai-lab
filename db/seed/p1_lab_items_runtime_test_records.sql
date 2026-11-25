-- =============================================================================
-- P1_LAB_ITEMS - retained runtime test records (ITEM_ID 21 and 41)
-- =============================================================================
-- Source: live APEXLAB.P1_LAB_ITEMS, verified read-only on 2026-11-25.
--
-- These two rows were created during manual Phase 1 runtime testing. They are
-- NOT part of the six-row synthetic seed in p1_lab_items_seed.sql.
--
-- RETENTION IS OWNER-APPROVED (2026-11-25). The rows must not be deleted; this
-- file records them separately so the synthetic baseline stays distinguishable
-- from manual test activity.
--
-- This file is a preservation record. The Phase 1 closure does NOT execute it.
-- =============================================================================

INSERT INTO p1_lab_items
    (item_id, item_name, category, status, needed_by, amount, created_at)
VALUES
    (21, 'Webcam', 'PERIPHERALS', 'NEW', DATE '2026-12-20', 150.00,
     TIMESTAMP '2026-11-25 00:00:00.000000');

INSERT INTO p1_lab_items
    (item_id, item_name, category, status, needed_by, amount, created_at)
VALUES
    (41, 'test', 'EQUIPMENT', 'NEW', DATE '2026-11-30', 300.00,
     TIMESTAMP '2026-11-25 00:00:00.000000');

COMMIT;
