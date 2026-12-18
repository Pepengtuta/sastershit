-- Track report origin ('web', 'app', 'sms') and optional SMS sender number.
ALTER TABLE incident_reports
    ADD COLUMN source VARCHAR(16) NOT NULL DEFAULT 'app' AFTER status,
    ADD COLUMN sms_sender VARCHAR(32) NULL DEFAULT NULL AFTER source;

