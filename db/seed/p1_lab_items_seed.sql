-- =============================================================================
-- P1_LAB_ITEMS - original six synthetic seed records
-- =============================================================================
-- Source: live APEXLAB.P1_LAB_ITEMS, verified read-only on 2026-11-25.
-- These six rows are the dataset used by the Phase 1 practice pages
-- (page 2 inline interactive report, page 4 form, page 5 faceted search).
--
-- IDs are stated explicitly so the recorded rows are reproducible. Loading this
-- script into an empty table with a BY DEFAULT identity column leaves the
-- identity sequence at its initial position; advance the sequence (or omit the
-- explicit IDs) before relying on generated keys for later inserts.
--
-- This file is a preservation record. The Phase 1 closure does NOT execute it.
-- =============================================================================

INSERT INTO p1_lab_items
    (item_id, item_name, category, status, needed_by, amount, created_at)
VALUES
    (1, 'Keyboard', 'PERIPHERALS', 'NEW', DATE '2026-12-03', 75.00,
     TIMESTAMP '2026-11-24 22:55:12.962263');

INSERT INTO p1_lab_items
    (item_id, item_name, category, status, needed_by, amount, created_at)
VALUES
    (2, 'Monitor', 'EQUIPMENT', 'PENDING', DATE '2026-12-05', 250.00,
     TIMESTAMP '2026-11-24 22:55:37.881944');

INSERT INTO p1_lab_items
    (item_id, item_name, category, status, needed_by, amount, created_at)
VALUES
    (3, 'Mouse', 'PERIPHERALS', 'APPROVED', DATE '2026-12-07', 30.00,
     TIMESTAMP '2026-11-24 22:55:47.703299');

INSERT INTO p1_lab_items
    (item_id, item_name, category, status, needed_by, amount, created_at)
VALUES
    (4, 'Headset', 'PERIPHERALS', 'NEW', DATE '2026-12-10', 90.00,
     TIMESTAMP '2026-11-24 22:55:57.710320');

INSERT INTO p1_lab_items
    (item_id, item_name, category, status, needed_by, amount, created_at)
VALUES
    (5, 'Laptop Stand', 'ACCESSORIES', 'PENDING', DATE '2026-12-12', 55.00,
     TIMESTAMP '2026-11-24 22:56:04.863409');

INSERT INTO p1_lab_items
    (item_id, item_name, category, status, needed_by, amount, created_at)
VALUES
    (6, 'Docking Station', 'ACCESSORIES', 'APPROVED', DATE '2026-12-15', 180.00,
     TIMESTAMP '2026-11-24 22:56:13.922067');

COMMIT;
