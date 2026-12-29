part of 'main.dart';

// API option identifiers for the 13 fields in the account avatar.
const _avatarOptions = <String, List<String>>{
  'top': [
    'NoHair',
    'Eyepatch',
    'Hat',
    'Hijab',
    'Turban',
    'WinterHat1',
    'WinterHat2',
    'WinterHat3',
    'WinterHat4',
    'LongHairBigHair',
    'LongHairBob',
    'LongHairBun',
    'LongHairCurly',
    'LongHairCurvy',
    'LongHairDreads',
    'LongHairFrida',
    'LongHairFro',
    'LongHairFroBand',
    'LongHairNotTooLong',
    'LongHairShavedSides',
    'LongHairMiaWallace',
    'LongHairStraight',
    'LongHairStraight2',
    'LongHairStraightStrand',
    'ShortHairDreads01',
    'ShortHairDreads02',
    'ShortHairFrizzle',
    'ShortHairShaggyMullet',
    'ShortHairShortCurly',
    'ShortHairShortFlat',
    'ShortHairShortRound',
    'ShortHairShortWaved',
    'ShortHairSides',
    'ShortHairTheCaesar',
    'ShortHairTheCaesarSidePart',
  ],
  'hatColor': [
    'Black',
    'Blue01',
    'Blue02',
    'Blue03',
    'Gray01',
    'Gray02',
    'Heather',
    'PastelBlue',
    'PastelGreen',
    'PastelOrange',
    'PastelRed',
    'PastelYellow',
    'Pink',
    'Red',
    'White',
  ],
  'topAccessory': [
    'Blank',
    'Kurt',
    'Prescription01',
    'Prescription02',
    'Round',
    'Sunglasses',
    'Wayfarers',
  ],
  'hairColor': [
    'Auburn',
    'Black',
    'Blonde',
    'BlondeGolden',
    'Brown',
    'BrownDark',
    'PastelPink',
    'Platinum',
    'Red',
    'SilverGray',
  ],
  'facialHair': [
    'Blank',
    'BeardMedium',
    'BeardLight',
    'BeardMajestic',
    'MoustacheFancy',
    'MoustacheMagnum',
  ],
  'facialHairColor': [
    'Auburn',
    'Black',
    'Blonde',
    'BlondeGolden',
    'Brown',
    'BrownDark',
    'Platinum',
    'Red',
  ],
  'clothes': [
    'BlazerShirt',
    'BlazerSweater',
    'CollarSweater',
    'GraphicShirt',
    'Hoodie',
    'Overall',
    'ShirtCrewNeck',
    'ShirtScoopNeck',
    'ShirtVNeck',
  ],
  'colorFabric': [
    'Black',
    'Blue01',
    'Blue02',
    'Blue03',
    'Gray01',
    'Gray02',
    'Heather',
    'PastelBlue',
    'PastelGreen',
    'PastelOrange',
    'PastelRed',
    'PastelYellow',
    'Pink',
    'Red',
    'White',
  ],
  'clothesGraphic': [
    'Bat',
    'Cumbia',
    'Deer',
    'Diamond',
    'Hola',
    'Pizza',
    'Resist',
    'Selena',
    'Bear',
    'SkullOutline',
    'Skull',
    'Espie',
    'EScienceLogo',
    'Teeth',
  ],
  'eyes': [
    'Close',
    'Cry',
    'Default',
    'Dizzy',
    'EyeRoll',
    'Happy',
    'Hearts',
    'Side',
    'Squint',
    'Surprised',
    'Wink',
    'WinkWacky',
  ],
  'eyebrows': [
    'Angry',
    'AngryNatural',
    'Default',
    'DefaultNatural',
    'FlatNatural',
    'FrownNatural',
    'RaisedExcited',
    'RaisedExcitedNatural',
    'SadConcerned',
    'SadConcernedNatural',
    'UnibrowNatural',
    'UpDown',
    'UpDownNatural',
  ],
  'mouthTypes': [
    'Concerned',
    'Default',
    'Disbelief',
    'Eating',
    'Grimace',
    'Sad',
    'ScreamOpen',
    'Serious',
    'Smile',
    'Tongue',
    'Twinkle',
    'Vomit',
  ],
  'skinColors': [
    'Tanned',
    'Yellow',
    'Pale',
    'Light',
    'Brown',
    'DarkBrown',
    'Black',
  ],
};

