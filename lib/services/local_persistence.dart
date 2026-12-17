export 'local_persistence_stub.dart'
    if (dart.library.io) 'local_persistence_sqlite.dart'
    show initializeLocalPersistence;
