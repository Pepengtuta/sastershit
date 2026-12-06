-- ============================================================
-- OBILAK / UGYON - IBAJAY 35-BARANGAY DEMO SEED
-- ------------------------------------------------------------
-- Creates:
--   1. `<barangay>_bhert` (tanod) accounts for all 35 Ibajay barangays
--      (password: admin123). Skips any username that already exists.
--   2. Ensures `mdr_ibajay` and `pdrrmo` accounts exist.
--   3. Inserts 1 demo incident report per Ibajay barangay (35 reports)
--      with `is_demo = 1`, spanning Pending -> Forwarded to PCF ->
--      Under MDR Review -> Verified -> Responding -> Referred to PHO ->
--      Under PHO Review -> Resolved, plus `incident_status_logs`.
--
-- To remove all demo reports later, run:
--   database/migrations/remove_demo_data.sql
-- ============================================================

START TRANSACTION;

-- 1. Ensure mdr_ibajay and pdrrmo exist (password: admin123)
INSERT INTO `users` (`name`, `username`, `password`, `role`, `sub_role`, `can_manage_users`, `barangay_id`, `status`, `created_at`)
SELECT 'MDR Ibajay Admin', 'mdr_ibajay', '$2y$12$zDXzBY70yowVbIp7PGUTjeFTtBar9p9uxJQGBINBWamke.OfRO42G', 'pcf', 'mdr_ibajay', 0, NULL, 'Active', NOW()
WHERE NOT EXISTS (SELECT 1 FROM `users` WHERE `username` = 'mdr_ibajay');

INSERT INTO `users` (`name`, `username`, `password`, `role`, `sub_role`, `can_manage_users`, `barangay_id`, `status`, `created_at`)
SELECT 'PDRRMO', 'pdrrmo', '$2y$12$zDXzBY70yowVbIp7PGUTjeFTtBar9p9uxJQGBINBWamke.OfRO42G', 'pho', 'pdrrmo', 0, NULL, 'Active', NOW()
WHERE NOT EXISTS (SELECT 1 FROM `users` WHERE `username` = 'pdrrmo');

-- 2. Create <barangay>_bhert accounts for every Ibajay barangay (password: admin123)
INSERT INTO `users` (`name`, `username`, `password`, `role`, `sub_role`, `can_manage_users`, `barangay_id`, `status`, `created_at`)
SELECT
    CONCAT(b.name, ' BHERT'),
    CONCAT(LOWER(REPLACE(REPLACE(REPLACE(b.name, ' ', '_'), '-', '_'), '.', '')), '_bhert'),
    '$2y$12$zDXzBY70yowVbIp7PGUTjeFTtBar9p9uxJQGBINBWamke.OfRO42G',
    'barangay',
    'tanod',
    0,
    b.id,
    'Active',
    NOW()
FROM `barangays` b
WHERE b.municipality = 'Ibajay'
  AND NOT EXISTS (
      SELECT 1 FROM `users` u
      WHERE u.username = CONCAT(LOWER(REPLACE(REPLACE(REPLACE(b.name, ' ', '_'), '-', '_'), '.', '')), '_bhert')
  );

-- 3. Insert 1 demo report per Ibajay barangay (35 reports across all workflow stages)
INSERT INTO `incident_reports` (
    `user_id`, `barangay_id`, `disaster_type`, `incident_datetime`, `exact_location`,
    `road_status`, `road_blockage_causes`, `road_location`,
    `evacuation_needed`, `evacuation_center_id`, `evac_households`, `evac_adults`, `evac_children`, `evac_members`,
    `description`, `assistance_needed`, `latitude`, `longitude`,
    `affected_people`, `injured`, `dead`, `missing`,
    `status`, `referred_to_pho`, `is_demo`, `created_at`, `pin_outside_area`
)
SELECT
    (
        SELECT u.id FROM `users` u
        WHERE u.barangay_id = b.id AND u.role = 'barangay' AND u.status = 'Active'
        ORDER BY (u.sub_role = 'tanod') DESC, u.id ASC
        LIMIT 1
    ) AS user_id,
    b.id AS barangay_id,
    CASE MOD(b.id, 8)
        WHEN 0 THEN 'Flood'
        WHEN 1 THEN 'Typhoon'
        WHEN 2 THEN 'Landslide'
        WHEN 3 THEN 'Storm Surge'
        WHEN 4 THEN 'Fire'
        WHEN 5 THEN 'Disease Outbreak'
        WHEN 6 THEN 'Accident / Mass Casualty Incident'
        ELSE 'Earthquake'
    END AS disaster_type,
    DATE_SUB(NOW(), INTERVAL MOD(b.id, 14) DAY) AS incident_datetime,
    CONCAT('Purok ', (MOD(b.id, 5) + 1), ', Brgy. ', b.name, ', Ibajay') AS exact_location,
    CASE MOD(b.id, 3)
        WHEN 0 THEN 'Passable'
        WHEN 1 THEN 'Partially Passable'
        ELSE 'Obstructed'
    END AS road_status,
    CASE MOD(b.id, 3)
        WHEN 0 THEN ''
        WHEN 1 THEN 'Floodwater'
        ELSE 'Fallen Trees, Landslide Debris'
    END AS road_blockage_causes,
    CASE MOD(b.id, 3)
        WHEN 0 THEN ''
        ELSE CONCAT(b.name, ' Main Access Road')
    END AS road_location,
    CASE WHEN MOD(b.id, 2) = 0 THEN 'Yes' ELSE 'No' END AS evacuation_needed,
    NULL AS evacuation_center_id,
    CASE WHEN MOD(b.id, 2) = 0 THEN (10 + MOD(b.id, 25)) ELSE 0 END AS evac_households,
    CASE WHEN MOD(b.id, 2) = 0 THEN (20 + MOD(b.id, 40)) ELSE 0 END AS evac_adults,
    CASE WHEN MOD(b.id, 2) = 0 THEN (8 + MOD(b.id, 20)) ELSE 0 END AS evac_children,
    CASE WHEN MOD(b.id, 2) = 0 THEN (28 + MOD(b.id, 60)) ELSE 0 END AS evac_members,
    CONCAT('Demo incident report for Brgy. ', b.name, ', Ibajay — generated for UI and workflow load testing.') AS description,
    'Food Packs, Drinking Water, Medical Kits' AS assistance_needed,
    b.latitude,
    b.longitude,
    (40 + MOD(b.id * 17, 300)) AS affected_people,
    CASE WHEN MOD(b.id, 4) = 0 THEN (1 + MOD(b.id, 5)) ELSE 0 END AS injured,
    CASE WHEN MOD(b.id, 9) = 0 THEN 1 ELSE 0 END AS dead,
    CASE WHEN MOD(b.id, 7) = 0 THEN 1 ELSE 0 END AS missing,
    CASE MOD(b.id, 9)
        WHEN 0 THEN 'Pending'
        WHEN 1 THEN 'Reviewed'
        WHEN 2 THEN 'Forwarded to PCF'
        WHEN 3 THEN 'Under MDR Review'
        WHEN 4 THEN 'Verified'
        WHEN 5 THEN 'Responding'
        WHEN 6 THEN 'Referred to PHO'
        WHEN 7 THEN 'Under PHO Review'
        ELSE 'Resolved'
    END AS status,
    CASE WHEN MOD(b.id, 9) IN (6, 7, 8) THEN 1 ELSE 0 END AS referred_to_pho,
    1 AS is_demo,
    DATE_SUB(NOW(), INTERVAL MOD(b.id, 14) DAY) AS created_at,
    0 AS pin_outside_area
