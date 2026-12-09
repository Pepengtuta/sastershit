/// Display labels for incident report statuses.
///
/// Mirrors the web side's incident_status_label() / status_display() in
/// app/includes/functions.php.
String incidentStatusLabel(String status, {String? municipality}) {
  if (status == 'Forwarded to PCF') {
    if (municipality == 'Kalibo') return 'Forwarded to MDR-Kalibo';
    if (municipality == 'Ibajay') return 'Forwarded to MDR-Ibajay';
    return 'Forwarded to Municipal (MDR)';
  }
  if (status == 'Verified') {
    return 'Accepted';
  }
  if (status == 'Referred to PHO' || status == 'Forwarded to PHO') {
    return 'Referred to Provincial (PHO)';
  }
  return status;
}

/// Display-only text for status filter dropdown options.
String statusFilterLabel(String status) {
  if (status == 'Forwarded to PCF') return 'Forward to MDR';
  if (status == 'Verified') return 'Accepted';
  return status;
}
