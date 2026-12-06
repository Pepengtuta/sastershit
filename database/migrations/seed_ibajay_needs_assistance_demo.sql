-- ============================================================
-- OBILAK / UGYON - IBAJAY NEEDS & ASSISTANCE DEMO SEED
-- ------------------------------------------------------------
-- Creates multiple Ibajay evacuation centers, center profiles,
-- declared needs, and assistance pledges across ALL stages:
--   * Pledged
--   * Sent
--   * Delivered (awaiting Barangay receipt confirmation)
--   * Delivered + Confirmed Received (received_at + qty_received)
--   * Over-pledged (over_pledge_flag = 1)
--   * Zero-pledge center (triggers unmet/zero-pledge alert)
--
-- Does NOT delete incident_reports (safe to use alongside
-- seed_ibajay_demo_reports.sql). All rows use is_demo = 1.
-- ============================================================

START TRANSACTION;

SET @mdr_id   = (SELECT id FROM `users` WHERE `username` = 'mdr_ibajay' LIMIT 1);
SET @pho_id   = COALESCE((SELECT id FROM `users` WHERE `username` = 'pdrrmo' LIMIT 1), (SELECT id FROM `users` WHERE `username` = 'phoadmin' LIMIT 1));
SET @mayor_id = (SELECT id FROM `users` WHERE `sub_role` = 'mayor_ibajay' LIMIT 1);
SET @actor_id = COALESCE(@mdr_id, @pho_id, 1);

-- 1. Seed 8 demo evacuation centers across Ibajay
INSERT INTO `evacuation_centers`
  (`barangay`, `municipality`, `center_name`, `center_type`, `capacity`, `current_evacuees`, `status`, `contact_person`, `contact_number`, `latitude`, `longitude`, `is_demo`)
VALUES
  ('Naisud',    'Ibajay', 'Naisud National High School', 'School',            250, 185, 'Needs Supplies', 'Brgy. Sec. Naisud',    '09171234501', 11.792490343, 122.191828529, 1),
  ('Poblacion', 'Ibajay', 'Ibajay Civic Center',         'Gymnasium',         300, 240, 'Open',           'Poblacion Focal',      '09171234502', 11.819840997, 122.160104299, 1),
  ('Agbago',    'Ibajay', 'Agbago Evacuation Pavilion',  'Multi-Purpose Hall',180, 180, 'Full',           'Agbago Chairman',      '09171234503', 11.816222345, 122.149421729, 1),
  ('Ondoy',     'Ibajay', 'Ondoy Elementary School',     'School',            160, 110, 'Needs Supplies', 'Ondoy BHERT Lead',     '09171234504', 11.814028599, 122.130622379, 1),
  ('Maloco',    'Ibajay', 'Maloco Barangay Covered Court','Covered Court',    140,  88, 'Open',           'Maloco Secretary',     '09171234505', 11.778166403, 122.151197584, 1),
  ('Aslum',     'Ibajay', 'Aslum Community Hall',        'Barangay Facility', 120,  64, 'Open',           'Aslum Chairman',       '09171234506', 11.823705844, 122.156864379, 1),
  ('Aquino',    'Ibajay', 'Aquino Chapel Annex',         'Church',            100,  52, 'Needs Supplies', 'Aquino Focal',         '09171234507', 11.809174975, 122.111607943, 1),
  ('Naile',     'Ibajay', 'Naile Primary School',        'School',            150,  75, 'Open',           'Naile Chairman',       '09171234508', 11.757433426, 122.174797369, 1);

-- 2. Vulnerable-sector profiles for each demo center
INSERT INTO `evac_center_profile`
  (`evac_center_id`, `total_evacuees`, `families`, `pregnant`, `lactating_mothers`, `infants`, `children`, `older_persons`, `pwd`, `sick`, `injured`, `source`, `is_demo`, `updated_by`)
SELECT
  ec.id,
  ec.current_evacuees,
  GREATEST(1, FLOOR(ec.current_evacuees / 4)),
  MOD(ec.id, 5) + 1,
  MOD(ec.id, 6) + 2,
  MOD(ec.id, 7) + 2,
  FLOOR(ec.current_evacuees * 0.28),
  FLOOR(ec.current_evacuees * 0.14),
  MOD(ec.id, 4) + 2,
  MOD(ec.id, 5) + 1,
  MOD(ec.id, 3),
  'manual',
  1,
  @actor_id
