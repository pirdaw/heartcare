// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'package:cloud_firestore_platform_interface/cloud_firestore_platform_interface.dart';
import 'package:firebase_auth_platform_interface/firebase_auth_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/firebase_core_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

class MockFirebaseAppPlatform extends FirebaseAppPlatform {
  MockFirebaseAppPlatform(super.name, super.options);
}

class MockFirebasePlatform extends FirebasePlatform {
  MockFirebasePlatform() : super();

  final List<FirebaseAppPlatform> _apps = [];

  @override
  List<FirebaseAppPlatform> get apps => List.unmodifiable(_apps);

  @override
  Future<FirebaseAppPlatform> initializeApp({
    String? name,
    FirebaseOptions? options,
  }) async {
    final effectiveName = name ?? defaultFirebaseAppName;
    final app = MockFirebaseAppPlatform(
      effectiveName,
      options ??
          const FirebaseOptions(
            apiKey: 'mock_api_key',
            appId: 'mock_app_id',
            messagingSenderId: 'mock_sender_id',
            projectId: 'mock_project_id',
          ),
    );
    _apps.removeWhere((a) => a.name == effectiveName);
    _apps.add(app);
    return app;
  }

  @override
  FirebaseAppPlatform app([String name = defaultFirebaseAppName]) {
    final existing = _apps.where((a) => a.name == name).firstOrNull;
    if (existing != null) return existing;
    final newApp = MockFirebaseAppPlatform(
      name,
      const FirebaseOptions(
        apiKey: 'mock_api_key',
        appId: 'mock_app_id',
        messagingSenderId: 'mock_sender_id',
        projectId: 'mock_project_id',
      ),
    );
    _apps.add(newApp);
    return newApp;
  }
}

class MockFirebaseAuthPlatform extends FirebaseAuthPlatform {
  MockFirebaseAuthPlatform({super.appInstance});

  static final StreamController<UserPlatform?> _authStateController =
      StreamController<UserPlatform?>.broadcast();
  static UserPlatform? _currentUserPlatform;
  static void Function()? onSignOut;

  static void setMockUser(UserPlatform? user) {
    _currentUserPlatform = user;
    _authStateController.add(user);
  }

  static void reset() {
    _currentUserPlatform = null;
    onSignOut = null;
  }

  @override
  FirebaseAuthPlatform delegateFor({required FirebaseApp app}) {
    return MockFirebaseAuthPlatform(appInstance: app);
  }

  @override
  FirebaseAuthPlatform setInitialValues({
    InternalUserDetails? currentUser,
    String? languageCode,
  }) {
    return this;
  }

  @override
  UserPlatform? get currentUser => _currentUserPlatform;

  @override
  Stream<UserPlatform?> authStateChanges() async* {
    yield _currentUserPlatform;
    yield* _authStateController.stream;
  }

  @override
  Stream<UserPlatform?> idTokenChanges() async* {
    yield _currentUserPlatform;
    yield* _authStateController.stream;
  }

  @override
  Stream<UserPlatform?> userChanges() async* {
    yield _currentUserPlatform;
    yield* _authStateController.stream;
  }

  @override
  Future<void> signOut() async {
    _currentUserPlatform = null;
    _authStateController.add(null);
    onSignOut?.call();
  }
}

class MockFirebaseFirestorePlatform extends FirebaseFirestorePlatform {
  MockFirebaseFirestorePlatform({super.appInstance, super.databaseChoice});

  static final Map<String, Map<String, dynamic>> _documents = {};

  static void setDocument(String path, Map<String, dynamic>? data) {
    if (data == null) {
      _documents.remove(path);
    } else {
      _documents[path] = Map<String, dynamic>.from(data);
    }
  }

  static Map<String, dynamic>? getDocument(String path) {
    return _documents[path];
  }

  static void clearDocuments() {
    _documents.clear();
  }

  @override
  FirebaseFirestorePlatform delegateFor({
    required FirebaseApp app,
    required String databaseId,
  }) {
    return this;
  }

  @override
  CollectionReferencePlatform collection(String collectionPath) {
    return MockCollectionReferencePlatform(this, collectionPath);
  }

  @override
  DocumentReferencePlatform doc(String documentPath) {
    return MockDocumentReferencePlatform(this, documentPath);
  }
}

class MockCollectionReferencePlatform extends CollectionReferencePlatform {
  MockCollectionReferencePlatform(super.firestore, super.path);

  @override
  DocumentReferencePlatform doc([String? path]) {
    final parent = this.path;
    final effectivePath = (path == null || path.isEmpty)
        ? '$parent/auto_id'
        : '$parent/$path';
    return firestore.doc(effectivePath);
  }

  @override
  Stream<QuerySnapshotPlatform> snapshots({
    bool includeMetadataChanges = false,
    required ListenSource listenSource,
  }) {
    return Stream.empty();
  }
}

class MockDocumentReferencePlatform extends DocumentReferencePlatform {
  MockDocumentReferencePlatform(super.firestore, super.path);

  static bool throwOnGet = false;
  static String? throwOnGetPath;

  static void resetErrors() {
    throwOnGet = false;
    throwOnGetPath = null;
  }

  @override
  Future<DocumentSnapshotPlatform> get([GetOptions options = const GetOptions()]) async {
    if (throwOnGet || (throwOnGetPath != null && path == throwOnGetPath)) {
      throw FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
        message: 'Layanan Firestore tidak dapat diakses saat ini',
      );
    }
    final data = MockFirebaseFirestorePlatform.getDocument(path);
    return DocumentSnapshotPlatform(
      firestore,
      path,
      data,
      InternalSnapshotMetadata(hasPendingWrites: false, isFromCache: false),
    );
  }

  @override
  Stream<DocumentSnapshotPlatform> snapshots({
    bool includeMetadataChanges = false,
    required ListenSource listenSource,
  }) {
    return Stream.empty();
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    MockFirebaseFirestorePlatform.setDocument(path, data);
  }

  @override
  Future<void> update(Map<FieldPath, dynamic> data) async {
    final existing = MockFirebaseFirestorePlatform.getDocument(path) ?? {};
    final updated = Map<String, dynamic>.from(existing);
    data.forEach((key, value) {
      if (key.components.isNotEmpty) {
        updated[key.components.first] = value;
      }
    });
    MockFirebaseFirestorePlatform.setDocument(path, updated);
  }

  @override
  Future<void> delete() async {
    MockFirebaseFirestorePlatform.setDocument(path, null);
  }
}

Future<void> setupMockFirebase() async {
  TestWidgetsFlutterBinding.ensureInitialized();

  FirebasePlatform.instance = MockFirebasePlatform();
  FirebaseAuthPlatform.instance = MockFirebaseAuthPlatform();
  FirebaseFirestorePlatform.instance = MockFirebaseFirestorePlatform();

  await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: 'mock_api_key',
      appId: 'mock_app_id',
      messagingSenderId: 'mock_sender_id',
      projectId: 'mock_project_id',
    ),
  );
}