String _avatarLabel(String name) {
  final words = name.replaceAllMapped(
    RegExp(r'([a-z])([A-Z0-9])'),
    (m) => '${m[1]} ${m[2]}',
  );
  return words[0].toUpperCase() + words.substring(1);
}

class AccountAvatar extends StatefulWidget {
  final Cloud api;
  const AccountAvatar(this.api, {super.key});
  @override
  State<AccountAvatar> createState() => _AccountAvatarState();
}

class _AccountAvatarState extends State<AccountAvatar> {
  late final user = widget.api.user;
  late Future<Json> source = read();
  final changes = <String, String>{};
  bool busy = false;
  bool get active => mounted && !widget.api.closed && widget.api.user == user;
  Future<Json> read() async {
    final row = await widget.api.request('avatar/find');
    if (!_avatarOptions.keys.every(
      (k) => row[k] is String && (row[k] as String).isNotEmpty,
    )) {
      throw const FormatException();
    }
    return row;
  }

  Future<void> save(Json before) async {
    setState(() => busy = true);
    try {
      final reviewed = {...changes};
      if (!await confirm(
            context,
            'Update account avatar?',
            [
              user,
              for (final e in reviewed.entries)
                '${_avatarLabel(e.key)} · ${_avatarLabel(e.value)}',
            ].join('\n'),
          ) ||
          !active) {
        return;
      }
      final fresh = await read();
      if (!mounted || !active) return;
      if (!const DeepCollectionEquality().equals(before, fresh)) {
        notice(context, 'Your avatar changed elsewhere. Reload before saving.');
        return;
      }
      await widget.api.request(
        'avatar/update',
        body: {
          for (final key in _avatarOptions.keys)
            key: reviewed[key] ?? fresh[key],
        },
      );
      if (!mounted || !active) return;
      changes.clear();
      source = read();
      notice(context, 'Account avatar updated.');
    } catch (_) {
      if (mounted) {
        notice(context, 'Update not confirmed. Reload before trying again.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(
    future: source,
    builder: (c, s) {
      final current = s.data;
      final reload = _action(
        'Reload avatar',
        Icons.refresh,
        busy
            ? null
            : () async {
                if (changes.isNotEmpty &&
                    !await confirm(
                      context,
                      'Discard changes?',
                      'Reload the current UCloud avatar.',
                    )) {
                  return;
                }
                if (active) {
                  setState(() {
                    changes.clear();
                    source = read();
                  });
                }
              },
      );
      if (s.hasError) return Center(child: reload);
      if (current == null || s.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final values = {...current, ...changes};
      return _settingList([
        SettingsSection('Account avatar', [
          Text(
            'Visible to other UCloud users. Changes apply across workspaces.',
            style: small,
          ),
          Center(
            child: Semantics(
              label: 'Approximate avatar preview',
              child: CustomPaint(
                size: const Size.square(108),
                painter: _AvatarPreview(values),
              ),
            ),
          ),
          Center(
            child: Text(
              'Approximate preview · UCloud renders the final avatar',
              style: small,
            ),
          ),
          for (final entry in _avatarOptions.entries)
            if ((entry.key != 'clothesGraphic' ||
                    values['clothes'] == 'GraphicShirt') &&
                (entry.key != 'topAccessory' || values['top'] != 'Eyepatch'))
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: DropdownButtonFormField<String>(
                  key: ValueKey((entry.key, values[entry.key])),
                  initialValue: values[entry.key],
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: _avatarLabel(entry.key),
                  ),
                  items: [
                    for (final option in <String>{
                      ...entry.value,
                      current[entry.key],
                    })
                      DropdownMenuItem(
                        value: option,
                        child: Text(_avatarLabel(option)),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (value) {
                          if (value == null) return;
                          setState(() {
                            if (value == current[entry.key]) {
                              changes.remove(entry.key);
                            } else {
                              changes[entry.key] = value;
                            }
                          });
                        },
                ),
              ),
          Wrap(
            spacing: 8,
            children: [
              reload,
              FilledButton(
                onPressed: busy || changes.isEmpty ? null : () => save(current),
                child: const Text('Review avatar'),
              ),
            ],
          ),
        ]),
      ]);
    },
  );
}
