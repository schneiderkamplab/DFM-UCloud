part of 'main.dart';

// Keep the app palette and Flutter controls on the same appearance.
final _appearance = ValueNotifier(ThemeMode.system);
const _appearanceKey = 'appearance.mode';
const _accents = <String, (Color, Color)>{
  'Ocean': (Color(0xff1762c6), Color(0xff93c4ff)),
  'Pine': (Color(0xff006857), Color(0xff7be5c2)),
  'Violet': (Color(0xff6643b1), Color(0xffc7b2ff)),
  'Berry': (Color(0xff9f265f), Color(0xffffaccb)),
  'Slate': (Color(0xff445775), Color(0xffa4c9f3)),
};
final _accent = ValueNotifier('Ocean');
final _decimal = ValueNotifier('.');
final _displaySettings = Listenable.merge([_appearance, _accent, _decimal]);
Future<void> _displayChoice(
  BuildContext context,
  String key,
  ValueNotifier<String> choice,
  String value,
) async {
  choice.value = value;
  if (key == 'decimal') Allocation.decimal = value;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (choice.value != value ||
        await prefs.setString('appearance.$key', value)) {
      return;
    }
  } catch (_) {}
  if (context.mounted) {
    notice(context, 'This change applies to the current session only.');
  }
}

const _choices = {
  ThemeMode.system: ('Automatic', Icons.brightness_auto_outlined),
  ThemeMode.light: ('Always light', Icons.light_mode_outlined),
  ThemeMode.dark: ('Always dark', Icons.dark_mode_outlined),
};

Future<void> _restoreAppearance() async {
  try {
    final preferences = await SharedPreferences.getInstance();
    final selected = preferences.getString('appearance.accent');
    _accent.value = _accents.containsKey(selected) ? selected! : 'Ocean';
    _decimal.value = Allocation.decimal =
        preferences.getString('appearance.decimal') == ',' ? ',' : '.';
    final name = preferences.getString(_appearanceKey);
    _appearance.value =
        ThemeMode.values.where((m) => m.name == name).firstOrNull ??
        ThemeMode.system;
  } catch (_) {
    _appearance.value = ThemeMode.system;
  }
}

class _AppearancePicker extends StatelessWidget {
  final bool compact;
  const _AppearancePicker({this.compact = false});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: _appearance,
    builder: (context, current, _) => PopupMenuButton<ThemeMode>(
      tooltip: 'Appearance',
      initialValue: current,
      icon: compact ? Icon(_choices[current]!.$2) : null,
      itemBuilder: (_) => [
        for (final entry in _choices.entries)
          PopupMenuItem(
            value: entry.key,
            child: Row(
              children: [
                Icon(entry.value.$2, size: 19),
                const SizedBox(width: 10),
                Expanded(child: Text(entry.value.$1)),
                if (current == entry.key)
                  Icon(Icons.check, color: blue, size: 18),
              ],
            ),
          ),
      ],
      onSelected: (mode) => _changeAppearance(context, mode),
      child: compact
          ? null
          : ListTile(
              leading: Icon(_choices[current]!.$2),
              title: const Text('Appearance'),
              subtitle: Text(_choices[current]!.$1),
              trailing: const Icon(Icons.expand_more),
            ),
    ),
  );
}

Brightness _brightness(Brightness system) => switch (_appearance.value) {
  ThemeMode.system => system,
  ThemeMode.light => Brightness.light,
  ThemeMode.dark => Brightness.dark,
};

bool get darkAppearance =>
    _brightness(
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
    ) ==
    Brightness.dark;
Color get ink =>
    darkAppearance ? const Color(0xfff0f4fc) : const Color(0xff1a273b);
Color get navy =>
    darkAppearance ? const Color(0xffe2efff) : const Color(0xff122841);
Color get muted =>
    darkAppearance ? const Color(0xffbecbe1) : const Color(0xff53667d);
Color get blue =>
    darkAppearance ? _accents[_accent.value]!.$2 : _accents[_accent.value]!.$1;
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

Future<void> _changeAppearance(BuildContext context, ThemeMode mode) async {
  _appearance.value = mode;
  try {
    if (await (await SharedPreferences.getInstance()).setString(
      _appearanceKey,
      mode.name,
    )) {
      return;
    }
  } catch (_) {}
  if (context.mounted) {
    notice(context, 'Appearance changed for this session only.');
  }
}