FROM `barangays` b
WHERE b.municipality = 'Ibajay';

-- 4. Seed initial + escalation status logs for the newly inserted demo reports
SET @mdr_id = (SELECT id FROM `users` WHERE `username` = 'mdr_ibajay' LIMIT 1);
SET @pho_id = (SELECT id FROM `users` WHERE `username` = 'pdrrmo' LIMIT 1);

-- Initial Pending log for every demo report without logs yet
INSERT INTO `incident_status_logs` (`incident_report_id`, `old_status`, `new_status`, `remarks`, `updated_by`, `created_at`)
SELECT ir.id, NULL, 'Pending', 'Demo report submitted by barangay BHERT.', ir.user_id, ir.created_at
FROM `incident_reports` ir
JOIN `barangays` b ON b.id = ir.barangay_id
WHERE b.municipality = 'Ibajay'
  AND ir.is_demo = 1
  AND NOT EXISTS (SELECT 1 FROM `incident_status_logs` l WHERE l.incident_report_id = ir.id);

-- Forwarded to PCF log for reports past Reviewed
INSERT INTO `incident_status_logs` (`incident_report_id`, `old_status`, `new_status`, `remarks`, `updated_by`, `created_at`)
SELECT ir.id, 'Pending', 'Forwarded to PCF', 'Forwarded to MDR-Ibajay for coordination.', ir.user_id, DATE_ADD(ir.created_at, INTERVAL 10 MINUTE)
FROM `incident_reports` ir
JOIN `barangays` b ON b.id = ir.barangay_id
WHERE b.municipality = 'Ibajay'
  AND ir.is_demo = 1
  AND ir.status IN ('Forwarded to PCF', 'Under MDR Review', 'Verified', 'Responding', 'Referred to PHO', 'Under PHO Review', 'Resolved')
  AND NOT EXISTS (SELECT 1 FROM `incident_status_logs` l WHERE l.incident_report_id = ir.id AND l.new_status = 'Forwarded to PCF');

-- Referred to PHO log for reports escalated to PHO/PDRRMO
INSERT INTO `incident_status_logs` (`incident_report_id`, `old_status`, `new_status`, `remarks`, `updated_by`, `created_at`)
SELECT ir.id, 'Under MDR Review', 'Referred to PHO', 'Escalated to Provincial Health Office / PDRRMO.', COALESCE(@mdr_id, ir.user_id), DATE_ADD(ir.created_at, INTERVAL 30 MINUTE)
FROM `incident_reports` ir
JOIN `barangays` b ON b.id = ir.barangay_id
WHERE b.municipality = 'Ibajay'
  AND ir.is_demo = 1
  AND ir.status IN ('Referred to PHO', 'Under PHO Review', 'Resolved')
  AND NOT EXISTS (SELECT 1 FROM `incident_status_logs` l WHERE l.incident_report_id = ir.id AND l.new_status = 'Referred to PHO');

-- Final current-status log when status is Under PHO Review or Resolved
INSERT INTO `incident_status_logs` (`incident_report_id`, `old_status`, `new_status`, `remarks`, `updated_by`, `created_at`)
SELECT ir.id, 'Referred to PHO', ir.status, CONCAT('Demo status set to ', ir.status, '.'), COALESCE(@pho_id, ir.user_id), DATE_ADD(ir.created_at, INTERVAL 1 HOUR)
FROM `incident_reports` ir
JOIN `barangays` b ON b.id = ir.barangay_id
WHERE b.municipality = 'Ibajay'
  AND ir.is_demo = 1
  AND ir.status IN ('Under PHO Review', 'Resolved')
  AND NOT EXISTS (SELECT 1 FROM `incident_status_logs` l WHERE l.incident_report_id = ir.id AND l.new_status = ir.status);

COMMIT;

