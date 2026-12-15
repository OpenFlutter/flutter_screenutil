/*
 * Created by 李卓原 on 2018/9/29.
 * email: zhuoyuan93@gmail.com
 */

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;

import 'dart:math' show min, max;
import 'dart:ui' as ui show FlutterView;

import 'package:flutter/widgets.dart';

import 'screenutil_init.dart' show getSizeApp;

typedef FontSizeResolver = double Function(num fontSize, ScreenUtil instance);

class ScreenUtil {
  static const Size defaultSize = Size(360, 690);
  static ScreenUtil _instance = ScreenUtil._();

  static bool Function() _enableScaleWH = () => true;
  static bool Function() _enableScaleText = () => true;

  /// Máy có bản lề (native báo 1 lần lúc khởi động). Mặc định false.
  static bool isFoldableDevice = false;

  /// Số route đang yêu cầu chế độ wide (full màn, bỏ khung). >0 là bật.
  static final ValueNotifier<int> wideLayoutRequests = ValueNotifier<int>(0);

  static bool get wideLayoutRequested => wideLayoutRequests.value > 0;

  static void requestWideLayout() => wideLayoutRequests.value++;

  static void releaseWideLayout() {
    if (wideLayoutRequests.value > 0) wideLayoutRequests.value--;
  }

  /// App đang tự xoay nội dung 90° (RotatedBox) vì hệ thống không cho xoay ngang
  /// (vd Android 16 trên màn ≥600dp bỏ qua khóa hướng). Khi bật và màn đang dọc,
  /// bố cục được tính như màn NGANG (đảo W/H) để bảng giá ngang dùng cạnh dài làm chiều ngang.
  static final ValueNotifier<bool> rotatedLayout = ValueNotifier<bool>(false);

  /// Nếu khác null: `.w`, `.h`, `.sp`, `.r` đều nhân với giá trị này.
  double? _scaleOverride;

  static final List<VoidCallback> _scaleListeners = [];
  static bool _hasConfigured = false;
  static List<double>? _lastScaleKey;

  /// Đăng ký callback chạy khi hệ số scale đổi, chạy trong [configure] TRƯỚC khi rebuild cây.
  /// Lần configure đầu tiên luôn chạy. Nếu đã configure rồi, callback được gọi ngay một lần.
  /// Thứ tự gọi = thứ tự đăng ký.
  ///
  /// Listener chạy TRONG `build` của ScreenUtilInit: chỉ được gán giá trị (vd cập nhật cache scale),
  /// KHÔNG được setState / markNeedsBuild / đổi ValueNotifier. Lỗi trong listener được báo qua
  /// [FlutterError.reportError] và không chặn các listener còn lại.
  static void addScaleListener(VoidCallback listener) {
    _scaleListeners.add(listener);
    if (_hasConfigured) listener();
  }

  static void removeScaleListener(VoidCallback listener) => _scaleListeners.remove(listener);

  /// UI设计中手机尺寸 , dp
  /// Size of the phone in UI Design , dp
  late Size _uiSize;

  ///屏幕方向
  late Orientation _orientation;

  late bool _minTextAdapt;
  late MediaQueryData _data;
  late bool _splitScreenMode;
  FontSizeResolver? fontSizeResolver;

  ScreenUtil._();

  factory ScreenUtil() => _instance;

  /// Enable scale
  ///
  /// if the enableWH return false, the width and the height scale ratio will be 1
  /// if the enableText return false, the text scale ratio will be 1
  ///
  static void enableScale({bool Function()? enableWH, bool Function()? enableText}) {
    _enableScaleWH = enableWH ?? () => true;
    _enableScaleText = enableText ?? () => true;
  }

  /// Manually wait for window size to be initialized
  ///
  /// `Recommended` to use before you need access window size
  /// or in custom splash/bootstrap screen [FutureBuilder]
  ///
  /// example:
  /// ```dart
  /// ...
  /// ScreenUtil.init(context, ...);
  /// ...
  ///   FutureBuilder(
  ///     future: Future.wait([..., ensureScreenSize(), ...]),
  ///     builder: (context, snapshot) {
  ///       if (snapshot.hasData) return const HomeScreen();
  ///       return Material(
  ///         child: LayoutBuilder(
  ///           ...
  ///         ),
  ///       );
  ///     },
  ///   )
  /// ```
  static Future<void> ensureScreenSize([
    ui.FlutterView? window,
    Duration duration = const Duration(milliseconds: 10),
  ]) async {
    final binding = WidgetsFlutterBinding.ensureInitialized();
    binding.deferFirstFrame();

    await Future.doWhile(() {
      if (window == null) {
        window = binding.platformDispatcher.implicitView;
      }

      if (window == null || window!.physicalSize.isEmpty) {
        return Future.delayed(duration, () => true);
      }

      return false;
    });

    binding.allowFirstFrame();
  }