FROM `evacuation_centers` ec
WHERE ec.municipality = 'Ibajay'
  AND ec.is_demo = 1
  AND NOT EXISTS (SELECT 1 FROM `evac_center_profile` p WHERE p.evac_center_id = ec.id);

-- 3. Declare multiple needs per demo center
INSERT INTO `evac_center_needs` (`evac_center_id`, `item`, `unit`, `qty_needed`, `is_demo`, `created_by`)
SELECT ec.id, 'Food Packs', 'packs', 150, 1, @actor_id
FROM `evacuation_centers` ec WHERE ec.municipality = 'Ibajay' AND ec.is_demo = 1;

INSERT INTO `evac_center_needs` (`evac_center_id`, `item`, `unit`, `qty_needed`, `is_demo`, `created_by`)
SELECT ec.id, 'Drinking Water', 'liters', 300, 1, @actor_id
FROM `evacuation_centers` ec WHERE ec.municipality = 'Ibajay' AND ec.is_demo = 1;

INSERT INTO `evac_center_needs` (`evac_center_id`, `item`, `unit`, `qty_needed`, `is_demo`, `created_by`)
SELECT ec.id, 'Hygiene Kits', 'kits', 40, 1, @actor_id
FROM `evacuation_centers` ec WHERE ec.municipality = 'Ibajay' AND ec.is_demo = 1
  AND ec.center_name IN ('Naisud National High School', 'Ibajay Civic Center', 'Agbago Evacuation Pavilion', 'Ondoy Elementary School');

INSERT INTO `evac_center_needs` (`evac_center_id`, `item`, `unit`, `qty_needed`, `is_demo`, `created_by`)
SELECT ec.id, 'Rice', 'sacks', 25, 1, @actor_id
FROM `evacuation_centers` ec WHERE ec.municipality = 'Ibajay' AND ec.is_demo = 1
  AND ec.center_name IN ('Naisud National High School', 'Ibajay Civic Center', 'Maloco Barangay Covered Court', 'Naile Primary School');

INSERT INTO `evac_center_needs` (`evac_center_id`, `item`, `unit`, `qty_needed`, `is_demo`, `created_by`)
SELECT ec.id, 'Maternity Kits', 'kits', 15, 1, @actor_id
FROM `evacuation_centers` ec WHERE ec.municipality = 'Ibajay' AND ec.is_demo = 1
  AND ec.center_name IN ('Agbago Evacuation Pavilion', 'Ondoy Elementary School', 'Aquino Chapel Annex');

-- 4. Seed pledges across all statuses (leaving Aquino Chapel Annex with ZERO pledges)
-- 4a. Delivered & Confirmed Received (Barangay confirmed)
INSERT INTO `evac_assistance`
  (`evac_center_id`, `need_id`, `donor_user_id`, `donor_label`, `item`, `unit`, `qty`, `qty_received`, `status`,
   `pledged_at`, `sent_at`, `delivered_at`, `received_at`, `confirmed_by_user_id`, `remarks`, `over_pledge_flag`, `is_demo`)
SELECT
  n.evac_center_id, n.id, COALESCE(@mdr_id, @actor_id), 'MDRRMO Ibajay', n.item, n.unit, 80, 80, 'Delivered',
  NOW() - INTERVAL 2 DAY, NOW() - INTERVAL 36 HOUR, NOW() - INTERVAL 24 HOUR, NOW() - INTERVAL 20 HOUR,
  @actor_id, 'Batch 1 received and verified by barangay.', 0, 1
FROM `evac_center_needs` n
JOIN `evacuation_centers` ec ON ec.id = n.evac_center_id
WHERE ec.is_demo = 1 AND ec.center_name IN ('Naisud National High School', 'Ibajay Civic Center') AND n.item = 'Food Packs';

