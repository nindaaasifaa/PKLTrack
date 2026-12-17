class ApiUnavailableException implements Exception {
  const ApiUnavailableException(this.message);

  final String message;

  @override
  String toString() => message;
}

class ApiResponseException extends FormatException {
  const ApiResponseException(this.statusCode, super.message);

  final int statusCode;
}

class OfflineAuthStorageException implements Exception {
  const OfflineAuthStorageException(this.message);

  final String message;

  @override
  String toString() => message;
}

class LocalJournalPhotoException implements Exception {
  const LocalJournalPhotoException(this.message);

  final String message;

  @override
  String toString() => message;
}

class LocalProfilePhotoException implements Exception {
  const LocalProfilePhotoException(this.message);

  final String message;

  @override
  String toString() => message;
}
