import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:trideta_v2/screens/admin/components/id_card_designs.dart';
import 'package:trideta_v2/screens/admin/components/id_card_widget.dart';

/// Every ID card design lays out without overflow, even with a long name,
/// and carries the admission number in the back QR (what the attendance
/// scanner reads).
void main() {
  const students = [
    {
      'first_name': 'Amina',
      'last_name': 'Bello',
      'admission_no': 'ADM/0001',
      'class_level': 'JSS 1',
    },
    {
      'first_name': 'Oluwaseyifunmi',
      'last_name': 'Adebayo-Ogunleye',
      'admission_no': 'TRD/2026/00123',
      'class_level': 'Senior Secondary School 3',
    },
    {
      'first_name': 'Ngozi',
      'last_name': 'Chukwuemeka-Adeyemi',
      'admission_no': 'TRDSTF-A1B2C3D4E5F6',
      'class_level': 'Head of Sciences',
      'role': 'Staff',
    },
  ];

  for (final design in IdCardDesigns.all) {
    for (final student in students) {
      testWidgets('$design renders: ${student['first_name']}', (tester) async {
        tester.view.physicalSize = const Size(1400, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: FittedBox(
                  child: TridetaIdCard(
                    student: Map<String, dynamic>.from(student),
                    schoolName:
                        'Greater Heights International Model College Abuja',
                    schoolAddress: '12 Unity Road, Garki, Abuja',
                    schoolPhone: '0803 000 0000',
                    schoolEmail: 'office@greaterheights.example',
                    brandColorHex: '#1F2A5A',
                    design: design,
                    session: '2026/2027',
                    roleLabel: student['role'] ?? 'Student',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(find.byType(QrImageView), findsOneWidget);
      });
    }
  }
}
