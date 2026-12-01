import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heartcare/pages/admin/admin_dashboard_page.dart';
import 'package:heartcare/pages/admin/screens/admin_email_verification_page.dart';
import 'package:heartcare/pages/doctor_dashboard_page.dart';
import 'package:heartcare/pages/home_page.dart';
import 'package:heartcare/pages/welcome_page.dart';
import 'package:heartcare/services/auth_service.dart';
import 'package:heartcare/services/call_service.dart';
import 'package:heartcare/services/chat_service.dart';
import 'package:heartcare/services/chat_notification_service.dart';
import 'package:heartcare/services/doctor_service.dart';
import 'package:heartcare/widgets/auth_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/mock_firebase.dart';

class FakeIdTokenResult extends Fake implements IdTokenResult {
  @override
  final Map<String, dynamic>? claims;

  FakeIdTokenResult({this.claims});
}

class MockUser extends Fake implements User {
  @override
  final String uid;

  @override
  final String? email;

  @override
  final String? displayName;

  @override
  bool emailVerified;

  Map<String, dynamic> customClaims;
  bool throwOnIdToken;
  bool throwOnSendVerification;
  bool throwOnReload;
  int sendVerificationCount = 0;
  int reloadCount = 0;
  int getIdTokenResultCallCount = 0;
  int forceRefreshCallCount = 0;
  bool lastForceRefreshArg = false;
  Map<String, dynamic>? Function(bool forceRefresh)? claimsProvider;

  MockUser({
    required this.uid,
    this.email,
    this.displayName,
    this.emailVerified = true,
    Map<String, dynamic>? customClaims,
    this.throwOnIdToken = false,
    this.throwOnSendVerification = false,
    this.throwOnReload = false,
    this.claimsProvider,
  }) : customClaims = customClaims ?? {};

  @override
  Future<IdTokenResult> getIdTokenResult([bool forceRefresh = false]) async {
    getIdTokenResultCallCount++;
    lastForceRefreshArg = forceRefresh;
    if (forceRefresh) {
      forceRefreshCallCount++;
    }
    if (throwOnIdToken) {
      throw FirebaseException(
        plugin: 'firebase_auth',
        code: 'network-request-failed',
        message: 'Gagal terhubung ke server auth',
      );
    }
    if (claimsProvider != null) {
      final provided = claimsProvider!(forceRefresh);
      if (forceRefresh && provided != null) {
        customClaims = provided;
      }
      final effectiveClaims = (customClaims.isNotEmpty && !forceRefresh)
          ? customClaims
          : provided;
      return FakeIdTokenResult(claims: effectiveClaims);
    }
    return FakeIdTokenResult(claims: customClaims);
  }

  @override
  Future<void> sendEmailVerification([
    ActionCodeSettings? actionCodeSettings,
  ]) async {
    if (throwOnSendVerification) {
      throw FirebaseAuthException(
        code: 'too-many-requests',
        message: 'Terlalu banyak permintaan pengiriman email.',
      );
    }
    sendVerificationCount++;
  }

  @override
  Future<void> reload() async {
    if (throwOnReload) {
      throw FirebaseException(
        plugin: 'firebase_auth',
        code: 'network-request-failed',
        message: 'Gagal memuat ulang data akun.',
      );
    }
    reloadCount++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late StreamController<User?> authStreamController;

  setUpAll(() async {
    await setupMockFirebase();
  });

  Stream<User?> createMockAuthStateStream() async* {
    yield AuthService.mockCurrentUser;
    yield* authStreamController.stream;
  }

  void setLoggedInUser(User? user) {
    AuthService.mockCurrentUser = user;
    authStreamController.add(user);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    MockFirebaseFirestorePlatform.clearDocuments();
    MockDocumentReferencePlatform.resetErrors();
    authStreamController = StreamController<User?>.broadcast();
    AuthService.mockCurrentUser = null;
    AuthService.mockAuthStateStream = createMockAuthStateStream();
    AuthService.resetSessionTokenCache();

    MockFirebaseAuthPlatform.onSignOut = () {
      setLoggedInUser(null);
    };
  });

  tearDown(() {
    authStreamController.close();
    AuthService.mockCurrentUser = null;
    AuthService.mockAuthStateStream = null;
    AuthService.resetSessionTokenCache();
    MockFirebaseAuthPlatform.reset();
    MockFirebaseFirestorePlatform.clearDocuments();
    MockDocumentReferencePlatform.resetErrors();
  });

