-- Seen-based NEW badges for MDR (PCF) and PDR (PHO).
-- Seen timestamps do not change report status; they only clear the NEW badge.

ALTER TABLE incident_reports
    ADD COLUMN mdr_seen_at DATETIME NULL DEFAULT NULL AFTER referred_to_pho,
    ADD COLUMN mdr_seen_by INT NULL DEFAULT NULL AFTER mdr_seen_at,
    ADD COLUMN pdr_seen_at DATETIME NULL DEFAULT NULL AFTER mdr_seen_by,
    ADD COLUMN pdr_seen_by INT NULL DEFAULT NULL AFTER pdr_seen_at;

-- Legacy MDR acknowledgment rows become normal forwarded rows, already seen.
UPDATE incident_reports ir
SET ir.mdr_seen_at = COALESCE(
        (SELECT MAX(l.created_at) FROM incident_status_logs l
         WHERE l.incident_report_id = ir.id
           AND (l.new_status = 'Under MDR Review' OR l.old_status = 'Under MDR Review')),
        ir.created_at
    ),
    ir.mdr_seen_by = (
        SELECT l.updated_by FROM incident_status_logs l
        WHERE l.incident_report_id = ir.id
          AND (l.new_status = 'Under MDR Review' OR l.old_status = 'Under MDR Review')
        ORDER BY l.created_at DESC, l.id DESC
        LIMIT 1
    ),
    ir.status = 'Forwarded to PCF'
WHERE ir.status = 'Under MDR Review';

-- Legacy PDR acknowledgment rows become normal referred rows, already seen.
UPDATE incident_reports ir
SET ir.pdr_seen_at = COALESCE(
        (SELECT MAX(l.created_at) FROM incident_status_logs l
         WHERE l.incident_report_id = ir.id
           AND (l.new_status = 'Under PHO Review' OR l.old_status = 'Under PHO Review')),
        ir.created_at
    ),
    ir.pdr_seen_by = (
        SELECT l.updated_by FROM incident_status_logs l
        WHERE l.incident_report_id = ir.id
          AND (l.new_status = 'Under PHO Review' OR l.old_status = 'Under PHO Review')
        ORDER BY l.created_at DESC, l.id DESC
        LIMIT 1
    ),
    ir.status = 'Referred to PHO'
WHERE ir.status = 'Under PHO Review';
