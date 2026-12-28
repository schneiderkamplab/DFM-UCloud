import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

import 'apple_transport.dart';
import 'cloud.dart';

// Pin each preset to the exact single-file GGUF tested with the embedded engine.
enum ModelPreset {
  gemma(
    'Gemma 4 E2B',
    'Recommended',
    ModelFile(
      'unsloth/gemma-4-E2B-it-GGUF',
      'gemma-4-E2B-it-Q4_K_M.gguf',
      '0314792d7f1f7e229411f620751375812bb9faf2',
      '740185b21d22ceb83a11c3aa62ad5842ef32c70f6096d756bbee85a1e4ec34b8',
      3106738272,
    ),
  ),
  liquid(
    'LFM2.5 1.2B Thinking',
    'Lightweight',
    ModelFile(
      'LiquidAI/LFM2.5-1.2B-Thinking-GGUF',
      'LFM2.5-1.2B-Thinking-Q4_K_M.gguf',
      'b71945805f7d4d87dabd73e26098d44bcad6c35f',
      '4a1e1824f71091f368137b6966094461019f6af3a5aadd96033bee59fc9eaeea',
      730899072,
    ),
  ),
  qwen(
    'Qwen 3.5 0.8B',
    'Smallest',
    ModelFile(
      'unsloth/Qwen3.5-0.8B-GGUF',
      'Qwen3.5-0.8B-Q4_K_M.gguf',
      '6ab461498e2023f6e3c1baea90a8f0fe38ab64d0',
      'bd258782e35f7f458f8aced1adc053e6e92e89bc735ba3be89d38a06121dc517',
      532517120,
    ),
  ),
  custom('Custom Hugging Face ID', '', null);

  const ModelPreset(this.title, this.description, this.file);
  final String title, description;
  final ModelFile? file;
  static ModelPreset forFile(ModelFile f) =>
      values.where((v) => v.file?.digest == f.digest).firstOrNull ?? custom;
}

final defaultFile = ModelPreset.gemma.file!;

class ModelFile {
  final String repo, name, revision, digest;
  final int size;
  const ModelFile(this.repo, this.name, this.revision, this.digest, this.size);
  String get sizeLabel => size >= 1000000000
      ? '${(size / 1000000000).toStringAsFixed(2)} GB'
      : '${(size / 1000000).ceil()} MB';
  String get label => '$name · $sizeLabel';
  Uri get url => Uri.https('huggingface.co', '/$repo/resolve/$revision/$name');
  Json get json => {
    'repo': repo,
    'name': name,
    'revision': revision,
    'digest': digest,
    'size': size,
  };
  static bool validRepo(String id) =>
      RegExp(r'^[a-zA-Z0-9_][\w.-]{0,95}/[a-zA-Z0-9_][\w.-]{0,95}$')
          .hasMatch(id) &&
      !id.contains('..');
  bool get valid =>
      validRepo(repo) &&
      RegExp(r'^[0-9a-f]{40}$').hasMatch(revision) &&
      RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) &&
      size > 4 &&
      RegExp(
        r'^[\w.-]+(/[\w.-]+)*\.gguf$',
        caseSensitive: false,
      ).hasMatch(name) &&
      !name.contains('..') &&
      !name.toLowerCase().contains('mmproj') &&
      !RegExp(r'-\d+-of-\d+\.gguf$', caseSensitive: false).hasMatch(name);
  static List<ModelFile> parse(String repo, Json data) {
    final result = <ModelFile>[];
    for (final f in data['siblings'] as List) {
      final item = ModelFile(
        repo,
        f['rfilename'],
        data['sha'],
        f['lfs']?['sha256'] ?? '',
        f['size'] ?? 0,
      );
      if (item.valid) result.add(item);
    }
    result.sort((a, b) => a.size.compareTo(b.size));
    if (result.isEmpty) {
      throw Problem('No single-file GGUF found. Try a public GGUF repository.');
    }
    return result;
  }

  static Future<List<ModelFile>> lookup(String repo) async {
    if (!validRepo(repo)) {
      throw Problem('Enter a Hugging Face ID like owner/model-GGUF.');
    }
    final client = RequestClient(model: true);
    try {
      final (status, body) = await client
          .request(
            Uri.https('huggingface.co', '/api/models/$repo', {'blobs': 'true'}),
            {},
            null,
          )
          .timeout(const Duration(seconds: 30));
      if (status != 200) {
        throw Problem(
          'Cannot read this public Hugging Face repository (HTTP $status).',
        );
      }
      return parse(repo, jsonDecode(body));
    } finally {
      client.close();
    }
  }

  static Future<Directory> directory() async =>
      Directory('${(await getApplicationSupportDirectory()).path}/gguf')
          .create(recursive: true);
  static Future<File> file(String digest) async {
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
      throw Problem('Invalid model identifier.');
    }
    return File('${(await directory()).path}/$digest.gguf');
  }

  static Future<List<ModelFile>> installed() async {
    final files = <ModelFile>[];
    await for (final f in (await directory()).list(followLinks: false)) {
      if (f is! File || !f.path.endsWith('.gguf.json')) continue;
      try {
        final v = jsonDecode(await f.readAsString());
        final item = ModelFile(
          v['repo'],
          v['name'],
          v['revision'],
          v['digest'],
          v['size'],
        );
        if (item.valid &&
            await (await file(item.digest)).length() == item.size) {
          files.add(item);
        }
      } catch (_) {
        continue;
      }
    }
    return files;
  }

  Future<void> remove() async {
    final dest = await file(digest);
    await dest.delete();
    await File('${dest.path}.json').delete();
  }

  Future<void> verify(File tmp) async {
    if (await tmp.length() != size ||
        ascii.decode(await tmp.openRead(0, 4).first, allowInvalid: true) !=
            'GGUF' ||
        await Isolate.run(
              () async => (await sha256.bind(tmp.openRead()).first).toString(),
            ) !=
            digest) {
      throw Problem('GGUF verification failed. Download discarded.');
    }
  }
}