  Set<Element>? _elementsToRebuild;

  /// ### Experimental
  /// Register current page and all its descendants to rebuild.
  /// Helpful when building for web and desktop
  static void registerToBuild(
    BuildContext context, [
    bool withDescendants = false,
  ]) {
    (_instance._elementsToRebuild ??= {}).add(context as Element);

    if (withDescendants) {
      context.visitChildren((element) {
        registerToBuild(element, true);
      });
    }
  }

  static void configure({
    MediaQueryData? data,
    Size? designSize,
    bool? splitScreenMode,
    bool? minTextAdapt,
    FontSizeResolver? fontSizeResolver,
    double? scaleOverride,
  }) {
    try {
      if (data != null)
        _instance._data = data;
      else
        data = _instance._data;

      if (designSize != null)
        _instance._uiSize = designSize;
      else
        designSize = _instance._uiSize;
    } catch (_) {
      throw Exception(
          'You must either use ScreenUtil.init or ScreenUtilInit first');
    }

    final MediaQueryData? deviceData = data.nonEmptySizeOrNull();
    final Size deviceSize = deviceData?.size ?? designSize;

    final orientation = deviceData?.orientation ??
        (deviceSize.width > deviceSize.height
            ? Orientation.landscape
            : Orientation.portrait);

    _instance
      ..fontSizeResolver = fontSizeResolver ?? _instance.fontSizeResolver
      .._minTextAdapt = minTextAdapt ?? _instance._minTextAdapt
      .._splitScreenMode = splitScreenMode ?? _instance._splitScreenMode
      .._orientation = orientation
      .._scaleOverride = scaleOverride;

    _notifyScaleListenersIfChanged();

    _instance._elementsToRebuild?.forEach((el) => el.markNeedsBuild());
  }

  static void _notifyScaleListenersIfChanged() {
    final key = [_instance.scaleWidth, _instance.scaleHeight, _instance.scaleText];
    final last = _lastScaleKey;
    final changed = !_hasConfigured || last == null || last[0] != key[0] || last[1] != key[1] || last[2] != key[2];
    _hasConfigured = true;
    _lastScaleKey = key;
    if (changed) {
      for (final l in List<VoidCallback>.of(_scaleListeners)) {
        try {
          l();
        } catch (e, st) {
          FlutterError.reportError(FlutterErrorDetails(exception: e, stack: st, library: 'flutter_screenutil'));
        }
      }
    }
  }

  /// Initializing the library.
  static void init(
    BuildContext context, {
    Size designSize = defaultSize,
    bool splitScreenMode = false,
    bool minTextAdapt = false,
    FontSizeResolver? fontSizeResolver,
  }) {
    final view = View.maybeOf(context);
    final layout = view != null ? getSizeApp(context) : null;
    return configure(
      data: view != null ? MediaQueryData.fromView(view).copyWith(size: layout!.sizeApp) : null,
      scaleOverride: layout?.scaleOverride,
      designSize: designSize,
      splitScreenMode: splitScreenMode,
      minTextAdapt: minTextAdapt,
      fontSizeResolver: fontSizeResolver,
    );
  }

  static Future<void> ensureScreenSizeAndInit(
    BuildContext context, {
    Size designSize = defaultSize,
    bool splitScreenMode = false,
    bool minTextAdapt = false,
    FontSizeResolver? fontSizeResolver,
  }) {
    return ScreenUtil.ensureScreenSize().then((_) {
      return init(
        context,
        designSize: designSize,
        minTextAdapt: minTextAdapt,
        splitScreenMode: splitScreenMode,
        fontSizeResolver: fontSizeResolver,
      );
    });
  }

  ///获取屏幕方向
  ///Get screen orientation
  Orientation get orientation => _orientation;

  /// 每个逻辑像素的字体像素数，字体的缩放比例
  /// The number of font pixels for each logical pixel.
  double get textScaleFactor => _data.textScaleFactor;

  /// 设备的像素密度
  /// The size of the media in logical pixels (e.g, the size of the screen).
  double? get pixelRatio => _data.devicePixelRatio;

  /// 当前设备宽度 dp
  /// The horizontal extent of this size.
  double get screenWidth => _data.size.width;

  ///当前设备高度 dp
  ///The vertical extent of this size. dp
  double get screenHeight => _data.size.height;

  /// 状态栏高度 dp 刘海屏会更高
  /// The offset from the top, in dp
  double get statusBarHeight => _data.padding.top;