  Future<void> pumpAuthGate(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: AuthGate()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  group('TAHAP 1B - Fondasi Autentikasi Admin & AuthGate', () {
    test(
      '1. Pengguna belum login diarahkan ke UserRole.unauthenticated',
      () async {
        setLoggedInUser(null);

        final roleType = await AuthService.instance.getUserRoleType();
        final roleStr = await AuthService.instance.getUserRole();

        expect(roleType, UserRole.unauthenticated);
        expect(roleStr, 'unauthenticated');
      },
    );

    testWidgets('1b. AuthGate merender WelcomePage jika pengguna belum login', (
      WidgetTester tester,
    ) async {
      setLoggedInUser(null);

      await pumpAuthGate(tester);

      expect(find.byType(WelcomePage), findsOneWidget);
      expect(find.byType(AdminDashboardPage), findsNothing);
      expect(find.byType(DoctorDashboardPage), findsNothing);
      expect(find.byType(HomePage), findsNothing);
    });

    test(
      '2. Pasien login normal tanpa claims dikenali sebagai UserRole.patient',
      () async {
        final patientUser = MockUser(
          uid: 'user_patient_123',
          email: 'pasien@heartcare.id',
          customClaims: {},
        );
        setLoggedInUser(patientUser);

        MockFirebaseFirestorePlatform.setDocument('users/user_patient_123', {
          'nama': 'Pasien Budi',
          'email': 'pasien@heartcare.id',
          'role': 'patient',
        });

        final roleType = await AuthService.instance.getUserRoleType();
        final roleStr = await AuthService.instance.getUserRole();

        expect(roleType, UserRole.patient);
        expect(roleStr, 'patient');
      },
    );

    testWidgets('2b. AuthGate merender HomePage untuk akun pasien', (
      WidgetTester tester,
    ) async {
      final patientUser = MockUser(
        uid: 'user_patient_123',
        email: 'pasien@heartcare.id',
        customClaims: {},
      );
      setLoggedInUser(patientUser);

      MockFirebaseFirestorePlatform.setDocument('users/user_patient_123', {
        'nama': 'Pasien Budi',
        'email': 'pasien@heartcare.id',
        'role': 'patient',
      });

      await pumpAuthGate(tester);

      expect(find.byType(HomePage), findsOneWidget);
      expect(find.byType(AdminDashboardPage), findsNothing);
      expect(find.byType(DoctorDashboardPage), findsNothing);

      // Flush timer notifikasi 1.5s + 4.5s auto-dismiss HomePage
      await tester.pump(const Duration(seconds: 6));
    });

    test('3. Dokter login normal dikenali sebagai UserRole.doctor jika memiliki kredensial dokter', () async {
      MockFirebaseFirestorePlatform.setDocument('users/doc_dr_siti_123', {
        'nama': 'dr. Siti Rahma, Sp.JP',
        'role': 'doctor',
        'sip': 'SIP-7890/2026',
        'isActive': true,
      });

      final doctorUser = MockUser(
        uid: 'doc_dr_siti_123',
        email: 'dr.siti@heartcare.id',
        customClaims: {},
      );
      setLoggedInUser(doctorUser);

      expect(await AuthService.instance.getUserRoleType(), UserRole.doctor);
    });

    testWidgets('3b. AuthGate merender DoctorDashboardPage untuk dokter', (
      WidgetTester tester,
    ) async {
      final doctorUser = MockUser(
        uid: 'doc_valent_123',
        email: 'dr.valent@heartcare.id',
        displayName: 'dr. Kavalera Valent, S.T., Sp.JP',
        customClaims: {},
      );
      setLoggedInUser(doctorUser);

      final doctorData = {
        'id': 'doc_valent_123',
        'uid': 'doc_valent_123',
        'nama': 'dr. Kavalera Valent, S.T., Sp.JP',
        'role': 'doctor',
        'sip': '1823/SIP/2026',
        'isActive': true,
      };

      MockFirebaseFirestorePlatform.setDocument(
        'users/doc_valent_123',
        doctorData,
      );
      MockFirebaseFirestorePlatform.setDocument(
        'doctors/doc_valent_123',
        doctorData,
      );
      await DoctorService.instance.cacheDoctor(doctorData);

      await pumpAuthGate(tester);

      expect(find.byType(DoctorDashboardPage), findsOneWidget);
      expect(find.byType(AdminDashboardPage), findsNothing);
      expect(find.byType(HomePage), findsNothing);
    });

    test('4. Admin dengan Custom Claims valid {admin: true} dikenali sebagai UserRole.admin', () async {
      final adminUser = MockUser(
        uid: 'user_admin_001',
        email: 'superadmin@heartcare.id',
        customClaims: {'admin': true},
      );
      setLoggedInUser(adminUser);

      final roleType = await AuthService.instance.getUserRoleType();
      final roleStr = await AuthService.instance.getUserRole();

      expect(roleType, UserRole.admin);
      expect(roleStr, 'admin');
    });

    testWidgets(
      '4b. AuthGate merender AdminDashboardPage untuk Admin dan TIDAK menyetel chat/call role',
      (WidgetTester tester) async {
        final adminUser = MockUser(
          uid: 'user_admin_001',
          email: 'superadmin@heartcare.id',
          customClaims: {'admin': true},
        );
        setLoggedInUser(adminUser);

        ChatService.instance.setActiveRole('patient');
        CallService.instance.setActiveRole('patient');

        await pumpAuthGate(tester);

        expect(find.byType(AdminDashboardPage), findsOneWidget);
        expect(find.text('Admin Dashboard HeartCare'), findsOneWidget);
        expect(find.text('superadmin@heartcare.id'), findsOneWidget);
        expect(find.byType(DoctorDashboardPage), findsNothing);
        expect(find.byType(HomePage), findsNothing);
      },
    );

    test(
      '5. Firestore spoofing role: admin DITOLAK jika Custom Claims tidak ada',
      () async {
        final attackerUser = MockUser(
          uid: 'user_attacker_99',
          email: 'attacker@gmail.com',
          customClaims: {}, // Custom claims admin kosong!
        );
        setLoggedInUser(attackerUser);

        MockFirebaseFirestorePlatform.setDocument('users/user_attacker_99', {
          'nama': 'Attacker User',
          'email': 'attacker@gmail.com',
          'role': 'admin',
        });

        final roleType = await AuthService.instance.getUserRoleType();

        // Wajib ditolak sebagai admin, fallback ke patient
        expect(roleType, isNot(UserRole.admin));
        expect(roleType, UserRole.patient);
      },
    );

    testWidgets(
      '5b. Firestore spoofing role: admin DITOLAK oleh AuthGate dan merender HomePage pasien',
      (WidgetTester tester) async {
        final attackerUser = MockUser(
          uid: 'user_attacker_99',
          email: 'attacker@gmail.com',
          customClaims: {},
        );
        setLoggedInUser(attackerUser);

        MockFirebaseFirestorePlatform.setDocument('users/user_attacker_99', {
          'nama': 'Attacker User',
          'email': 'attacker@gmail.com',
          'role': 'admin',
        });

        await pumpAuthGate(tester);

        expect(find.byType(AdminDashboardPage), findsNothing);
        expect(find.byType(HomePage), findsOneWidget);

        // Flush timer notifikasi 1.5s + 4.5s auto-dismiss HomePage
        await tester.pump(const Duration(seconds: 6));
      },
    );

    test(
      '6. Custom Claims {admin: false} TIDAK diakui sebagai admin',
      () async {
        final revokedUser = MockUser(
          uid: 'user_revoked_77',
          email: 'former_admin@heartcare.id',
          customClaims: {'admin': false},
        );
        setLoggedInUser(revokedUser);

        final roleType = await AuthService.instance.getUserRoleType();

        expect(roleType, isNot(UserRole.admin));
        expect(roleType, UserRole.patient);
      },
    );

    test('7. Custom Claims tidak dikenal {superUser: true} TIDAK diakui sebagai admin', () async {
      final unknownClaimsUser = MockUser(
        uid: 'user_unknown_claims',
        email: 'unknown@heartcare.id',
        customClaims: {'superUser': true, 'moderator': true},
      );
      setLoggedInUser(unknownClaimsUser);

      final roleType = await AuthService.instance.getUserRoleType();

      expect(roleType, isNot(UserRole.admin));
      expect(roleType, UserRole.patient);
    });

    test('8. Token gagal diperiksa akibat kesalahan jaringan menghasilkan UserRole.error', () async {
      final errorUser = MockUser(
        uid: 'user_error_connection',
        email: 'error@heartcare.id',
        throwOnIdToken: true,
      );
      setLoggedInUser(errorUser);

      final roleType = await AuthService.instance.getUserRoleType();
      final roleStr = await AuthService.instance.getUserRole();

      expect(roleType, UserRole.error);
      expect(roleStr, 'error');
    });

    testWidgets(
      '8b. AuthGate menampilkan tampilan error dan tombol Coba Lagi saat verifikasi gagal',
      (WidgetTester tester) async {
        final errorUser = MockUser(
          uid: 'user_error_connection',
          email: 'error@heartcare.id',
          throwOnIdToken: true,
        );
        setLoggedInUser(errorUser);

        await pumpAuthGate(tester);

        expect(find.text('Gagal Memverifikasi Akses Akun'), findsOneWidget);
        expect(find.text('Coba Lagi'), findsOneWidget);
        expect(find.text('Keluar / Ganti Akun'), findsOneWidget);

        expect(find.byType(HomePage), findsNothing);
        expect(find.byType(DoctorDashboardPage), findsNothing);
        expect(find.byType(AdminDashboardPage), findsNothing);
      },
    );

    test(
      '9. Logout membersihkan sesi autentikasi dan merender WelcomePage',
      () async {
        final adminUser = MockUser(
          uid: 'user_admin_logout',
          email: 'admin.logout@heartcare.id',
          customClaims: {'admin': true},
        );
        setLoggedInUser(adminUser);

        expect(await AuthService.instance.getUserRoleType(), UserRole.admin);

        await AuthService.instance.signOut();

        expect(
          await AuthService.instance.getUserRoleType(),
          UserRole.unauthenticated,
        );
      },
    );

    testWidgets(
      '9b. Klik Keluar pada tampilan error mengembalikan ke WelcomePage',
      (WidgetTester tester) async {
        final errorUser = MockUser(
          uid: 'user_error_connection',
          email: 'error@heartcare.id',
          throwOnIdToken: true,
        );
        setLoggedInUser(errorUser);

        await pumpAuthGate(tester);

        expect(find.text('Keluar / Ganti Akun'), findsOneWidget);

        await tester.tap(find.text('Keluar / Ganti Akun'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.byType(WelcomePage), findsOneWidget);
        expect(find.text('Gagal Memverifikasi Akses Akun'), findsNothing);
      },
    );

    testWidgets(
      '10. Pergantian akun secara reaktif mengganti dashboard tanpa residu role sebelumnya',
      (WidgetTester tester) async {
        // 1. Akun pertama: Admin
        final adminUser = MockUser(
          uid: 'admin_session_1',
          email: 'admin1@heartcare.id',
          customClaims: {'admin': true},
        );
        setLoggedInUser(adminUser);

        await pumpAuthGate(tester);

        expect(find.byType(AdminDashboardPage), findsOneWidget);

        // 2. Ganti akun ke Pasien
        final patientUser = MockUser(
          uid: 'patient_session_2',
          email: 'patient2@heartcare.id',
          customClaims: {},
        );
        MockFirebaseFirestorePlatform.setDocument('users/patient_session_2', {
          'nama': 'Pasien Dua',
          'email': 'patient2@heartcare.id',
          'role': 'patient',
        });
        setLoggedInUser(patientUser);
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        // Dashboard langsung beralih ke HomePage
        expect(find.byType(HomePage), findsOneWidget);
        expect(find.byType(AdminDashboardPage), findsNothing);

        // 3. Logout
        setLoggedInUser(null);
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(WelcomePage), findsOneWidget);
        expect(find.byType(HomePage), findsNothing);

        // Flush sisa timer notifikasi
        await tester.pump(const Duration(seconds: 6));
      },
    );

    test('11. Refresh token setelah claim Admin diberikan berhasil membaca claim baru', () async {
      final user = MockUser(
        uid: 'user_promoted',
        email: 'promoted@heartcare.id',
        customClaims: {}, // Belum ada claim admin
      );
      setLoggedInUser(user);

      expect(await AuthService.instance.getUserRoleType(), UserRole.patient);

      user.customClaims = {'admin': true};

      final updatedRole = await AuthService.instance.getUserRoleType(
        forceRefresh: true,
      );
      expect(updatedRole, UserRole.admin);
    });

    testWidgets(
      '12. Kompatibilitas alur navigasi dokter mengaktifkan role chat & call dokter',
      (WidgetTester tester) async {
        final doctorUser = MockUser(
          uid: 'doc_valent_123',
          email: 'dr.valent@heartcare.id',
          displayName: 'dr. Kavalera Valent, S.T., Sp.JP',
          customClaims: {},
        );
        setLoggedInUser(doctorUser);

        ChatService.instance.setActiveRole('patient');
        CallService.instance.setActiveRole('patient');

        final doctorData = {
          'id': 'doc_valent_123',
          'uid': 'doc_valent_123',
          'nama': 'dr. Kavalera Valent, S.T., Sp.JP',
          'role': 'doctor',
          'sip': '1823/SIP/2026',
          'isActive': true,
        };

        MockFirebaseFirestorePlatform.setDocument(
          'users/doc_valent_123',
          doctorData,
        );
        MockFirebaseFirestorePlatform.setDocument(
          'doctors/doc_valent_123',
          doctorData,
        );
        await DoctorService.instance.cacheDoctor(doctorData);

        await pumpAuthGate(tester);

        expect(find.byType(DoctorDashboardPage), findsOneWidget);
        expect(find.byType(AdminDashboardPage), findsNothing);
        expect(find.byType(HomePage), findsNothing);
        expect(ChatService.instance.activeRole, 'doctor');
        expect(CallService.instance.activeRole, 'doctor');
      },
    );
  });

  group('AUDIT KEAMANAN LANJUTAN - Otorisasi Role Dokter Tanpa Ketergantungan Cache', () {
    test('13. Pasien dengan cache lokal yang memuat UID-nya TIDAK memperoleh akses dokter', () async {
      final patientUser = MockUser(
        uid: 'user_patient_cached_uid',
        email: 'pasien.cache@heartcare.id',
        customClaims: {},
      );
      setLoggedInUser(patientUser);

      // Firestore terpercaya menyatakan role: patient
      MockFirebaseFirestorePlatform.setDocument(
        'users/user_patient_cached_uid',
        {
          'nama': 'Pasien Cache Test',
          'email': 'pasien.cache@heartcare.id',
          'role': 'patient',
        },
      );

      // Cache lokal disuntik data dokter seolah-olah UID ini adalah dokter
      await DoctorService.instance.cacheDoctor({
        'id': 'user_patient_cached_uid',
        'uid': 'user_patient_cached_uid',
        'nama': 'dr. Palsu, Sp.JP',
        'role': 'doctor',
        'sip': 'SIP/FAKE/123',
        'isActive': true,
      });

      final roleType = await AuthService.instance.getUserRoleType();

      // Harus mutlak pasien, cache lokal diabaikan untuk otorisasi
      expect(roleType, isNot(UserRole.doctor));
      expect(roleType, UserRole.patient);
    });

    testWidgets(
      '13b. AuthGate merender HomePage dan menolak DoctorDashboardPage meski UID pasien ada di cache',
      (WidgetTester tester) async {
        final patientUser = MockUser(
          uid: 'user_patient_cached_uid',
          email: 'pasien.cache@heartcare.id',
          customClaims: {},
        );
        setLoggedInUser(patientUser);

        MockFirebaseFirestorePlatform.setDocument(
          'users/user_patient_cached_uid',
          {
            'nama': 'Pasien Cache Test',
            'email': 'pasien.cache@heartcare.id',
            'role': 'patient',
          },
        );

        await DoctorService.instance.cacheDoctor({
          'id': 'user_patient_cached_uid',
          'uid': 'user_patient_cached_uid',
          'nama': 'dr. Palsu, Sp.JP',
          'role': 'doctor',
          'sip': 'SIP/FAKE/123',
          'isActive': true,
        });

        await pumpAuthGate(tester);

        expect(find.byType(DoctorDashboardPage), findsNothing);
        expect(find.byType(HomePage), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
      },
    );

    test('14. Pasien dengan data cache dokter palsu tetap TIDAK memperoleh akses dokter', () async {
      final patientUser = MockUser(
        uid: 'user_patient_fake_doc',
        email: 'pasien.fake@heartcare.id',
        customClaims: {},
      );
      setLoggedInUser(patientUser);

      // Firestore: akun pasien tanpa role dokter
      MockFirebaseFirestorePlatform.setDocument('users/user_patient_fake_doc', {
        'nama': 'Pasien Palsu',
        'email': 'pasien.fake@heartcare.id',
        'role': 'patient',
      });

      // Cache lokal disuntik data dokter palsu
      await DoctorService.instance.cacheDoctor({
        'id': 'user_patient_fake_doc',
        'uid': 'user_patient_fake_doc',
        'nama': 'dr. Gadungan, Sp.JP',
        'spesialis': 'Spesialis Jantung & Pembuluh Darah',
        'sip': 'SIP/PALSU/999',
        'role': 'doctor',
        'isActive': true,
      });

      final role = await AuthService.instance.getUserRole();
      expect(role, 'patient');
      expect(role, isNot('doctor'));
    });

    test('15. Dokter resmi dengan data Firestore valid tetap dapat masuk tanpa cache', () async {
      final doctorUser = MockUser(
        uid: 'doc_resmi_terpercaya_101',
        email: 'dr.budi@heartcare.id',
        customClaims: {},
      );
      setLoggedInUser(doctorUser);

      // Firestore valid
      MockFirebaseFirestorePlatform.setDocument(
        'users/doc_resmi_terpercaya_101',
        {
          'nama': 'dr. Budi Santoso, Sp.JP',
          'email': 'dr.budi@heartcare.id',
          'role': 'doctor',
          'sip': 'SIP-9921/2026',
          'isActive': true,
        },
      );

      // Cache lokal sengaja kosong sama sekali
      SharedPreferences.setMockInitialValues({});

      final roleType = await AuthService.instance.getUserRoleType();
      expect(roleType, UserRole.doctor);
    });

    testWidgets(
      '15b. AuthGate merender DoctorDashboardPage untuk dokter resmi dengan cache lokal kosong',
      (WidgetTester tester) async {
        final doctorUser = MockUser(
          uid: 'doc_resmi_terpercaya_101',
          email: 'dr.budi@heartcare.id',
          customClaims: {},
        );
        setLoggedInUser(doctorUser);

        final docData = {
          'nama': 'dr. Budi Santoso, Sp.JP',
          'email': 'dr.budi@heartcare.id',
          'role': 'doctor',
          'sip': 'SIP-9921/2026',
          'isActive': true,
        };
        MockFirebaseFirestorePlatform.setDocument(
          'users/doc_resmi_terpercaya_101',
          docData,
        );
        MockFirebaseFirestorePlatform.setDocument(
          'doctors/doc_resmi_terpercaya_101',
          docData,
        );

        SharedPreferences.setMockInitialValues({});

        await pumpAuthGate(tester);

        expect(find.byType(DoctorDashboardPage), findsOneWidget);
        expect(find.byType(HomePage), findsNothing);
        expect(find.byType(AdminDashboardPage), findsNothing);
      },
    );

    test('16. Dokter lama yang didukung kompatibilitas (Kavalera Valent S.T.) tetap dapat masuk tanpa cache', () async {
      final doctorUser = MockUser(
        uid: 'doc_legacy_valent_st',
        email: 'dr.valent.legacy@heartcare.id',
        displayName: 'dr. Kavalera Valent, S.T., Sp.JP',
        customClaims: {},
      );
      setLoggedInUser(doctorUser);

      // Dokumen legacy di Firestore tanpa field role
      MockFirebaseFirestorePlatform.setDocument('users/doc_legacy_valent_st', {
        'nama': 'dr. Kavalera Valent, S.T., Sp.JP',
        'isActive': true,
      });

      SharedPreferences.setMockInitialValues({});

      final roleType = await AuthService.instance.getUserRoleType();
      expect(roleType, UserRole.doctor);
    });

    testWidgets(
      '17. Firestore gagal diakses TIDAK menyebabkan cache memberikan akses dokter, melainkan UserRole.error',
      (WidgetTester tester) async {
        final doctorUser = MockUser(
          uid: 'doc_offline_victim_500',
          email: 'dr.offline@heartcare.id',
          customClaims: {},
        );
        setLoggedInUser(doctorUser);

        // Cache lokal memiliki data dokter valid
        await DoctorService.instance.cacheDoctor({
          'id': 'doc_offline_victim_500',
          'uid': 'doc_offline_victim_500',
          'nama': 'dr. Offline, Sp.JP',
          'role': 'doctor',
          'sip': 'SIP/OFFLINE/500',
          'isActive': true,
        });

        // Simulasi Firestore mengalami gangguan jaringan / server unavailable
        MockDocumentReferencePlatform.throwOnGet = true;

        // Verifikasi unit: harus menghasilkan UserRole.error, TIDAK jatuh ke cache
        final roleType = await AuthService.instance.getUserRoleType();
        expect(roleType, UserRole.error);
        expect(roleType, isNot(UserRole.doctor));
        expect(roleType, isNot(UserRole.patient));

        // Verifikasi widget: AuthGate menampilkan layar error, bukan dashboard dokter atau pasien
        await pumpAuthGate(tester);

        expect(find.text('Gagal Memverifikasi Akses Akun'), findsOneWidget);
        expect(find.byType(DoctorDashboardPage), findsNothing);
        expect(find.byType(HomePage), findsNothing);
        expect(find.byType(AdminDashboardPage), findsNothing);
      },
    );

    test(
      '18. Custom Claims Admin tetap berfungsi dan tidak terpengaruh cache',
      () async {
        final adminUser = MockUser(
          uid: 'admin_audit_claims_800',
          email: 'admin.audit@heartcare.id',
          customClaims: {'admin': true},
        );
        setLoggedInUser(adminUser);

        // Cache kosong
        SharedPreferences.setMockInitialValues({});

        final roleType = await AuthService.instance.getUserRoleType();
        expect(roleType, UserRole.admin);
      },
    );

    testWidgets(
      '19. Role admin dari Firestore saja tetap DITOLAK tanpa Custom Claims',
      (WidgetTester tester) async {
        final attackerUser = MockUser(
          uid: 'attacker_firestore_only_900',
          email: 'attacker.db@heartcare.id',
          customClaims: {}, // Tidak ada custom claims
        );
        setLoggedInUser(attackerUser);

        // Firestore disuntik role: admin
        MockFirebaseFirestorePlatform.setDocument(
          'users/attacker_firestore_only_900',
          {
            'nama': 'Attacker DB Admin',
            'email': 'attacker.db@heartcare.id',
            'role': 'admin',
          },
        );

        final roleType = await AuthService.instance.getUserRoleType();
        expect(roleType, isNot(UserRole.admin));
        expect(roleType, UserRole.patient);

        await pumpAuthGate(tester);

        expect(find.byType(AdminDashboardPage), findsNothing);
        expect(find.byType(HomePage), findsOneWidget);

        await tester.pump(const Duration(seconds: 6));
      },
    );

    test('20. Dokter dengan dokumen valid di doctors/{uid} tetap dikenali meskipun users/{uid} tidak lengkap', () async {
      final doctorUser = MockUser(
        uid: 'doc_incomplete_users_950',
        email: 'dr.incomplete@heartcare.id',
        customClaims: {},
      );
      setLoggedInUser(doctorUser);

      // Dokumen users/{uid} ada tetapi TIDAK lengkap (tidak memiliki field role maupun SIP)
      MockFirebaseFirestorePlatform.setDocument(
        'users/doc_incomplete_users_950',
        {'nama': 'dr. Pratama', 'email': 'dr.incomplete@heartcare.id'},
      );

      // Dokumen doctors/{uid} lengkap dengan kredensial dokter terverifikasi
      MockFirebaseFirestorePlatform.setDocument(
        'doctors/doc_incomplete_users_950',
        {
          'nama': 'dr. Pratama, Sp.JP',
          'email': 'dr.incomplete@heartcare.id',
          'role': 'doctor',
          'sip': 'SIP-8820/2026',
          'isActive': true,
        },
      );

      final roleType = await AuthService.instance.getUserRoleType();

      // Wajib dikenali sebagai UserRole.doctor melalui fallback pemeriksaan doctors/{uid}
      expect(roleType, UserRole.doctor);
    });

    testWidgets(
      '20b. AuthGate merender DoctorDashboardPage jika profil dokter valid ditemukan di doctors/{uid}',
      (WidgetTester tester) async {
        final doctorUser = MockUser(
          uid: 'doc_incomplete_users_950',
          email: 'dr.incomplete@heartcare.id',
          customClaims: {},
        );
        setLoggedInUser(doctorUser);

        MockFirebaseFirestorePlatform.setDocument(
          'users/doc_incomplete_users_950',
          {'nama': 'dr. Pratama', 'email': 'dr.incomplete@heartcare.id'},
        );

        MockFirebaseFirestorePlatform.setDocument(
          'doctors/doc_incomplete_users_950',
          {
            'nama': 'dr. Pratama, Sp.JP',
            'email': 'dr.incomplete@heartcare.id',
            'role': 'doctor',
            'sip': 'SIP-8820/2026',
            'isActive': true,
          },
        );

        await pumpAuthGate(tester);

        expect(find.byType(DoctorDashboardPage), findsOneWidget);
        expect(find.byType(HomePage), findsNothing);
        expect(find.byType(AdminDashboardPage), findsNothing);
      },
    );

    test('21. Dokter dengan isActive: false di users/{uid} dikategorikan sebagai UserRole.disabled (BUKAN patient)', () async {
      final deactivatedDoctor = MockUser(
        uid: 'doc_deactivated_101',
        email: 'dr.nonaktif@heartcare.id',
        customClaims: {},
      );
      setLoggedInUser(deactivatedDoctor);

      MockFirebaseFirestorePlatform.setDocument('users/doc_deactivated_101', {
        'nama': 'dr. Hendra Nonaktif, Sp.JP',
        'email': 'dr.nonaktif@heartcare.id',
        'role': 'doctor',
        'sip': 'SIP-NONAKTIF-99',
        'isActive': false,
      });

      MockFirebaseFirestorePlatform.setDocument('doctors/doc_deactivated_101', {
        'nama': 'dr. Hendra Nonaktif, Sp.JP',
        'email': 'dr.nonaktif@heartcare.id',
        'role': 'doctor',
        'sip': 'SIP-NONAKTIF-99',
        'isActive': false,
      });

      final roleType = await AuthService.instance.getUserRoleType();

      // Wajib dikategorikan sebagai UserRole.disabled (bukan patient)
      expect(roleType, UserRole.disabled);
    });

    test('21b. Dokter dengan active: false di users/{uid} dikategorikan sebagai UserRole.disabled', () async {
      final deactivatedDoctor = MockUser(
        uid: 'doc_deactivated_102',
        email: 'dr.nonaktif2@heartcare.id',
        customClaims: {},
      );
      setLoggedInUser(deactivatedDoctor);

      MockFirebaseFirestorePlatform.setDocument('users/doc_deactivated_102', {
        'nama': 'dr. Hendra Nonaktif 2, Sp.JP',
        'email': 'dr.nonaktif2@heartcare.id',
        'role': 'doctor',
        'sip': 'SIP-NONAKTIF-992',
        'active': false,
      });

      final roleType = await AuthService.instance.getUserRoleType();

      expect(roleType, UserRole.disabled);
    });

    testWidgets(
      '21c. AuthGate merender AccountDisabledPage untuk dokter nonaktif (menolak DoctorDashboardPage & HomePage)',
      (WidgetTester tester) async {
        final deactivatedDoctor = MockUser(
          uid: 'doc_deactivated_101',
          email: 'dr.nonaktif@heartcare.id',
          customClaims: {},
        );
        setLoggedInUser(deactivatedDoctor);

        MockFirebaseFirestorePlatform.setDocument('users/doc_deactivated_101', {
          'nama': 'dr. Hendra Nonaktif, Sp.JP',
          'email': 'dr.nonaktif@heartcare.id',
          'role': 'doctor',
          'sip': 'SIP-NONAKTIF-99',
          'isActive': false,
        });

        await pumpAuthGate(tester);

        expect(find.byType(AccountDisabledPage), findsOneWidget);
        expect(find.text('Akses Akun Dinonaktifkan'), findsOneWidget);
        expect(find.byType(DoctorDashboardPage), findsNothing);
        expect(find.byType(HomePage), findsNothing);

        // Verifikasi tombol Keluar dari Akun berfungsi
        await tester.tap(find.text('Keluar dari Akun'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(WelcomePage), findsOneWidget);
      },
    );

    test('22. Dokter dengan users/{uid} incomplete dan doctors/{uid} isActive: false dikategorikan sebagai UserRole.disabled', () async {
      final deactivatedDoctor = MockUser(
        uid: 'doc_deactivated_103',
        email: 'dr.nonaktif3@heartcare.id',
        customClaims: {},
      );
      setLoggedInUser(deactivatedDoctor);

      MockFirebaseFirestorePlatform.setDocument('users/doc_deactivated_103', {
        'nama': 'dr. Nonaktif Tiga',
        'email': 'dr.nonaktif3@heartcare.id',
      });

      MockFirebaseFirestorePlatform.setDocument('doctors/doc_deactivated_103', {
        'nama': 'dr. Nonaktif Tiga, Sp.JP',
        'email': 'dr.nonaktif3@heartcare.id',
        'role': 'doctor',
        'sip': 'SIP-NONAKTIF-993',
        'isActive': false,
      });

      final roleType = await AuthService.instance.getUserRoleType();

      expect(roleType, UserRole.disabled);
    });

    testWidgets(
      '22b. AuthGate merender AccountDisabledPage jika dokter dinonaktifkan di doctors/{uid}',
      (WidgetTester tester) async {
        final deactivatedDoctor = MockUser(
          uid: 'doc_deactivated_103',
          email: 'dr.nonaktif3@heartcare.id',
          customClaims: {},
        );
        setLoggedInUser(deactivatedDoctor);

        MockFirebaseFirestorePlatform.setDocument('users/doc_deactivated_103', {
          'nama': 'dr. Nonaktif Tiga',
          'email': 'dr.nonaktif3@heartcare.id',
        });

        MockFirebaseFirestorePlatform.setDocument(
          'doctors/doc_deactivated_103',
          {
            'nama': 'dr. Nonaktif Tiga, Sp.JP',
            'email': 'dr.nonaktif3@heartcare.id',
            'role': 'doctor',
            'sip': 'SIP-NONAKTIF-993',
            'isActive': false,
          },
        );

        await pumpAuthGate(tester);

        expect(find.byType(AccountDisabledPage), findsOneWidget);
        expect(find.byType(DoctorDashboardPage), findsNothing);
        expect(find.byType(HomePage), findsNothing);
      },
    );
  });

  group('TAHAP 2F - Verifikasi Email Akun Admin', () {
    testWidgets(
      '23. Admin belum verifikasi email diarahkan ke AdminEmailVerificationPage',
      (WidgetTester tester) async {
        final unverifiedAdmin = MockUser(
          uid: 'admin_unverified_001',
          email: 'unverified.admin@heartcare.id',
          emailVerified: false,
          customClaims: {'admin': true},
        );
        setLoggedInUser(unverifiedAdmin);

        await pumpAuthGate(tester);

        expect(find.byType(AdminEmailVerificationPage), findsOneWidget);
        expect(find.text('Verifikasi Email Administrator'), findsOneWidget);
        expect(find.text('unverified.admin@heartcare.id'), findsOneWidget);
        expect(find.text('Belum Terverifikasi'), findsOneWidget);
        expect(find.byType(AdminDashboardPage), findsNothing);
      },
    );

    testWidgets(
      '24. Admin sudah verifikasi email langsung diarahkan ke AdminDashboardPage',
      (WidgetTester tester) async {
        final verifiedAdmin = MockUser(
          uid: 'admin_verified_001',
          email: 'verified.admin@heartcare.id',
          emailVerified: true,
          customClaims: {'admin': true},
        );
        setLoggedInUser(verifiedAdmin);

        await pumpAuthGate(tester);

        expect(find.byType(AdminDashboardPage), findsOneWidget);
        expect(find.byType(AdminEmailVerificationPage), findsNothing);
      },
    );

    testWidgets(
      '25. Pengiriman email verifikasi berhasil menampilkan pesan sukses dan mengaktifkan cooldown',
      (WidgetTester tester) async {
        final unverifiedAdmin = MockUser(
          uid: 'admin_unverified_002',
          email: 'admin.send@heartcare.id',
          emailVerified: false,
          customClaims: {'admin': true},
        );
        setLoggedInUser(unverifiedAdmin);

        await pumpAuthGate(tester);

        expect(find.text('Kirim Email Verifikasi'), findsOneWidget);

        await tester.tap(find.text('Kirim Email Verifikasi'));
        await tester.pump();

        expect(unverifiedAdmin.sendVerificationCount, 1);
        expect(
          find.textContaining('Tautan verifikasi berhasil dikirim'),
          findsOneWidget,
        );
        expect(find.textContaining('Kirim Ulang'), findsOneWidget);
      },
    );

    testWidgets(
      '26. Pengiriman email verifikasi gagal menampilkan pesan error yang ramah pengguna',
      (WidgetTester tester) async {
        final unverifiedAdmin = MockUser(
          uid: 'admin_unverified_003',
          email: 'admin.error@heartcare.id',
          emailVerified: false,
          throwOnSendVerification: true,
          customClaims: {'admin': true},
        );
        setLoggedInUser(unverifiedAdmin);

        await pumpAuthGate(tester);

        await tester.tap(find.text('Kirim Email Verifikasi'));
        await tester.pump();

        expect(unverifiedAdmin.sendVerificationCount, 0);
        expect(find.textContaining('Terlalu banyak percobaan'), findsOneWidget);
      },
    );

    testWidgets(
      '27. Status email berubah setelah reload: tombol Saya Sudah Verifikasi memvalidasi dan berpindah ke AdminDashboardPage',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(500, 850);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final unverifiedAdmin = MockUser(
          uid: 'admin_unverified_004',
          email: 'admin.reload@heartcare.id',
          emailVerified: false,
          customClaims: {'admin': true},
        );
        setLoggedInUser(unverifiedAdmin);

        await pumpAuthGate(tester);

        expect(find.byType(AdminEmailVerificationPage), findsOneWidget);

        final verifyButton = find.text('Saya Sudah Verifikasi');

        // Coba klik tombol saat email masih belum terverifikasi di server
        await tester.ensureVisible(verifyButton);
        await tester.tap(verifyButton);
        await tester.pump();

        expect(unverifiedAdmin.reloadCount, 1);
        expect(
          find.textContaining('Email Anda belum terverifikasi di server'),
          findsOneWidget,
        );
        expect(find.byType(AdminDashboardPage), findsNothing);

        // Simulasikan pengguna telah mengklik tautan di email (emailVerified menjadi true)
        unverifiedAdmin.emailVerified = true;

        await tester.ensureVisible(verifyButton);
        await tester.tap(verifyButton);
        await tester.pumpAndSettle();

        expect(unverifiedAdmin.reloadCount, 2);
        expect(find.byType(AdminDashboardPage), findsOneWidget);
        expect(find.byType(AdminEmailVerificationPage), findsNothing);
      },
    );

    testWidgets(
      '28. Pasien dengan emailVerified false tidak terpengaruh dan tetap masuk ke HomePage',
      (WidgetTester tester) async {
        final unverifiedPatient = MockUser(
          uid: 'patient_unverified_001',
          email: 'pasien.baru@heartcare.id',
          emailVerified: false,
          customClaims: {},
        );
        setLoggedInUser(unverifiedPatient);

        MockFirebaseFirestorePlatform.setDocument(
          'users/patient_unverified_001',
          {
            'nama': 'Pasien Unverified',
            'email': 'pasien.baru@heartcare.id',
            'role': 'patient',
          },
        );

        await pumpAuthGate(tester);

        expect(find.byType(HomePage), findsOneWidget);
        expect(find.byType(AdminEmailVerificationPage), findsNothing);
        expect(find.byType(AdminDashboardPage), findsNothing);

        await tester.pump(const Duration(seconds: 6));
      },
    );

    testWidgets(
      '29. Dokter dengan emailVerified false tidak terpengaruh dan tetap masuk ke DoctorDashboardPage',
      (WidgetTester tester) async {
        final unverifiedDoctor = MockUser(
          uid: 'doc_unverified_001',
          email: 'dr.unverified@heartcare.id',
          emailVerified: false,
          displayName: 'dr. Unverified, Sp.JP',
          customClaims: {},
        );
        setLoggedInUser(unverifiedDoctor);

        final doctorData = {
          'id': 'doc_unverified_001',
          'uid': 'doc_unverified_001',
          'nama': 'dr. Unverified, Sp.JP',
          'role': 'doctor',
          'sip': 'SIP-UV-2026',
          'isActive': true,
        };

        MockFirebaseFirestorePlatform.setDocument(
          'users/doc_unverified_001',
          doctorData,
        );
        MockFirebaseFirestorePlatform.setDocument(
          'doctors/doc_unverified_001',
          doctorData,
        );
        await DoctorService.instance.cacheDoctor(doctorData);

        await pumpAuthGate(tester);

        expect(find.byType(DoctorDashboardPage), findsOneWidget);
        expect(find.byType(AdminEmailVerificationPage), findsNothing);
        expect(find.byType(AdminDashboardPage), findsNothing);
      },
    );

    test(
      '30. Admin claim tidak berubah akibat proses verifikasi email',
      () async {
        final adminUser = MockUser(
          uid: 'admin_claims_preserved',
          email: 'admin.preserve@heartcare.id',
          emailVerified: false,
          customClaims: {'admin': true, 'dept': 'cardiology'},
        );
        setLoggedInUser(adminUser);

        // Jalankan pengiriman email & reload
        final sendErr = await AuthService.instance.sendEmailVerification();
        expect(sendErr, isNull);

        final reloadRes = await AuthService.instance.reloadCurrentUser();
        expect(reloadRes, isFalse); // masih false di awal

        // Verifikasi klaim JWT tetap utuh
        final tokenRes = await adminUser.getIdTokenResult();
        expect(tokenRes.claims?['admin'], isTrue);
        expect(tokenRes.claims?['dept'], 'cardiology');

        // Verifikasi role type tetap admin
        expect(await AuthService.instance.getUserRoleType(), UserRole.admin);
      },
    );
  });

  group('TAHAP 3B - Verifikasi Routing Auth, Token Refresh, dan Isolasi Portal Admin', () {
    testWidgets(
      '31. Admin dengan Custom Claim valid masuk ke AdminDashboardPage',
      (tester) async {
        final adminUser = MockUser(
          uid: 'admin_3b_001',
          email: 'admin.3b@heartcare.id',
          customClaims: {'admin': true},
        );
        setLoggedInUser(adminUser);

        await pumpAuthGate(tester);

        expect(find.byType(AdminDashboardPage), findsOneWidget);
        expect(find.byType(HomePage), findsNothing);
        expect(find.byType(DoctorDashboardPage), findsNothing);
      },
    );

    testWidgets(
      '32. Admin dengan token lama (cached tanpa claims) ditangani dengan benar dan membaca claim segar',
      (tester) async {
        // Simulasikan token lokal usang (belum ada claim), namun pada server saat force refresh claim sudah ada
        bool isClaimRefreshed = false;
        final adminWithStaleToken = MockUser(
          uid: 'admin_stale_token_001',
          email: 'admin.stale@heartcare.id',
          claimsProvider: (bool forceRefresh) {
            if (forceRefresh) {
              isClaimRefreshed = true;
            }
            return isClaimRefreshed ? {'admin': true} : <String, dynamic>{};
          },
        );
        setLoggedInUser(adminWithStaleToken);

        final role = await AuthService.instance.getUserRoleType();
        expect(role, UserRole.admin);

        await pumpAuthGate(tester);

        expect(find.byType(AdminDashboardPage), findsOneWidget);
        expect(find.byType(HomePage), findsNothing);
      },
    );

    testWidgets(
      '33. Admin dengan token lama TIDAK PERNAH diarahkan ke HomePage',
      (tester) async {
        final adminStale = MockUser(
          uid: 'admin_stale_never_home',
          email: 'admin.stale2@heartcare.id',
          claimsProvider: (bool forceRefresh) {
            return forceRefresh ? {'admin': true} : <String, dynamic>{};
          },
        );
        setLoggedInUser(adminStale);

        await pumpAuthGate(tester);

        expect(find.byType(HomePage), findsNothing);
        expect(find.byType(AdminDashboardPage), findsOneWidget);
      },
    );

    testWidgets(
      '34. Pasien tetap masuk ke HomePage dan tidak terpengaruh token refresh admin',
      (tester) async {
        final patientUser = MockUser(
          uid: 'patient_3b_001',
          email: 'pasien.3b@heartcare.id',
          customClaims: {},
        );
        setLoggedInUser(patientUser);

        MockFirebaseFirestorePlatform.setDocument('users/patient_3b_001', {
          'nama': 'Pasien Tiga B',
          'email': 'pasien.3b@heartcare.id',
          'role': 'patient',
        });

        await pumpAuthGate(tester);

        expect(find.byType(HomePage), findsOneWidget);
        expect(find.byType(AdminDashboardPage), findsNothing);
        expect(find.byType(DoctorDashboardPage), findsNothing);

        await tester.pump(const Duration(seconds: 6));
      },
    );

    testWidgets('35. Dokter tetap masuk ke DoctorDashboardPage', (
      tester,
    ) async {
      final doctorUser = MockUser(
        uid: 'doc_3b_001',
        email: 'dokter.3b@heartcare.id',
        displayName: 'dr. Dokter 3B, Sp.JP',
        customClaims: {},
      );
      setLoggedInUser(doctorUser);

      final docData = {
        'id': 'doc_3b_001',
        'uid': 'doc_3b_001',
        'nama': 'dr. Dokter 3B, Sp.JP',
        'role': 'doctor',
        'sip': 'SIP-3B-2026',
        'isActive': true,
      };
      MockFirebaseFirestorePlatform.setDocument('users/doc_3b_001', docData);
      MockFirebaseFirestorePlatform.setDocument('doctors/doc_3b_001', docData);

      await pumpAuthGate(tester);

      expect(find.byType(DoctorDashboardPage), findsOneWidget);
      expect(find.byType(AdminDashboardPage), findsNothing);
      expect(find.byType(HomePage), findsNothing);
    });

    test('36. Error pengambilan role akibat kegagalan Firestore/Auth tidak menyebabkan akses pasien secara keliru', () async {
      final brokenUser = MockUser(
        uid: 'user_broken_network',
        email: 'broken@heartcare.id',
        throwOnIdToken: true,
      );
      setLoggedInUser(brokenUser);

      final role = await AuthService.instance.getUserRoleType();
      expect(role, isNot(UserRole.patient));
      expect(role, UserRole.error);
    });

    testWidgets(
      '37. Logout membersihkan sesi dan mengembalikan ke WelcomePage dengan bersih',
      (tester) async {
        final adminUser = MockUser(
          uid: 'admin_logout_clean',
          email: 'admin.logout@heartcare.id',
          customClaims: {'admin': true},
        );
        setLoggedInUser(adminUser);

        await pumpAuthGate(tester);
        expect(find.byType(AdminDashboardPage), findsOneWidget);

        await AuthService.instance.signOut();
        await pumpAuthGate(tester);

        expect(find.byType(WelcomePage), findsOneWidget);
        expect(find.byType(AdminDashboardPage), findsNothing);
        expect(find.byType(HomePage), findsNothing);
      },
    );

    testWidgets(
      '38. Admin tidak mengaktifkan layanan chat/video call pasien maupun dokter',
      (tester) async {
        final adminUser = MockUser(
          uid: 'admin_no_chat_listener',
          email: 'admin.privacy@heartcare.id',
          customClaims: {'admin': true},
        );
        setLoggedInUser(adminUser);

        ChatService.instance.setActiveRole('patient');
        CallService.instance.setActiveRole('patient');
        ChatNotificationService.instance.currentAppRole =
            ChatSenderRole.patient;

        await pumpAuthGate(tester);

        expect(ChatService.instance.activeRole, isEmpty);
        expect(CallService.instance.activeRole, isEmpty);
        expect(ChatNotificationService.instance.currentAppRole, isNull);
      },
    );

    testWidgets(
      '39. Hindari force refresh token berulang pada setiap rebuild widget',
      (tester) async {
        final adminUser = MockUser(
          uid: 'admin_rebuild_no_refresh',
          email: 'admin.rebuild@heartcare.id',
          customClaims: {'admin': true},
        );
        setLoggedInUser(adminUser);

        await pumpAuthGate(tester);
        expect(find.byType(AdminDashboardPage), findsOneWidget);

        final callCountBefore = adminUser.getIdTokenResultCallCount;
        final forceRefreshCountBefore = adminUser.forceRefreshCallCount;

        // Picu rebuild widget AuthGate
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // Token tidak dipanggil ulang atau di-force refresh berulang kali saat rebuild
        expect(adminUser.getIdTokenResultCallCount, callCountBefore);
        expect(adminUser.forceRefreshCallCount, forceRefreshCountBefore);
        expect(adminUser.lastForceRefreshArg, isFalse);
        expect(find.byType(AdminDashboardPage), findsOneWidget);
      },
    );
  });
}
