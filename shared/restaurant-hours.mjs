export function hasValidWorkingHours(hours) {
  if (!hours || typeof hours.open !== 'string' || typeof hours.close !== 'string') {
    return false;
  }
  const validTime = /^([01][0-9]|2[0-3]):[0-5][0-9]$/;
  return validTime.test(hours.open) && validTime.test(hours.close);
}

export function isWithinWorkingHours(currentTime, open, close) {
  const validTime = /^([01][0-9]|2[0-3]):[0-5][0-9]$/;
  if (!validTime.test(currentTime) || !validTime.test(open) || !validTime.test(close)) {
    return true;
  }

  // Equal opening and closing times represent a closed interval, not 24-hour service.
  if (open === close) return false;

  if (open < close) {
    return currentTime >= open && currentTime < close;
  }

  // Overnight schedule, e.g. 18:00–02:00.
  return currentTime >= open || currentTime < close;
}