  /// 底部安全区距离 dp
  /// The offset from the bottom, in dp
  double get bottomBarHeight => _data.padding.bottom;

  /// 实际尺寸与UI设计的比例
  /// The ratio of actual width to UI design
  double get scaleWidth => !_enableScaleWH() ? 1 : (_scaleOverride ?? screenWidth / _uiSize.width);

  /// The ratio of actual height to UI design
  double get scaleHeight =>
      !_enableScaleWH() ? 1 : (_scaleOverride ?? (_splitScreenMode ? max(screenHeight, 700) : screenHeight) /
      _uiSize.height);

  double get scaleText =>
      !_enableScaleText() ? 1 : (_scaleOverride ?? (_minTextAdapt ? min(scaleWidth, scaleHeight) : scaleWidth));

  /// 根据UI设计的设备宽度适配
  /// 高度也可以根据这个来做适配可以保证不变形,比如你想要一个正方形的时候.
  /// Adapted to the device width of the UI Design.
  /// Height can also be adapted according to this to ensure no deformation ,
  /// if you want a square
  double setWidth(num width) => width * scaleWidth;

  /// 根据UI设计的设备高度适配
  /// 当发现UI设计中的一屏显示的与当前样式效果不符合时,
  /// 或者形状有差异时,建议使用此方法实现高度适配.
  /// 高度适配主要针对想根据UI设计的一屏展示一样的效果
  /// Highly adaptable to the device according to UI Design
  /// It is recommended to use this method to achieve a high degree of adaptation
  /// when it is found that one screen in the UI design
  /// does not match the current style effect, or if there is a difference in shape.
  double setHeight(num height) => height * scaleHeight;

  ///根据宽度或高度中的较小值进行适配
  ///Adapt according to the smaller of width or height
  double radius(num r) => r * min(scaleWidth, scaleHeight);

  /// Adapt according to the both width and height
  double diagonal(num d) => d * scaleHeight * scaleWidth;

  /// Adapt according to the maximum value of scale width and scale height
  double diameter(num d) => d * max(scaleWidth, scaleHeight);

  ///字体大小适配方法
  ///- [fontSize] UI设计上字体的大小,单位dp.
  ///Font size adaptation method
  ///- [fontSize] The size of the font on the UI design, in dp.
  double setSp(num fontSize) =>
      fontSizeResolver?.call(fontSize, _instance) ?? fontSize * scaleText;

  DeviceType deviceType(BuildContext context) {
    var deviceType = DeviceType.web;
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    final orientation = MediaQuery.of(context).orientation;

    if (kIsWeb) {
      deviceType = DeviceType.web;
    } else {
      bool isMobile = defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android;
      bool isTablet =
          (orientation == Orientation.portrait && screenWidth >= 600) ||
              (orientation == Orientation.landscape && screenHeight >= 600);

      if (isMobile) {
        deviceType = isTablet ? DeviceType.tablet : DeviceType.mobile;
      } else {
        switch (defaultTargetPlatform) {
          case TargetPlatform.linux:
            deviceType = DeviceType.linux;
            break;
          case TargetPlatform.macOS:
            deviceType = DeviceType.mac;
            break;
          case TargetPlatform.windows:
            deviceType = DeviceType.windows;
            break;
          case TargetPlatform.fuchsia:
            deviceType = DeviceType.fuchsia;
            break;
          default:
            break;
        }
      }
    }

    return deviceType;
  }

  SizedBox setVerticalSpacing(num height) =>
      SizedBox(height: setHeight(height));

  SizedBox setVerticalSpacingFromWidth(num height) =>
      SizedBox(height: setWidth(height));

  SizedBox setHorizontalSpacing(num width) => SizedBox(width: setWidth(width));

  SizedBox setHorizontalSpacingRadius(num width) =>
      SizedBox(width: radius(width));

  SizedBox setVerticalSpacingRadius(num height) =>
      SizedBox(height: radius(height));

  SizedBox setHorizontalSpacingDiameter(num width) =>
      SizedBox(width: diameter(width));

  SizedBox setVerticalSpacingDiameter(num height) =>
      SizedBox(height: diameter(height));

  SizedBox setHorizontalSpacingDiagonal(num width) =>
      SizedBox(width: diagonal(width));

  SizedBox setVerticalSpacingDiagonal(num height) =>
      SizedBox(height: diagonal(height));
}

extension on MediaQueryData? {
  MediaQueryData? nonEmptySizeOrNull() {
    if (this?.size.isEmpty ?? true)
      return null;
    else
      return this;
  }
}

enum DeviceType { mobile, tablet, web, mac, windows, linux, fuchsia }