class ModelDownload {
  HttpClient? _http;
  AppleCall? _native;
  bool _cancelled = false;
  void cancel() {
    _cancelled = true;
    _http?.close(force: true);
    _native?.close();
  }

  void check() {
    if (_cancelled) throw Problem('Download cancelled.');
  }

  Future<void> install(ModelFile model, void Function(double) progress) async {
    if (!model.valid) throw Problem('Invalid GGUF metadata.');
    final dest = await ModelFile.file(model.digest);
    final tmp = File('${dest.path}.part');
    check();
    if (await tmp.exists()) await tmp.delete();
    check();
    try {
      if (appleTransport) {
        final call = _native = AppleCall((event, value) {
          if (event == 'progress') progress(value as double);
        });
        final result = await call.send('gguf', {
          'url': model.url.toString(),
          'digest': model.digest,
          'size': model.size,
        });
        check();
        if (result != true) {
          throw Problem('Download failed. Check the network and free space.');
        }
      } else {
        final http = _http = HttpClient()
          ..connectionTimeout = const Duration(seconds: 25);
        var uri = model.url;
        for (var i = 0; i < 6; i++) {
          check();
          final req = await http.getUrl(uri);
          req.followRedirects = false;
          final res = await req.close();
          if (res.isRedirect) {
            uri = uri.resolve(res.headers.value('location')!);
            if (uri.scheme != 'https' ||
                uri.userInfo.isNotEmpty ||
                ![
                  'huggingface.co',
                  'hf.co',
                ].any((h) => uri.host == h || uri.host.endsWith('.$h'))) {
              throw Problem('Unexpected download address.');
            }
            await res.drain<void>();
            continue;
          }
          if (res.statusCode != 200) {
            throw Problem('Download failed (HTTP ${res.statusCode}).');
          }
          var count = 0;
          final sink = tmp.openWrite();
          try {
            await sink.addStream(
              res.timeout(const Duration(seconds: 60)).map((bytes) {
                check();
                count += bytes.length;
                if (count > model.size) {
                  throw Problem('Unexpected download size.');
                }
                progress(count / model.size);
                return bytes;
              }),
            );
          } finally {
            await sink.close();
          }
          break;
        }
      }
      check();
      await model.verify(tmp);
      check();
      await tmp.rename(dest.path);
      await File('${dest.path}.json')
          .writeAsString(jsonEncode(model.json), flush: true);
    } finally {
      _native?.close(cancel: false);
      _http?.close(force: true);
      if (await tmp.exists()) await tmp.delete();
    }
  }
}
