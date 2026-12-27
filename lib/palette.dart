part of 'main.dart';

// The app follows system appearance, including controls outside a route.
bool get darkAppearance =>
    WidgetsBinding.instance.platformDispatcher.platformBrightness ==
    Brightness.dark;
Color get ink =>
    darkAppearance ? const Color(0xfff0f4fc) : const Color(0xff1a273b);
Color get navy =>
    darkAppearance ? const Color(0xffe2efff) : const Color(0xff122841);
Color get muted =>
    darkAppearance ? const Color(0xffbecbe1) : const Color(0xff53667d);
Color get blue =>
    darkAppearance ? const Color(0xff93c4ff) : const Color(0xff1762c6);
Color get amber =>
    darkAppearance ? const Color(0xffffca83) : const Color(0xff995300);
Color get sea =>
    darkAppearance ? const Color(0xff6fe3c7) : const Color(0xff007666);
Color get danger =>
    darkAppearance ? const Color(0xffffaaaa) : const Color(0xffae342e);
Color get mist =>
    darkAppearance ? const Color(0xff0d1320) : const Color(0xfff6f7fa);
Color get line =>
    darkAppearance ? const Color(0xff40506a) : const Color(0xffdfe5ec);
Color get surfaceCard =>
    darkAppearance ? const Color(0xff192232) : const Color(0xffffffff);
Color get groupTint =>
    darkAppearance ? const Color(0xff222f43) : const Color(0xffebeff5);
Color get selectionTint =>
    darkAppearance ? const Color(0xff213c5c) : const Color(0xffe6f0ff);
Color get warningTint =>
    darkAppearance ? const Color(0xff4c321e) : const Color(0xfffff1dc);
Color get successTint =>
    darkAppearance ? const Color(0xff153c37) : const Color(0xffe1f6ef);
Color get chartPurple =>
    darkAppearance ? const Color(0xffccadff) : const Color(0xff724ab1);
TextStyle get small => TextStyle(fontSize: 12, color: muted);
TextStyle get strong =>
    TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: ink);
