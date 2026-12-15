import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';

import 'home.test.dart';

void main() {
  const smallerDeviceSize = Size(300, 600);
  const smallerDeviceData = MediaQueryData(size: smallerDeviceSize);

  const biggerDeviceSize = Size(500, 900);
  const biggerDeviceData = MediaQueryData(size: biggerDeviceSize);

  const uiSize = Size(470, 740);

  group('[Test calculations]', () {
    test('Test smaller size', () {
      ScreenUtil.configure(
        data: smallerDeviceData,
        designSize: uiSize,
        minTextAdapt: true,
        splitScreenMode: false,
      );

      expect(1.w, smallerDeviceSize.width / uiSize.width);
      expect(1.w < 1, true);
      expect(1.h, smallerDeviceSize.height / uiSize.height);
      expect(1.h < 1, true);
    });

    test('Test bigger size', () {
      ScreenUtil.configure(
        data: biggerDeviceData,
        designSize: uiSize,
        minTextAdapt: true,
        splitScreenMode: false,
      );

      expect(1.w, biggerDeviceSize.width / uiSize.width);
      expect(1.w > 1, true);
      expect(1.h, biggerDeviceSize.height / uiSize.height);
      expect(1.h > 1, true);
    });
  });

  group('[Test overflow]', () {
    // Fork: điện thoại dọc / màn lớn scale đều theo rate cố định 375x812 của app,
    // nên kiểm tra overflow với designSize 375x812.
    const uiSize = Size(375, 812);
    // Mặc định surface test là 800x600 (landscape >= 600) → rơi vào khung tablet ngang của fork,
    // nên dùng kích thước điện thoại để kiểm tra logic scale cũ.
    void usePhoneSurface(WidgetTester tester) {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('Test overflow width', (tester) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(ScreenUtilInit(
        designSize: uiSize,
        child: MaterialApp(home: WidgetTest(width: () => uiSize.width.w)),
      ));

      // Wait until all widget rendered
      await tester.pumpAndSettle();

      // a Text widget must be present
      expect(find.text('Test'), findsOneWidget);
    });

    testWidgets('Test overflow height', (tester) async {
      usePhoneSurface(tester);
      await tester.pumpWidget(ScreenUtilInit(
        designSize: uiSize,
        child: MaterialApp(home: WidgetTest(height: () => uiSize.height.h)),
      ));

      // Wait until all widget rendered
      await tester.pumpAndSettle();

      // a Text widget must be present
      expect(find.text('Test'), findsOneWidget);
    });
  });

  testWidgets('[Rebuilding]', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final textFieldKey = UniqueKey();
    final buildCountNotifier = ValueNotifier(0);
    final focusNode = FocusNode();

    Finder textField() => find.byKey(textFieldKey);

    await tester.pumpWidget(ScreenUtilInit(
      designSize: uiSize,
      rebuildFactor: RebuildFactors.always,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              buildCountNotifier.value += 1;

              assert((uiSize.width.w - MediaQuery.of(context).size.width).abs() < 1e-6);

              return SizedBox(
                width: 1.sw,
                child: Column(
                  children: [
                    ValueListenableBuilder<int>(
                      valueListenable: buildCountNotifier,
                      builder: (_, count, __) => Text('Built count: $count'),
                    ),
                    TextField(
                      key: textFieldKey,
                      focusNode: focusNode,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    ));

    await tester.pumpAndSettle();
    expect(buildCountNotifier.value, 1);

    expect(textField(), findsOneWidget);
    expect(focusNode.hasFocus, false);

    await tester.tap(textField()).then((_) => tester.pumpAndSettle());
    expect(textField(), findsOneWidget);
    expect(focusNode.hasFocus, true);
    expect(buildCountNotifier.value, 1);

    // Simulate keyboard
    tester.view.viewInsets = FakeViewPadding(bottom: 20);

    await tester.pumpAndSettle();
    expect(focusNode.hasFocus, true);
    expect(buildCountNotifier.value, 1);
  });

  testWidgets('man ngang thap 1005x600: screenHeight khong vuot chieu cao man', (tester) async {
    tester.view.physicalSize = const Size(1005, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(375, 812),
      builder: (context, _) => const MaterialApp(home: SizedBox()),
    ));
    await tester.pumpAndSettle();

    expect(ScreenUtil().screenHeight <= 600 + 1e-6, isTrue);
  });
}
