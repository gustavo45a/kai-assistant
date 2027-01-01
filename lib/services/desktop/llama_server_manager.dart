import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:archive/archive_io.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Motor de PC (Windows / Linux): `llama-server`, el servidor oficial de llama.cpp, con la build de **Vulkan**,
/// que usa la VRAM de la tarjeta gráfica (NVIDIA, AMD o Intel). La app lo arranca con el modelo y le habla
/// por HTTP local (127.0.0.1). Si la GPU no está disponible, vuelve a CPU y lo avisa en [status].
class LlamaServerManager extends ChangeNotifier {
  static final LlamaServerManager instance = LlamaServerManager();
  LlamaServerManager();

  /// ¿Esta plataforma usa llama-server? (Android usa sus motores nativos.)
  static bool get supported =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux);

  // Se miran varias releases: la marcada como "última" puede ser de otra cosa (p. ej. v1.3.0) y no traer las builds.
  static const String releaseApi =
      'https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=30';

  Process? _proc;
  int? _port;
  String? _modelPath;
  int? _ctx;
  bool? _gpuRequested;
  final List<String> _log = [];
  String _status = '';

  /// Texto para mostrar: qué GPU se usa, o por qué se usa la CPU.
  String get status => _status;
  bool get running => _proc != null && _port != null;
  Uri get baseUri => Uri.parse('http://127.0.0.1:$_port');
  String? get modelPath => _modelPath;

  String get _exeName =>
      Platform.isWindows ? 'llama-server.exe' : 'llama-server';

  /// Busca el ejecutable: junto a la app (incluido en el zip) o en la carpeta de datos (descargado).
  Future<File?> findBinary() async {
    final candidates = <Directory>[
      Directory(
          '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}llama-server'),
      Directory(
          '${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}llama-server'),
    ];
    for (final d in candidates) {
      if (!await d.exists()) continue;
      await for (final e in d.list(recursive: true, followLinks: false)) {
        if (e is File && e.path.split(Platform.pathSeparator).last == _exeName)
          return e;
      }
    }
    return null;
  }

  /// Nombre del archivo de la release que corresponde a este sistema (Vulkan).
  @visibleForTesting
  static bool isWantedAsset(String name, {required bool windows}) {
    final n = name.toLowerCase();
    if (n.contains('cudart') || n.contains('xcframework')) return false;
    if (windows) return n.endsWith('.zip') && n.contains('bin-win-vulkan-x64');
    return (n.endsWith('.tar.gz') || n.endsWith('.zip')) &&
        n.contains('bin-ubuntu-vulkan-x64');
  }

  /// Del listado de releases (la más nueva primero), el archivo Vulkan de la primera que lo trae.
  @visibleForTesting
  static Map<String, dynamic>? pickAsset(List<dynamic> releases,
      {required bool windows}) {
    for (final r in releases) {
      if (r is! Map || r['draft'] == true) continue;
      for (final a in (r['assets'] as List? ?? const [])) {
        if (a is Map &&
            isWantedAsset((a['name'] ?? '').toString(), windows: windows)) {
          return Map<String, dynamic>.from(a);
        }
      }
    }
    return null;
  }

  /// Descarga `llama-server` (build Vulkan) de la última release de llama.cpp y lo extrae.
  Future<File> downloadBinary(
      {void Function(double)? onProgress,
      CancelToken? cancel,
      Dio? dio}) async {
    final client = dio ?? Dio();
    final rel = await client.get<List<dynamic>>(releaseApi,
        options: Options(
            receiveTimeout: const Duration(seconds: 20),
            headers: {'Accept': 'application/vnd.github+json'}));
    final asset = pickAsset(rel.data!, windows: Platform.isWindows);
    if (asset == null) {
      throw Exception(
          'No encontré la build de llama-server para este sistema.');
    }
    final support = await getApplicationSupportDirectory();
    final dir =
        Directory('${support.path}${Platform.pathSeparator}llama-server');
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final archivePath = '${dir.path}${Platform.pathSeparator}${asset['name']}';
    await client.download(asset['browser_download_url'] as String, archivePath,
        cancelToken: cancel, onReceiveProgress: (r, t) {
      if (t > 0) onProgress?.call(r / t * 0.9);
    });
    // La descompresión es pesada: va en un isolate aparte.
    await compute(_extract, [archivePath, dir.path]);
    await File(archivePath).delete();
    onProgress?.call(1.0);
    final exe = await findBinary();
    if (exe == null)
      throw Exception('El archivo descargado no trae $_exeName.');
    if (!Platform.isWindows)
      await Process.run('chmod', ['-R', '+x', exe.parent.path]);
    return exe;
  }

  static Future<void> _extract(List<String> a) async {
    final path = a[0], out = a[1];
    if (path.endsWith('.zip')) {
      await extractFileToDisk(path, out);
    } else {
      final bytes = await File(path).readAsBytes();
      final tar = TarDecoder().decodeBytes(GZipDecoder().decodeBytes(bytes));
      for (final f in tar) {
        final target = '$out${Platform.pathSeparator}${f.name}';
        if (f.isFile) {
          await File(target).create(recursive: true);
          await File(target).writeAsBytes(f.content as List<int>);
        } else {
          await Directory(target).create(recursive: true);
        }
      }
    }
  }

  Future<int> _freePort() async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final p = s.port;
    await s.close();
    return p;
  }

  /// Argumentos de llama-server. `-np 1`: un solo hueco (si no, el contexto se reparte entre varios).
  @visibleForTesting
  static List<String> buildArgs(
          {required String model,
          required int port,
          required int ctx,
          required int threads,
          required bool gpu}) =>
      [
        '-m',
        model,
        '-c',
        '$ctx',
        '--host',
        '127.0.0.1',
        '--port',
        '$port',
        '-t',
        '$threads',
        '-np',
        '1',
        '--no-webui',
        '-ngl',
        gpu ? 'auto' : '0',
      ];

  /// Arranca el servidor con [modelPath]. Si ya corre con ese modelo y contexto, no hace nada.
  /// Con [useGpu] intenta Vulkan; si falla, reintenta en CPU.
  Future<void> start(
      {required String modelPath,
      required int contextSize,
      required int threads,
      bool useGpu = true,
      String? binary}) async {
    if (running &&
        _modelPath == modelPath &&
        _ctx == contextSize &&
        _gpuRequested == useGpu) return;
    await stop();
    var exe = binary != null ? File(binary) : await findBinary();
    if (exe == null || !await exe.exists()) {
      // Primera vez en este PC: se descarga el motor (unos 30–60 MB).
      _status = 'Descargando el motor de PC (llama-server)…';
      notifyListeners();
      exe = await downloadBinary();
    }
    try {
      await _launch(exe, modelPath, contextSize, threads, useGpu);
    } catch (e) {
      if (!useGpu) rethrow;
      debugPrint('llama-server con GPU falló ($e); reintento en CPU.');
      await stop();
      await _launch(exe, modelPath, contextSize, threads, false);
      _status = 'No se pudo usar la GPU (${_short(e)}). Funcionando en CPU.';
      notifyListeners();
    }
    _modelPath = modelPath;
    _ctx = contextSize;
    _gpuRequested = useGpu;
  }

  String _short(Object e) =>
      e.toString().replaceAll('Exception: ', '').split('\n').first;

  Future<void> _launch(
      File exe, String model, int ctx, int threads, bool gpu) async {
    final port = await _freePort();
    _log.clear();
    _status = gpu ? 'Iniciando con GPU (Vulkan)…' : 'Iniciando en CPU…';
    notifyListeners();
    final p = await Process.start(
        exe.path,
        buildArgs(
            model: model, port: port, ctx: ctx, threads: threads, gpu: gpu),
        workingDirectory: exe.parent.path);
    _proc = p;
    _port = port;
    var exited = false;
    unawaited(p.exitCode.then((_) => exited = true));
    void onLine(String l) {
      _log.add(l);
      if (_log.length > 200) _log.removeAt(0);
      _parseStatus(l, gpu);
    }

    p.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(onLine, onError: (_) {});
    p.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(onLine, onError: (_) {});

    // Espera a que el modelo termine de cargar (/health responde 200).
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    final deadline = DateTime.now().add(const Duration(minutes: 5));
    try {
      while (DateTime.now().isBefore(deadline)) {
        if (exited) throw Exception(_lastError());
        try {
          final req = await client.getUrl(baseUri.resolve('/health'));
          final res = await req.close();
          await res.drain<void>();
          if (res.statusCode == 200) {
            // Solo se dice GPU si el servidor lo confirmó (línea de la GPU o de capas descargadas).
            if (!_status.startsWith('GPU') && !_status.startsWith('CPU')) {
              _status = gpu
                  ? 'CPU: el servidor no detectó una GPU compatible (Vulkan)'
                  : 'CPU';
            }
            notifyListeners();
            return;
          }
        } catch (_) {}
        await Future.delayed(const Duration(milliseconds: 500));
      }
      throw Exception('llama-server tardó demasiado en cargar el modelo.');
    } finally {
      client.close(force: true);
    }
  }

  String _lastError() {
    final lines = _log.where((l) => l.trim().isNotEmpty).toList();
    final errs = lines
        .where((l) =>
            RegExp(r'error|failed|unable|cannot', caseSensitive: false)
                .hasMatch(l))
        .toList();
    return (errs.isNotEmpty
            ? errs.last
            : (lines.isNotEmpty
                ? lines.last
                : 'llama-server se cerró al iniciar'))
        .trim();
  }

  /// Lee de la salida del servidor qué GPU usa y cuántas capas se descargaron a la VRAM.
  @visibleForTesting
  String? parseLine(String l, {required bool gpu}) {
    final dev = RegExp(r'ggml_vulkan: \d+ = (.+?) \(').firstMatch(l);
    if (dev != null) return 'GPU: ${dev.group(1)!.trim()} (Vulkan)';
    if (RegExp(r'no usable GPU found', caseSensitive: false).hasMatch(l))
      return 'CPU: no se encontró una GPU compatible';
    final off = RegExp(r'offloaded (\d+)/(\d+) layers to GPU').firstMatch(l);
    if (off != null) {
      final n = int.parse(off.group(1)!), t = int.parse(off.group(2)!);
      return n > 0
          ? 'GPU: $n/$t capas en la VRAM'
          : 'CPU (ninguna capa cupo en la GPU)';
    }
    return null;
  }

  String _gpuName = '';
  void _parseStatus(String l, bool gpu) {
    final r = parseLine(l, gpu: gpu);
    if (r == null) return;
    if (r.startsWith('GPU: ') && r.endsWith('(Vulkan)')) {
      _gpuName = r.substring(5);
      return;
    }
    _status = r.startsWith('GPU') && _gpuName.isNotEmpty ? '$r — $_gpuName' : r;
    notifyListeners();
  }

  Future<void> stop() async {
    final p = _proc;
    _proc = null;
    _port = null;
    _modelPath = null;
    _ctx = null;
    if (p != null) {
      p.kill();
      try {
        await p.exitCode.timeout(const Duration(seconds: 5));
      } catch (_) {
        p.kill(ProcessSignal.sigkill);
      }
    }
    notifyListeners();
  }
}
