import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'package:mobile/main.dart' as app;
import 'package:mobile/auth_service.dart';
import 'package:mobile/user_data.dart';

class MockAuthService extends Mock implements AuthService {}
class MockUserCredential extends Mock implements UserCredential {}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Full Mocked Authentication Flow: Login to Dashboard', (WidgetTester tester) async {
    // 1. Launch the app FIRST so Firebase boots up successfully.
    // This entirely prevents the "No Firebase App" crash on startup.
    app.main();
    await tester.pumpAndSettle();

    // 2. NOW set up the mocks (because Firebase is initialized and ready)
    final mockAuthService = MockAuthService();
    authService.value = mockAuthService;

    when(() => mockAuthService.signIn(
          email: any(named: 'email'),
          password: any(named: 'password'),
        )).thenAnswer((_) async => MockUserCredential());

    when(() => mockAuthService.getUserData()).thenAnswer(
      (_) async => UserData(
        uid: 'test_uid_123',
        email: 'student@okstate.edu',
        role: 'student',
        status: 'active',
        admin: false, // Corrected to match user_data.dart constructor
      ),
    );

    // Verify Landing Screen loads
    expect(find.text("Welcome to PlateShare"), findsOneWidget);

    // Navigate to Log In screen
    final loginButton = find.widgetWithText(ElevatedButton, 'Log In');
    await tester.tap(loginButton);
    await tester.pumpAndSettle();

    // Test client-side email validation constraint
    final emailField = find.widgetWithText(TextFormField, 'Email');
    await tester.enterText(emailField, 'student@gmail.com');
    await tester.pump();

    final passwordField = find.widgetWithText(TextFormField, 'Password');
    await tester.enterText(passwordField, 'securepassword123');
    await tester.pump();

    final submitButton = find.widgetWithText(ElevatedButton, 'Log In');
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    // Verify form validation blocks the submission and shows the error
    expect(find.text('Email must end with @okstate.edu'), findsOneWidget);

    // Enter valid credentials
    await tester.enterText(emailField, 'student@okstate.edu');
    await tester.pump();

    // Submit form with valid credentials
    await tester.tap(submitButton);

    // 3. Use targeted pumping instead of pumpAndSettle!
    // The dashboard opens a live Firestore Stream. pumpAndSettle() will hang
    // infinitely waiting for the stream to end, causing a test timeout failure.
    for (int i = 0; i < 5; i++) {
      await tester.pump(const Duration(seconds: 1));
    }

    // Verify successful navigation to MainDashboard
    expect(find.text('Food List View'), findsOneWidget);
    
    verify(() => mockAuthService.signIn(
      email: 'student@okstate.edu', 
      password: 'securepassword123'
    )).called(1);
  });
}

/* 
ensure an emulator is running, and execute:
`flutter test integration_test/auth_flow_test.dart`
*/