-- 4b. Delivered (awaiting Barangay receipt confirmation)
INSERT INTO `evac_assistance`
  (`evac_center_id`, `need_id`, `donor_user_id`, `donor_label`, `item`, `unit`, `qty`, `qty_received`, `status`,
   `pledged_at`, `sent_at`, `delivered_at`, `received_at`, `confirmed_by_user_id`, `remarks`, `over_pledge_flag`, `is_demo`)
SELECT
  n.evac_center_id, n.id, COALESCE(@pho_id, @actor_id), 'PDRRMO / PHO Aklan', n.item, n.unit, 150, NULL, 'Delivered',
  NOW() - INTERVAL 1 DAY, NOW() - INTERVAL 16 HOUR, NOW() - INTERVAL 4 HOUR, NULL,
  NULL, 'Dropped off at center gate; awaiting barangay confirmation.', 0, 1
FROM `evac_center_needs` n
JOIN `evacuation_centers` ec ON ec.id = n.evac_center_id
WHERE ec.is_demo = 1 AND ec.center_name IN ('Agbago Evacuation Pavilion', 'Maloco Barangay Covered Court') AND n.item = 'Drinking Water';

-- 4c. Sent (in transit)
INSERT INTO `evac_assistance`
  (`evac_center_id`, `need_id`, `donor_user_id`, `donor_label`, `item`, `unit`, `qty`, `qty_received`, `status`,
   `pledged_at`, `sent_at`, `delivered_at`, `received_at`, `confirmed_by_user_id`, `remarks`, `over_pledge_flag`, `is_demo`)
SELECT
  n.evac_center_id, n.id, COALESCE(@mayor_id, @mdr_id, @actor_id), 'Office of the Mayor - Ibajay', n.item, n.unit, 30, NULL, 'Sent',
  NOW() - INTERVAL 12 HOUR, NOW() - INTERVAL 3 HOUR, NULL, NULL,
  NULL, 'Dispatched via municipal utility truck.', 0, 1
FROM `evac_center_needs` n
JOIN `evacuation_centers` ec ON ec.id = n.evac_center_id
WHERE ec.is_demo = 1 AND ec.center_name IN ('Naisud National High School', 'Ondoy Elementary School') AND n.item = 'Hygiene Kits';

-- 4d. Pledged (committed, not yet dispatched)
INSERT INTO `evac_assistance`
  (`evac_center_id`, `need_id`, `donor_user_id`, `donor_label`, `item`, `unit`, `qty`, `qty_received`, `status`,
   `pledged_at`, `sent_at`, `delivered_at`, `received_at`, `confirmed_by_user_id`, `remarks`, `over_pledge_flag`, `is_demo`)
SELECT
  n.evac_center_id, n.id, COALESCE(@pho_id, @actor_id), 'Provincial Health Office', n.item, n.unit, 20, NULL, 'Pledged',
  NOW() - INTERVAL 2 HOUR, NULL, NULL, NULL,
  NULL, 'Scheduled for morning dispatch.', 0, 1
FROM `evac_center_needs` n
JOIN `evacuation_centers` ec ON ec.id = n.evac_center_id
WHERE ec.is_demo = 1 AND ec.center_name IN ('Aslum Community Hall', 'Naile Primary School') AND n.item = 'Food Packs';

-- 4e. Over-pledge example (exceeds remaining need on Ibajay Civic Center Rice)
INSERT INTO `evac_assistance`
  (`evac_center_id`, `need_id`, `donor_user_id`, `donor_label`, `item`, `unit`, `qty`, `qty_received`, `status`,
   `pledged_at`, `sent_at`, `delivered_at`, `received_at`, `confirmed_by_user_id`, `remarks`, `over_pledge_flag`, `is_demo`)
SELECT
  n.evac_center_id, n.id, COALESCE(@mdr_id, @actor_id), 'MDRRMO Ibajay', n.item, n.unit, 35, NULL, 'Pledged',
  NOW() - INTERVAL 1 HOUR, NULL, NULL, NULL,
  NULL, 'Buffer stock included (exceeds 25-sack target).', 1, 1
FROM `evac_center_needs` n
JOIN `evacuation_centers` ec ON ec.id = n.evac_center_id
WHERE ec.is_demo = 1 AND ec.center_name = 'Ibajay Civic Center' AND n.item = 'Rice'
LIMIT 1;

COMMIT;

