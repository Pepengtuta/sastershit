### Option 1: Safe DELETE + reset ID counter 

Automatically cascades to incident_attachments and incident_status_logs, then resets the IDs back to 1:

```DELETE FROM incident_reports;
ALTER TABLE incident_reports AUTO_INCREMENT = 1;
ALTER TABLE incident_attachments AUTO_INCREMENT = 1;
ALTER TABLE incident_status_logs AUTO_INCREMENT = 1;
```

### Option 2: TRUNCATE all three tables together

Faster and automatically resets AUTO_INCREMENT to 1:
```
SET FOREIGN_KEY_CHECKS = 0;
TRUNCATE TABLE incident_attachments;
TRUNCATE TABLE incident_status_logs;
TRUNCATE TABLE incident_reports;
SET FOREIGN_KEY_CHECKS = 1;
```

*(Note: this wipes database rows only — if incident_attachments points to uploaded files on disk/storage, those files aren't removed by SQL.)*