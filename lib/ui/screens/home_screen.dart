import 'dart:io';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:open_file/open_file.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:url_launcher/url_launcher.dart';

import 'live_mode_screen.dart';
import 'image_studio_screen.dart';
import '../../services/storage_service.dart';
import '../../services/widget_service.dart';
import '../../services/wiki/wikipack_service.dart';
import '../../services/desktop/llama_server_manager.dart';
import '../../models/app_theme.dart';
import '../../models/local_model.dart';
import '../../models/chat_thread.dart';
import '../../models/hub_persona.dart';
import '../../services/hardware_scanner.dart';
import '../../services/local_llm_service.dart';
import '../../services/memory_service.dart';
import '../../services/app_settings.dart';
import '../../services/hub_sprite_service.dart';
import '../../services/hub_tts_service.dart';
import '../widgets/windows_xp_error_dialog.dart';
import '../widgets/theme_selector_modal.dart';
import '../widgets/dynamic_multicolor_background.dart';
import '../widgets/hub_avatar_view.dart';
import '../widgets/apple_glass_icon_button.dart';
import '../widgets/chat/chat_composer.dart';
import '../widgets/chat/chat_messages.dart';
import '../widgets/chat/chat_style.dart';
import '../widgets/chat/empty_chat_view.dart';
import '../widgets/voice_settings_sheet.dart';
import '../../services/device_profile.dart';
import '../../models/agent_role.dart';
import '../../models/prompt_template.dart';
import '../../services/orchestrator/model_catalog.dart';
import '../../services/orchestrator/orchestrator_service.dart';
import '../../services/orchestrator/orchestrator_settings.dart';
import '../../services/orchestrator/web_search_service.dart';
import '../widgets/orchestrator_sheet.dart';
import 'package:vantablack_hub/ui/hub_icons.dart';

class VantablackHome extends StatefulWidget {
  final String username;
  final AppThemeStyle currentTheme;
  final Function(AppThemeStyle) onThemeChanged;

  const VantablackHome({
    super.key,
    required this.username,
    required this.currentTheme,
    required this.onThemeChanged,
  });

  @override
  State<VantablackHome> createState() => _VantablackHomeState();
}

class _VantablackHomeState extends State<VantablackHome> {
  final String _versionHub = "3.10.0";
  final int _currentBuildNumber = 55;
  // APK publicado por CI en la última release de GitHub; version.json puede indicar otra URL en "url".
  String _urlApkRemoto =
      "https://github.com/gustavo45a/kai-assistant/releases/latest/download/vantablack_hub.apk";
  final GlobalKey _repaintBoundaryKey = GlobalKey();

  late AppThemeStyle _currentThemeStyle;
  CoreMode _currentMode = CoreMode.normal;
  HubEmotion _currentHubEmotion = HubEmotion.neutral;
  List<ChatThread> _threads = [
    ChatThread(
      id: "instancia_local_default",
      title: "Chat con Vantablack Hub",
      iaModel: "llama_3_2_1b",
      modeloInicializado: true,
      messages: [
        {"sender": "system", "text": "BIENVENIDO AL NÚCLEO LOCAL VANTABLACK."},
      ],
    ),
  ];
  String? _activeThreadId;

  Color? _customAccentColor;
  String? _customBgImagePath;

  bool _isGenerating = false;
  final Orchestrator _orchestrator =
      Orchestrator(wikiLookup: WikiPackService.instance.lookup);
  AgentRole? _forcedRole; // null = Vantablack Hub elige el especialista
  final ValueNotifier<_RunStatus> _runStatus =
      ValueNotifier(const _RunStatus());
  String? _modelsDir;
  final Map<String, String> _modelPaths = {};
  String _descargandoNombre = '';
  bool _detenidoPorUsuario = false;
  bool _isEngineInitializing = true;
  bool _descargandoOta = false;
  bool _descargandoModelo = false;
  double _progresoOta = 0.0;
  double _progresoModelo = 0.0;

  double _freeRamGb = 4.0;
  double _totalRamGb = 8.0;
  int _cpuCores = 4;

  bool isZRamEnabled = true;
  bool isWebServidorActive = false;
  bool isModoPro = false;
  bool isVirtualAssistantActive = false;

  final stt.SpeechToText _speechToText = stt.SpeechToText();
  bool _isListening = false;
  bool _speechInitialized = false;

  final TextEditingController _chatController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<String> _currentStreamingMessage =
      ValueNotifier<String>('');

  // Catálogo de modelos locales: cada especialidad del orquestador usa uno distinto.
  final List<LocalModel> _modelosDisponibles = ModelCatalog.build();

  @override
  void initState() {
    super.initState();
    _currentThemeStyle = widget.currentTheme;
    _isEngineInitializing = true;

    // 2. INICIALIZACIÓN ASÍNCRONA NO BLOQUEANTE (Sin congelar el Main Thread)
    Future.microtask(() async {
      try {
        await DeviceProfile.instance.load();
        await OrchestratorSettings.instance.init();
        await HubTtsService.instance.init();
        await MemoryService.instance.init();
        final colorVal = await AppSettings.getCustomAccentColor();
        final bgPath = await AppSettings.getCustomBgImagePath();
        final diagnostic = await HardwareScanner.scan();

        await _verificarModelosDescargados();
        unawaited(WikiPackService.instance.refresh());
        await _cargarDatosDesdeDisco();

        // Inicialización en background si el modelo local ya existe
        // En PC el orquestador carga el modelo cuando hace falta (llama-server); aquí solo aplica a Android.
        if (!LlamaServerManager.supported &&
            _activeThread.rutaModeloLocal != null &&
            File(_activeThread.rutaModeloLocal!).existsSync()) {
          try {
            final chatModel =
                ModelCatalog.byId(_modelosDisponibles, _activeThread.iaModel);
            await LocalLLMService.instance.initializeRealModel(
              _activeThread.rutaModeloLocal!,
              threads: DeviceProfile.instance.llmThreads,
              template: chatModel?.template ?? PromptTemplate.chatml,
              modelId: chatModel?.id,
            );
            _activeThread.modeloInicializado = true;
          } catch (_) {}
        }

        if (mounted) {
          setState(() {
            _customAccentColor = colorVal != null ? Color(colorVal) : null;
            _customBgImagePath = bgPath;
            _cpuCores = diagnostic['cores'] ?? 4;
            _freeRamGb = (diagnostic['freeRamGb'] as num?)?.toDouble() ?? 4.0;
            _totalRamGb = (diagnostic['totalRamGb'] as num?)?.toDouble() ?? 8.0;
            _isEngineInitializing = false;
          });
        }
        await _checkUpdates();
      } catch (e) {
        if (mounted) {
          setState(() {
            _isEngineInitializing = false;
          });
        }
      }
    });
  }

  @override
  void dispose() {
    _chatController.dispose();
    _scrollController.dispose();
    _currentStreamingMessage.dispose();
    super.dispose();
  }

  Future<void> _speakText(String text) async {
    await HubTtsService.instance.speakWithEmotion(text, _currentHubEmotion);
  }

  Future<void> _toggleListening() async {
    if (!_speechInitialized) {
      final status = await Permission.microphone.request();
      if (!status.isGranted) {
        if (mounted) {
          _mostrarModalErrorWindowsXP(
              "Se requiere permiso de micrófono para reconocimiento de voz.",
              titulo: "Permiso denegado - Vantablack Hub");
        }
        return;
      }
      _speechInitialized = await _speechToText.initialize(
        onError: (e) {
          if (mounted) setState(() => _isListening = false);
        },
        onStatus: (s) {
          if ((s == 'done' || s == 'notListening') && mounted) {
            setState(() => _isListening = false);
          }
        },
      );
    }

    if (_isListening) {
      await _speechToText.stop();
      setState(() => _isListening = false);
    } else {
      setState(() => _isListening = true);
      await _speechToText.listen(
        onResult: (result) {
          // El ChatComposer escucha al controller: no hace falta redibujar toda la pantalla.
          _chatController.value = TextEditingValue(
            text: result.recognizedWords,
            selection:
                TextSelection.collapsed(offset: result.recognizedWords.length),
          );
        },
        listenOptions: stt.SpeechListenOptions(
          partialResults: true,
        ),
      );
    }
  }

  /// Consulta version.json. Si hay una versión nueva pregunta antes de descargar (son ~100 MB).
  /// [manual]: el usuario pulsó el botón, así que también se avisa si ya está al día o si falla.
  /// Convierte la idea del usuario en un prompt de imagen en inglés usando el modelo de texto que ya
  /// está cargado (no carga ninguno nuevo). Devuelve null si no hay modelo o falla.
  Future<String?> _imagePromptFromIdea(String idea) async {
    if (_orchestrator.backend.loadedModelId == null) return null;
    try {
      final buf = StringBuffer();
      await for (final c in _orchestrator.backend.generate(
        'Convierte esta idea en un prompt corto para un generador de imágenes: en inglés, una sola línea, '
        'con sujeto, estilo y detalles visuales. Responde SOLO con el prompt, sin comillas ni explicaciones.\n\nIdea: $idea',
        {'username': widget.username},
        history: null,
        role: AgentRole.quick,
      )) {
        buf.write(c);
        if (buf.length > 600) break;
      }
      var t = buf
          .toString()
          .replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '')
          .trim();
      t = t
          .split('\n')
          .firstWhere((l) => l.trim().isNotEmpty, orElse: () => '')
          .trim();
      t = t.replaceAll(RegExp(r'^["\x27`]+|["\x27`]+$'), '').trim();
      if (t.length < 8) return null;
      return t.length > 300 ? t.substring(0, 300) : t;
    } catch (_) {
      return null;
    }
  }

  /// Pide a Android fijar el widget del zorrito (también cuando la lista de widgets del lanzador no lo muestra).
  Future<void> _agregarWidgetZorrito() async {
    final info = await WidgetService.instance.info();
    if (!mounted) return;
    if (info == null) {
      _mostrarModalErrorWindowsXP(
          "Los widgets de pantalla de inicio solo existen en Android.");
      return;
    }
    if (info.providers == 0) {
      _mostrarModalErrorWindowsXP(
          "Android no tiene registrado el widget de esta app. Reinicia el dispositivo y vuelve a intentarlo; si sigue igual, vuelve a instalar la app.");
      return;
    }
    if (!info.pinSupported) {
      _mostrarModalErrorWindowsXP(
          "Tu pantalla de inicio (${info.manufacturer}) no permite fijar widgets desde la app. Agrégalo a mano: mantén pulsado un espacio vacío → Widgets → Vantablack Hub.");
      return;
    }
    final fast = await showDialog<bool>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text("Widget del zorrito"),
        children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text("Normal (un cuadro cada 2 s)")),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text("Rápido (0,45 s por cuadro)")),
        ],
      ),
    );
    if (fast == null || !mounted) return;
    final ok = await WidgetService.instance.pin(fast: fast);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? "Confirma en el cuadro que aparece para agregar el zorrito."
          : "El sistema no aceptó la solicitud. Prueba a agregarlo a mano desde Widgets."),
    ));
  }

  /// Modo Live con el mismo orquestador, modelos y motor que el chat.
  LiveModeScreen _buildLiveScreen() => LiveModeScreen(
        username: widget.username,
        currentTheme: _currentThemeStyle,
        initialMode: _currentMode,
        orchestrator: _orchestrator,
        catalog: _modelosDisponibles,
        installedPaths: _installedModelPaths,
        preferredGeneralId: _activeThread.iaModel,
        totalRamGb: _totalRamGb,
        threads: DeviceProfile.instance.llmThreads,
      );

  Future<void> _checkUpdates({bool manual = false}) async {
    if (_descargandoOta) return;
    void aviso(String texto) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(texto)));
    }

    try {
      final dio = Dio(BaseOptions(
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10)));
      // El parámetro evita que una caché intermedia devuelva un version.json viejo.
      final response = await dio.get(
          "https://gustavo45a.github.io/kai-assistant/version.json?t=${DateTime.now().millisecondsSinceEpoch}");
      if (response.statusCode != 200)
        throw Exception("HTTP ${response.statusCode}");
      final data =
          response.data is String ? jsonDecode(response.data) : response.data;
      final remoteBuild =
          (data['buildNumber'] as num?)?.toInt() ?? _currentBuildNumber;
      final remoteVersion = data['version']?.toString() ?? "";
      final remoteUrl = data['url'];
      if (remoteUrl is String && remoteUrl.isNotEmpty) {
        _urlApkRemoto = remoteUrl;
      }
      if (remoteBuild <= _currentBuildNumber) {
        if (manual) aviso("Ya tienes la última versión (v$_versionHub).");
        return;
      }
      if (!mounted) return;
      final aceptar = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text("Actualización disponible"),
          content: Text(
              "Hay una versión nueva${remoteVersion.isEmpty ? '' : ' (v$remoteVersion)'}. "
              "Pesa unos 100 MB; se recomienda usar Wi-Fi. ¿Descargarla e instalarla ahora?"),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text("Más tarde")),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text("Actualizar")),
          ],
        ),
      );
      if (aceptar == true) await _ejecutarActualizacionOTA();
    } catch (e) {
      if (manual)
        aviso(
            "No se pudo comprobar si hay actualizaciones. Revisa tu conexión.");
    }
  }

  Future<void> _ejecutarActualizacionOTA() async {
    setState(() {
      _descargandoOta = true;
      _progresoOta = 0.0;
    });

    try {
      final dir = await getTemporaryDirectory();
      final savePath = "${dir.path}/vantablack_update.apk";
      final dio = Dio();

      await dio.download(
        _urlApkRemoto,
        savePath,
        onReceiveProgress: (received, total) {
          if (total != -1 && mounted) {
            setState(() {
              _progresoOta = received / total;
            });
          }
        },
      );

      if (mounted) {
        setState(() {
          _descargandoOta = false;
        });
      }

      final tam = await File(savePath).length();
      if (tam < 10 * 1024 * 1024)
        throw Exception("el archivo descargado está incompleto ($tam bytes)");
      final res = await OpenFile.open(savePath);
      if (res.type != ResultType.done && mounted) {
        _mostrarModalErrorWindowsXP(
            "No se pudo abrir el instalador (${res.message}). Si Android lo pide, permite a Vantablack Hub instalar aplicaciones y vuelve a pulsar Actualizar.");
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _descargandoOta = false;
        });
      }
      if (mounted) {
        _mostrarModalErrorWindowsXP(
            "Fallo al descargar la actualización OTA: $e");
      }
    }
  }

  /// Modelos descargados: id → ruta del archivo.
  Map<String, String> _installedModelPaths() {
    // Rutas reales (interno o tarjeta SD) encontradas al verificar los modelos.
    if (_modelPaths.isNotEmpty) {
      return {
        for (final m in _modelosDisponibles)
          if (m.isDownloaded && _modelPaths[m.id] != null)
            m.id: _modelPaths[m.id]!
      };
    }
    final dir = _modelsDir;
    if (dir == null) return {};
    return {
      for (final m in _modelosDisponibles)
        if (m.isDownloaded) m.id: '$dir/${m.id}.gguf'
    };
  }

  Future<void> _verificarModelosDescargados() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      _modelsDir = dir.path;
      // Busca cada modelo en el almacenamiento interno y en las tarjetas SD / USB.
      for (var model in _modelosDisponibles) {
        final found = await StorageService.instance.find("${model.id}.gguf");
        model.isDownloaded = found != null;
        if (found != null) {
          _modelPaths[model.id] = found;
        } else {
          _modelPaths.remove(model.id);
        }
      }
      setState(() {});
    } catch (_) {}
  }

  Future<void> _descargarModeloLlmNativamente(ChatThread thread,
      {LocalModel? model}) async {
    final targetModel = model ??
        _modelosDisponibles.firstWhere(
          (m) => m.id == thread.iaModel,
          orElse: () => _modelosDisponibles.first,
        );

    setState(() {
      _descargandoModelo = true;
      _progresoModelo = 0.0;
      _descargandoNombre = targetModel.name;
    });

    String? partialPath;
    try {
      final dir = await getApplicationDocumentsDirectory();
      // Los modelos nuevos se guardan en la ubicación elegida (interna o tarjeta SD).
      final filePath =
          await StorageService.instance.pathForNew("${targetModel.id}.gguf");
      partialPath = "$filePath.part";
      final dio = Dio();

      // Descargar a un archivo temporal .part y renombrarlo solo al completar,
      // para que una descarga interrumpida nunca se detecte como modelo válido.
      await dio.download(
        targetModel.urlGguf,
        partialPath,
        onReceiveProgress: (received, total) {
          if (total != -1 && mounted) {
            setState(() {
              _progresoModelo = received / total;
            });
          }
        },
      );
      await File(partialPath).rename(filePath);

      targetModel.isDownloaded = true;
      _modelsDir = dir.path;
      _modelPaths[targetModel.id] = filePath;

      // Un modelo general pasa a ser el del chat; un especialista solo se instala y el
      // orquestador lo carga cuando haga falta (no se carga ahora para no gastar RAM).
      final isGeneral = targetModel.roles.contains(AgentRole.general);
      if (isGeneral) {
        thread.iaModel = targetModel.id;
        thread.rutaModeloLocal = filePath;
        if (!LlamaServerManager.supported) {
          await LocalLLMService.instance.initializeRealModel(
            filePath,
            threads: DeviceProfile.instance.llmThreads,
            template: targetModel.template,
            modelId: targetModel.id,
          );
        }
        thread.modeloInicializado = true;
      }

      if (mounted) {
        setState(() {
          _descargandoModelo = false;
        });
      }

      await _guardarDatosEnDisco();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF1E2029),
            content: Text(
              isGeneral
                  ? "¡Modelo ${targetModel.name} listo para usar!"
                  : "¡${targetModel.name} listo! Vantablack Hub lo usará para ${targetModel.roles.map((r) => r.label.toLowerCase()).join(' y ')}.",
              style: const TextStyle(color: Color(0xFF00E5FF)),
            ),
          ),
        );
      }
    } catch (e) {
      if (partialPath != null) {
        try {
          final partialFile = File(partialPath);
          if (await partialFile.exists()) await partialFile.delete();
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _descargandoModelo = false;
        });
        _mostrarModalErrorWindowsXP("Error al descargar modelo local: $e");
      }
    }
  }

  Future<void> _cargarDatosDesdeDisco() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString('vantablack_threads');
      if (jsonStr != null) {
        final List dynamicList = jsonDecode(jsonStr);
        _threads =
            dynamicList.map((item) => ChatThread.fromJson(item)).toList();
      }

      if (_threads.isEmpty) {
        _crearNuevaInstanciaLocal("llama_3_2_1b");
      } else {
        _activeThreadId = _threads.first.id;
      }
      setState(() {});
    } catch (_) {
      if (_threads.isEmpty) {
        _crearNuevaInstanciaLocal("llama_3_2_1b");
      }
    }
  }

  Future<void> _guardarDatosEnDisco() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = jsonEncode(_threads.map((t) => t.toJson()).toList());
      await prefs.setString('vantablack_threads', jsonStr);
    } catch (_) {}
  }

  void _crearNuevaInstanciaLocal(String modelId) {
    final newId = const Uuid().v4();
    final newThread = ChatThread(
      id: newId,
      title: "Nuevo Chat",
      iaModel: modelId,
      modeloInicializado: true,
      messages: [
        {
          "sender": "system",
          "text": "INSTANCIA DE VANTABLACK HUB INICIALIZADA."
        },
      ],
    );
    setState(() {
      _threads.insert(0, newThread);
      _activeThreadId = newId;
    });
    _guardarDatosEnDisco();
  }

  void _borrarThread(String id) {
    if (_threads.length <= 1) {
      _crearNuevaInstanciaLocal("llama_3_2_1b");
      _threads.removeWhere((t) => t.id == id);
      setState(() {});
      _guardarDatosEnDisco();
      return;
    }
    setState(() {
      _threads.removeWhere((t) => t.id == id);
      if (_activeThreadId == id) {
        _activeThreadId = _threads.first.id;
      }
    });
    _guardarDatosEnDisco();
  }

  ChatThread get _activeThread {
    return _threads.firstWhere(
      (t) => t.id == _activeThreadId,
      orElse: () => _threads.isNotEmpty
          ? _threads.first
          : ChatThread(
              id: '0',
              title: 'Default',
              iaModel: 'llama_3_2_1b',
              modeloInicializado: true,
              messages: []),
    );
  }

  Future<void> _procesarMensajeLocal([String? customPrompt]) async {
    final threadActual = _activeThread;
    final promptToSend = customPrompt ?? _chatController.text.trim();

    // Prevenir envíos múltiples concurrentes y 'Bad state: Already generating'
    if (promptToSend.isEmpty || threadActual.pensando || _isGenerating) return;

    if (customPrompt == null) {
      _chatController.clear();
    }
    await HubTtsService.instance.stop();

    // Actualizar título del chat si es el primer mensaje del usuario
    if (threadActual.messages.where((m) => m["sender"] == "user").isEmpty) {
      final shortTitle = promptToSend.length > 26
          ? "${promptToSend.substring(0, 24)}..."
          : promptToSend;
      threadActual.title = shortTitle;
    }

    // Historial previo: el mensaje actual lo agrega el orquestador al armar el prompt.
    final history = List<Map<String, String>>.from(threadActual.messages);

    _detenidoPorUsuario = false;
    setState(() {
      _isGenerating = true;
      _currentHubEmotion = HubEmotion.thinking;
      threadActual.messages.add({"sender": "user", "text": promptToSend});
      threadActual.messages.add({"sender": "assistant", "text": "..."});
      threadActual.pensando = true;
    });

    _currentStreamingMessage.value = "...";
    _runStatus.value = const _RunStatus(step: 'Pensando…');
    _scrollToBottom();

    // Extraer memoria aprendida
    MemoryService.instance.extractMemoryFromInteraction(promptToSend);

    final settings = OrchestratorSettings.instance;
    String lastRaw = '';
    DoneEvent? done;

    try {
      final request = OrchestratorRequest(
        prompt: promptToSend,
        history: history,
        variables: {
          'modoEstudiante': _currentMode == CoreMode.estudiante,
          'mode': _currentMode,
          'username': widget.username,
          'memoriaAprendida': MemoryService.instance.isLearningEnabled
              ? MemoryService.instance.memories
              : <String>[],
        },
        catalog: _modelosDisponibles,
        installedPaths: _installedModelPaths(),
        routingEnabled: settings.enabled,
        webMode: settings.webSearch,
        verify: settings.verify,
        debate: settings.debate,
        wikiEnabled: settings.wiki,
        forcedRole: _forcedRole,
        preferredGeneralId: threadActual.iaModel,
        totalRamGb: _totalRamGb,
        threads: DeviceProfile.instance.llmThreads,
      );

      final throttle = Stopwatch()..start();
      await for (final event in _orchestrator.run(request)) {
        if (!_isGenerating) break; // el usuario pulsó "detener"

        if (event is PlanEvent) {
          _runStatus.value = _runStatus.value
              .copyWith(role: event.plan.role, modelName: event.model.name);
        } else if (event is StatusEvent) {
          _runStatus.value = _runStatus.value.copyWith(step: event.text);
        } else if (event is SourcesEvent) {
          _runStatus.value = _runStatus.value.copyWith(sources: event.sources);
        } else if (event is TextEvent) {
          lastRaw = event.text;
          final parsed = HubPersona.extractEmotionFromStream(event.text);
          // Si por ahora solo llegó una etiqueta, no se muestra nada (nunca el texto crudo "[thinking]").
          final clean = parsed.cleanText;
          if (parsed.detectedEmotion != null &&
              parsed.detectedEmotion != _currentHubEmotion) {
            _currentHubEmotion = parsed.detectedEmotion!;
          }
          if (event.isThinking != _runStatus.value.thinking) {
            _runStatus.value =
                _runStatus.value.copyWith(thinking: event.isThinking);
          }
          // Solo la burbuja en streaming escucha este notifier, y como mucho ~20 veces por segundo.
          if (throttle.elapsedMilliseconds >= 50) {
            throttle.reset();
            _currentStreamingMessage.value = clean;
            _followStreamingScroll();
          }
        } else if (event is DoneEvent) {
          done = event;
        }
      }

      final rawText = done?.text ?? lastRaw;
      final finalResult = HubPersona.extractEmotionFromStream(rawText);
      final cleanText = finalResult.cleanText;
      _currentHubEmotion = finalResult.detectedEmotion ??
          HubEmotion.infer(text: cleanText, role: done?.role.name);

      final finished = done;
      threadActual.messages.last = {
        "sender": "assistant",
        // Un modelo pequeño puede terminar sin escribir nada: se muestra como error con "Reintentar".
        if (cleanText.trim().isEmpty && !_detenidoPorUsuario) "error": "1",
        "text": cleanText.trim().isEmpty
            ? (_detenidoPorUsuario
                ? "Respuesta detenida."
                : "Vantablack Hub no llegó a escribir una respuesta. Prueba de nuevo o cambia de modelo.")
            : cleanText,
        if (finished != null) "role": finished.role.name,
        if (finished != null) "model": finished.model.name,
        if (finished != null && finished.sources.isNotEmpty)
          "sources": WebSource.encodeList(finished.sources),
        if (finished?.searchError != null) "webError": finished!.searchError!,
        if (finished?.missingSpecialist != null)
          "suggest": finished!.missingSpecialist!.id,
      };
      if (!_detenidoPorUsuario && cleanText.trim().isNotEmpty) {
        unawaited(_speakText(cleanText));
      }
    } on NoModelInstalledException {
      final fallbackMsg =
          "Todavía no tienes ningún modelo descargado. Abre el menú → Modelos y descarga uno para empezar a conversar sin internet.";
      threadActual.messages.last = {"sender": "assistant", "text": fallbackMsg};
      _currentHubEmotion = HubEmotion.neutral;
    } catch (e) {
      // El error se guarda marcado: se muestra como tarjeta con "Reintentar" y no entra al historial del modelo.
      debugPrint("Error de inferencia local: $e");
      threadActual.messages.last = {
        "sender": "assistant",
        "error": "1",
        "text": _detenidoPorUsuario
            ? "Respuesta detenida."
            : "Vantablack Hub no pudo responder esta vez. Suele pasar cuando la conversación es muy larga para la memoria del modelo.",
      };
      _currentHubEmotion = HubEmotion.neutral;
    } finally {
      _currentStreamingMessage.value = "";
      _runStatus.value = const _RunStatus();
      if (mounted) {
        setState(() {
          threadActual.pensando = false;
          _isGenerating = false;
        });
        _scrollToBottom();
        _guardarDatosEnDisco();
      }
    }
  }

  /// Detiene la respuesta en curso y conserva lo que Vantablack Hub ya había escrito.
  void _detenerGeneracion() {
    if (!_isGenerating) return;
    _detenidoPorUsuario = true;
    setState(() => _isGenerating = false);
    _orchestrator.cancel();
    HubTtsService.instance.stop();
  }

  /// Mantiene visible el final de la respuesta mientras se escribe, salvo que el
  /// usuario haya subido para leer algo anterior.
  void _followStreamingScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (position.maxScrollExtent - position.pixels < 160) {
      _scrollController.jumpTo(position.maxScrollExtent);
    }
  }

  String _getNomModel(String id) {
    for (final m in _modelosDisponibles) {
      if (m.id == id) return m.name;
    }
    return id;
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  // --- MODAL DE MODELOS Y DESCARGA DIRECTA HUGGING FACE ---
  void _mostrarModalModelos() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        final theme = AppThemeConfig.getTheme(_currentThemeStyle);
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: const EdgeInsets.all(20),
              margin: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF141721),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFF2E3245), width: 1.2),
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(HubIcons.memory_rounded,
                                color: theme.primaryColor, size: 22),
                            const SizedBox(width: 8),
                            Text(
                              "MODELOS GGUF LOCALES",
                              style: TextStyle(
                                color: theme.textColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                letterSpacing: 1.2,
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: Icon(HubIcons.close_rounded,
                              color: theme.subtitleColor, size: 20),
                          onPressed: () => Navigator.pop(context),
                        )
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "Descarga modelos de Hugging Face y ejecútalos 100% offline con inferencia nativa.",
                      style:
                          TextStyle(color: theme.subtitleColor, fontSize: 11.5),
                    ),
                    const SizedBox(height: 16),
                    ..._modelosDisponibles.map((model) {
                      final isActiveInThread =
                          _activeThread.iaModel == model.id;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isActiveInThread
                              ? const Color(0xFF1A2234)
                              : const Color(0xFF1B1D27),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isActiveInThread
                                ? theme.primaryColor.withValues(alpha: 0.6)
                                : const Color(0xFF282C3D),
                            width: isActiveInThread ? 1.4 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Row(
                                    children: [
                                      Text(
                                        model.name,
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13.5,
                                          color: theme.textColor,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: model.badgeColor
                                              .withValues(alpha: 0.18),
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(
                                              color: model.badgeColor,
                                              width: 0.8),
                                        ),
                                        child: Text(
                                          model.badge,
                                          style: TextStyle(
                                            color: model.badgeColor,
                                            fontSize: 8.5,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  model.size,
                                  style: TextStyle(
                                    color: theme.subtitleColor,
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              model.description,
                              style: TextStyle(
                                  color: theme.subtitleColor,
                                  fontSize: 11,
                                  height: 1.3),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  "RAM Req: ${model.requiredRamGb} GB",
                                  style: TextStyle(
                                      color: theme.subtitleColor,
                                      fontSize: 10.5,
                                      fontFamily: 'monospace'),
                                ),
                                if (model.isDownloaded &&
                                    !model.roles
                                        .contains(AgentRole.general)) ...[
                                  Flexible(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 6),
                                      decoration: BoxDecoration(
                                        color: theme.primaryColor
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(HubIcons.hub_rounded,
                                              size: 14,
                                              color: theme.primaryColor),
                                          const SizedBox(width: 6),
                                          Flexible(
                                            child: Text(
                                              "Vantablack Hub lo usa para ${model.roles.map((r) => r.label.toLowerCase()).join(' y ')}",
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                  color: theme.primaryColor,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.bold),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ] else if (model.isDownloaded) ...[
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: isActiveInThread
                                          ? theme.primaryColor
                                          : const Color(0xFF2A2D3D),
                                      foregroundColor: isActiveInThread
                                          ? Colors.black
                                          : Colors.white,
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10)),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 6),
                                    ),
                                    onPressed: () {
                                      setState(() {
                                        _activeThread.iaModel = model.id;
                                        _activeThread.modeloInicializado = true;
                                      });
                                      _guardarDatosEnDisco();
                                      Navigator.pop(context);
                                    },
                                    icon: Icon(
                                        isActiveInThread
                                            ? HubIcons.check_circle_rounded
                                            : HubIcons.play_arrow_rounded,
                                        size: 14),
                                    label: Text(
                                      isActiveInThread
                                          ? "Activo"
                                          : "Usar en Chat",
                                      style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ] else if (_descargandoModelo &&
                                    _descargandoNombre == model.name) ...[
                                  Expanded(
                                    child: Padding(
                                      padding: const EdgeInsets.only(left: 16),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          LinearProgressIndicator(
                                              value: _progresoModelo,
                                              color: theme.primaryColor),
                                          const SizedBox(height: 2),
                                          Text(
                                            "${(_progresoModelo * 100).toStringAsFixed(0)}%",
                                            style: TextStyle(
                                                fontSize: 10,
                                                color: theme.primaryColor,
                                                fontWeight: FontWeight.bold),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ] else ...[
                                  ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: theme.primaryColor,
                                      foregroundColor: Colors.black,
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10)),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12, vertical: 6),
                                    ),
                                    onPressed: () async {
                                      Navigator.pop(context);
                                      await _descargarModeloLlmNativamente(
                                          _activeThread,
                                          model: model);
                                    },
                                    icon: const Icon(
                                        HubIcons.cloud_download_rounded,
                                        size: 14),
                                    label: Text("Descargar (${model.size})",
                                        style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // --- MODAL DE ESTADO COGNITIVO Y SPRITES DE VANTABLACK HUB ---
  void _mostrarModalHubStatus(BuildContext context) {
    final theme = AppThemeConfig.getTheme(_currentThemeStyle);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFF141721),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFF2E3245), width: 1.2),
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(HubIcons.auto_awesome_rounded,
                                color: theme.primaryColor, size: 18),
                            const SizedBox(width: 8),
                            Text(
                              "NÚCLEO VANTABLACK",
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 1.2,
                                color: theme.textColor,
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: Icon(HubIcons.close_rounded,
                              color: theme.subtitleColor, size: 20),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    HubAvatarView(
                      emotion: _currentHubEmotion,
                      isThinking: _isGenerating,
                      size: 72,
                      theme: theme,
                    ),
                    const SizedBox(height: 8),
                    Text(HubPersona.name,
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: theme.textColor)),
                    Text(
                      HubPersona.roleTitle,
                      style: TextStyle(
                          fontSize: 11,
                          color: _currentHubEmotion.moodColor,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 14),

                    // Emociones
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: HubEmotion.values.map((emotion) {
                        final isSelected = emotion == _currentHubEmotion;
                        return InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            setState(() => _currentHubEmotion = emotion);
                            setModalState(() {});
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? emotion.moodColor.withValues(alpha: 0.22)
                                  : const Color(0xFF1B1D27),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected
                                    ? emotion.moodColor
                                    : const Color(0xFF282C3D),
                                width: isSelected ? 1.2 : 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(emotion.fallbackIcon,
                                    size: 13, color: emotion.moodColor),
                                const SizedBox(width: 4),
                                Text(
                                  emotion.label,
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                    color: isSelected
                                        ? theme.textColor
                                        : theme.subtitleColor,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),

                    // Sprites locales
                    FutureBuilder<Map<HubEmotion, bool>>(
                      future: HubSpriteService.instance.checkSpritesExist(),
                      builder: (context, snapshot) {
                        final spriteMap = snapshot.data ?? {};
                        final allReady = HubEmotion.values
                            .every((e) => spriteMap[e] == true);
                        final readyCount = HubEmotion.values
                            .where((e) => spriteMap[e] == true)
                            .length;
                        final isGenerating =
                            HubSpriteService.instance.isGenerating;

                        return Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1B1D27),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: allReady
                                  ? theme.primaryColor.withValues(alpha: 0.4)
                                  : const Color(0xFFFF9500)
                                      .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text("SPRITES LOCALES",
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: theme.subtitleColor,
                                          fontWeight: FontWeight.bold)),
                                  Text("$readyCount/5 Listos",
                                      style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: allReady
                                              ? const Color(0xFF2ECC71)
                                              : const Color(0xFFFF9500))),
                                ],
                              ),
                              const SizedBox(height: 8),
                              if (isGenerating) ...[
                                LinearProgressIndicator(
                                    value: HubSpriteService
                                        .instance.generationProgress,
                                    color: theme.primaryColor),
                                const SizedBox(height: 4),
                                Text(
                                    HubSpriteService
                                        .instance.generationStatusMessage,
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: theme.primaryColor)),
                              ] else ...[
                                SizedBox(
                                  width: double.infinity,
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: theme.primaryColor,
                                      foregroundColor: Colors.black,
                                      shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(10)),
                                      padding: const EdgeInsets.symmetric(
                                          vertical: 8),
                                    ),
                                    onPressed: () async {
                                      await HubSpriteService.instance
                                          .generateAllSprites(
                                        onProgress: (p, s, e) {
                                          if (context.mounted)
                                            setModalState(() {});
                                        },
                                      );
                                      if (context.mounted) setModalState(() {});
                                    },
                                    icon: const Icon(HubIcons.palette_rounded,
                                        size: 14),
                                    label: Text(
                                        allReady
                                            ? "Regenerar Sprites (Z dibuja si está instalado)"
                                            : "Generar Sprites (Z o PNG offline)",
                                        style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold)),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // --- MODAL DE AJUSTES & TELEMETRÍA (REEMPLAZO DE CARDS BULKY DEL SIDEBAR) ---
  void _mostrarModalAjustesTelemetria() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        final theme = AppThemeConfig.getTheme(_currentThemeStyle);
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return Container(
              margin: const EdgeInsets.all(12),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFF141721),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFF2E3245), width: 1.2),
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Icon(HubIcons.tune_rounded,
                                color: theme.primaryColor, size: 20),
                            const SizedBox(width: 8),
                            Text(
                              "AJUSTES & TELEMETRÍA",
                              style: TextStyle(
                                color: theme.textColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                letterSpacing: 1.1,
                              ),
                            ),
                          ],
                        ),
                        IconButton(
                          icon: Icon(HubIcons.close_rounded,
                              color: theme.subtitleColor, size: 20),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // TELEMETRÍA HARDWARE
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B1D27),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFF282C3D)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(HubIcons.developer_board_rounded,
                                  color: theme.primaryColor, size: 16),
                              const SizedBox(width: 6),
                              Text("HARDWARE & MEMORIA",
                                  style: TextStyle(
                                      color: theme.textColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text("Cores CPU:",
                                  style: TextStyle(
                                      color: theme.subtitleColor,
                                      fontSize: 11)),
                              Text("$_cpuCores Hilos",
                                  style: TextStyle(
                                      color: theme.textColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text("RAM Disponible:",
                                  style: TextStyle(
                                      color: theme.subtitleColor,
                                      fontSize: 11)),
                              Text(
                                  "${_freeRamGb.toStringAsFixed(1)} GB / ${_totalRamGb.toStringAsFixed(1)} GB",
                                  style: TextStyle(
                                      color: theme.primaryColor,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11,
                                      fontFamily: 'monospace')),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // APRENDIZAJE IA
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B1D27),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFF282C3D)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text("Aprendizaje Continuo IA",
                                    style: TextStyle(
                                        color: theme.textColor,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12)),
                                const SizedBox(height: 2),
                                Text(
                                    "Memorias aprendidas: ${MemoryService.instance.memories.length}",
                                    style: TextStyle(
                                        color: theme.subtitleColor,
                                        fontSize: 10.5)),
                              ],
                            ),
                          ),
                          Switch.adaptive(
                            value: MemoryService.instance.isLearningEnabled,
                            activeTrackColor: theme.primaryColor,
                            onChanged: (val) async {
                              await MemoryService.instance
                                  .setLearningEnabled(val);
                              setDialogState(() {});
                              setState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),

                    // ACTUALIZACIÓN OTA
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFF2E3245)),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        onPressed: () => _checkUpdates(manual: true),
                        icon: const Icon(HubIcons.system_update_rounded,
                            size: 16, color: Color(0xFFFF9500)),
                        label: Text(
                            "Buscar Actualización OTA (v$_versionHub #$_currentBuildNumber)",
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 11)),
                      ),
                    ),
                    if (_descargandoOta) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                          value: _progresoOta, color: const Color(0xFFFF9500)),
                      const SizedBox(height: 4),
                      Text(
                          "Descargando: ${(_progresoOta * 100).toStringAsFixed(0)}%",
                          style: const TextStyle(
                              color: Color(0xFFFF9500), fontSize: 10)),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // --- MODAL TOOLBOX (HERRAMIENTAS / ATTACHMENTS) ---
  void _mostrarModalToolbox(BuildContext context) {
    final theme = AppThemeConfig.getTheme(_currentThemeStyle);
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return Container(
          margin: const EdgeInsets.all(12),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFF141721),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFF2E3245), width: 1.2),
          ),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Icon(HubIcons.handyman_rounded,
                            color: theme.primaryColor, size: 18),
                        const SizedBox(width: 8),
                        Text("HERRAMIENTAS LOCALES",
                            style: TextStyle(
                                color: theme.textColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 12.5,
                                letterSpacing: 1.0)),
                      ],
                    ),
                    IconButton(
                      icon: Icon(HubIcons.close_rounded,
                          color: theme.subtitleColor, size: 18),
                      onPressed: () => Navigator.pop(context),
                    )
                  ],
                ),
                const SizedBox(height: 12),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 2,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                  childAspectRatio: 2.2,
                  children: [
                    _buildToolTile(
                      theme: theme,
                      title: "Cámara OCR",
                      subtitle: "Capturar -> IA",
                      icon: HubIcons.photo_camera_rounded,
                      color: const Color(0xFFFF0055),
                      onTap: () {
                        Navigator.pop(context);
                        _tomarFotoYAnalizarIA(source: ImageSource.camera);
                      },
                    ),
                    _buildToolTile(
                      theme: theme,
                      title: "Galería OCR",
                      subtitle: "Imagen -> IA",
                      icon: HubIcons.image_rounded,
                      color: const Color(0xFF00B4D8),
                      onTap: () {
                        Navigator.pop(context);
                        _tomarFotoYAnalizarIA(source: ImageSource.gallery);
                      },
                    ),
                    _buildToolTile(
                      theme: theme,
                      title: "Resumidor RAG",
                      subtitle: "Inyectar .txt / .pdf",
                      icon: HubIcons.description_rounded,
                      color: const Color(0xFF9D4EDD),
                      onTap: () {
                        Navigator.pop(context);
                        _ejecutarResumidorRagLocal();
                      },
                    ),
                    _buildToolTile(
                      theme: theme,
                      title: "Cajón Dev",
                      subtitle: "JSON & Código",
                      icon: HubIcons.code_rounded,
                      color: const Color(0xFF2ECC71),
                      onTap: () {
                        Navigator.pop(context);
                        _mostrarCajonUtilidadesDev();
                      },
                    ),
                    _buildToolTile(
                      theme: theme,
                      title: "Voz de Vantablack Hub",
                      subtitle: HubTtsService.instance.isEnabled
                          ? "Activada"
                          : "Silenciada",
                      icon: HubTtsService.instance.isEnabled
                          ? HubIcons.volume_up_rounded
                          : HubIcons.volume_off_rounded,
                      color: const Color(0xFF00E5FF),
                      onTap: () {
                        Navigator.pop(context);
                        setState(() {
                          HubTtsService.instance.toggleEnabled();
                        });
                      },
                    ),
                    _buildToolTile(
                      theme: theme,
                      title: "Widget Zorrito",
                      subtitle: "Fijar en la pantalla de inicio",
                      icon: HubIcons.auto_awesome_rounded,
                      color: const Color(0xFFFF9F5A),
                      onTap: () {
                        Navigator.pop(context);
                        _agregarWidgetZorrito();
                      },
                    ),
                    _buildToolTile(
                      theme: theme,
                      title: "Imágenes",
                      subtitle: "Z dibuja en local",
                      icon: HubIcons.image_rounded,
                      color: const Color(0xFFB388FF),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (context) => ImageStudioScreen(
                              theme: _currentThemeStyle,
                              threads: DeviceProfile.instance.llmThreads,
                              translate: _imagePromptFromIdea,
                            ),
                          ),
                        );
                      },
                    ),
                    _buildToolTile(
                      theme: theme,
                      title: "Modo Live",
                      subtitle: "Voz Continua IA",
                      icon: HubIcons.graphic_eq_rounded,
                      color: const Color(0xFF00E5FF),
                      onTap: () {
                        Navigator.pop(context);
                        Navigator.of(context).push(
                          CupertinoPageRoute(
                            builder: (context) => _buildLiveScreen(),
                          ),
                        );
                      },
                    ),
                    _buildToolTile(
                      theme: theme,
                      title: "Modelos GGUF",
                      subtitle: "Gestionar",
                      icon: HubIcons.cloud_download_rounded,
                      color: const Color(0xFFFF9500),
                      onTap: () {
                        Navigator.pop(context);
                        _mostrarModalModelos();
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildToolTile({
    required AppThemeData theme,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return AppleGlassPill(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      borderRadius: 16,
      borderColor: color.withValues(alpha: 0.35),
      backgroundColor: const Color(0xFF181A24).withValues(alpha: 0.65),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
              border:
                  Border.all(color: color.withValues(alpha: 0.30), width: 0.8),
            ),
            child: Icon(icon, color: color, size: 16),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        color: theme.textColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 11.5)),
                Text(subtitle,
                    style: TextStyle(color: theme.subtitleColor, fontSize: 9.5),
                    overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- OCR Y RAG ISOLATE HELPERS ---
  Future<void> _tomarFotoYAnalizarIA({required ImageSource source}) async {
    try {
      final picker = ImagePicker();
      final pickedFile = await picker.pickImage(source: source);
      if (pickedFile == null) return;

      final inputImage = InputImage.fromFilePath(pickedFile.path);
      final textRecognizer =
          TextRecognizer(script: TextRecognitionScript.latin);
      final RecognizedText recognizedText =
          await textRecognizer.processImage(inputImage);
      await textRecognizer.close();

      final textoDetectado = recognizedText.text.trim();
      if (textoDetectado.isEmpty) {
        if (mounted) {
          _mostrarModalErrorWindowsXP(
              "No se detectó texto legible en la imagen.");
        }
        return;
      }

      _chatController.text =
          "Analiza el siguiente texto extraído mediante OCR:\n\n$textoDetectado";
      _procesarMensajeLocal();
    } catch (e) {
      if (mounted) {
        _mostrarModalErrorWindowsXP("Error en módulo OCR: $e");
      }
    }
  }

  Future<void> _ejecutarResumidorRagLocal() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'pdf', 'md', 'json'],
      );

      if (result == null ||
          result.files.isEmpty ||
          result.files.first.path == null) return;

      final path = result.files.first.path!;
      final extension = path.split('.').last.toLowerCase();
      String contenidoExtraido = "";

      if (extension == 'pdf') {
        final bytes = await File(path).readAsBytes();
        final PdfDocument document = PdfDocument(inputBytes: bytes);
        final PdfTextExtractor extractor = PdfTextExtractor(document);
        contenidoExtraido = extractor.extractText();
        document.dispose();
      } else {
        contenidoExtraido = await File(path).readAsString();
      }

      if (contenidoExtraido.trim().isEmpty) {
        if (mounted) {
          _mostrarModalErrorWindowsXP("El archivo seleccionado está vacío.");
        }
        return;
      }

      final fragmento = contenidoExtraido.length > 2000
          ? "${contenidoExtraido.substring(0, 2000)}...\n[Truncado para límite de contexto]"
          : contenidoExtraido;

      _chatController.text =
          "Documento inyectado vía RAG (${path.split('/').last}):\n\n$fragmento\n\nPor favor analiza y resume este contenido.";
      _procesarMensajeLocal();
    } catch (e) {
      if (mounted) {
        _mostrarModalErrorWindowsXP("Error al procesar documento RAG: $e");
      }
    }
  }

  void _mostrarCajonUtilidadesDev() {
    final theme = AppThemeConfig.getTheme(_currentThemeStyle);
    final textEditController = TextEditingController();

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF141721),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Icon(HubIcons.code_rounded, color: theme.primaryColor),
              const SizedBox(width: 8),
              Text("Cajón Dev: Formateador",
                  style: TextStyle(color: theme.textColor, fontSize: 14)),
            ],
          ),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: textEditController,
                  maxLines: 8,
                  style: TextStyle(
                      color: theme.textColor,
                      fontSize: 11.5,
                      fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    hintText: "Pega JSON o código aquí...",
                    hintStyle: TextStyle(color: theme.subtitleColor),
                    filled: true,
                    fillColor: const Color(0xFF1B1D27),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: theme.primaryColor),
                        onPressed: () {
                          try {
                            final obj = jsonDecode(textEditController.text);
                            const encoder = JsonEncoder.withIndent('  ');
                            textEditController.text = encoder.convert(obj);
                          } catch (_) {}
                        },
                        child: const Text("Formatear JSON",
                            style: TextStyle(
                                color: Colors.black,
                                fontSize: 11,
                                fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                            backgroundColor: theme.secondaryColor),
                        onPressed: () {
                          _chatController.text =
                              "Analiza el siguiente código y optimízalo:\n\n```\n${textEditController.text}\n```";
                          Navigator.pop(context);
                          _procesarMensajeLocal();
                        },
                        child: const Text("Enviar a Vantablack Hub",
                            style: TextStyle(
                                color: Colors.black,
                                fontSize: 11,
                                fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _mostrarModalErrorWindowsXP(String mensaje,
      {String titulo = "Error crítico - Vantablack Hub"}) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: WindowsXPErrorDialog(
          titulo: titulo,
          mensaje: mensaje,
        ),
      ),
    );
  }

  // --- ESTRUCTURA PRINCIPAL BUILD ---
  @override
  Widget build(BuildContext context) {
    final theme = AppThemeConfig.getTheme(_currentThemeStyle);
    final colors = ChatColors.of(theme);
    final mediaQuery = MediaQuery.of(context);
    final isLandscapeScreen = mediaQuery.orientation == Orientation.landscape;
    final isWideScreen = mediaQuery.size.width >= 640;
    final shouldShowDrawer = !isLandscapeScreen && !isWideScreen;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      backgroundColor: colors.background,
      drawer: shouldShowDrawer
          ? Drawer(
              backgroundColor: Color.lerp(colors.background, colors.text, 0.03),
              shape: const RoundedRectangleBorder(),
              child: SafeArea(
                child: _buildSidebarContent(theme, colors, isDrawer: true),
              ),
            )
          : null,
      body: DynamicMulticolorBackground(
        customAccentColor: _customAccentColor,
        customBgImagePath: _customBgImagePath,
        opacity: 0.45,
        child: RepaintBoundary(
          key: _repaintBoundaryKey,
          child: SafeArea(
            child: OrientationBuilder(
              builder: (context, orientation) {
                final isLandscape = orientation == Orientation.landscape;
                return LayoutBuilder(
                  builder: (context, constraints) {
                    final useTwoColumns =
                        isLandscape || constraints.maxWidth >= 640;

                    if (useTwoColumns) {
                      return Row(
                        children: [
                          Container(
                            width: 270,
                            decoration: BoxDecoration(
                              color: Color.lerp(
                                  colors.background, colors.text, 0.03),
                              border: Border(
                                  right: BorderSide(
                                      color: colors.divider, width: 0.6)),
                            ),
                            child: _buildSidebarContent(theme, colors),
                          ),
                          Expanded(
                            child: _buildChatArea(theme, colors,
                                showMenuButton: false,
                                constraints: constraints),
                          ),
                        ],
                      );
                    }

                    return _buildChatArea(theme, colors,
                        showMenuButton: true, constraints: constraints);
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // --- BARRA LATERAL ESTILO CLAUDE ---
  Widget _buildSidebarContent(AppThemeData theme, ChatColors colors,
      {bool isDrawer = false}) {
    void closeDrawer() {
      if (isDrawer) Navigator.of(context).pop();
    }

    final downloadedModels =
        _modelosDisponibles.where((m) => m.isDownloaded).length;

    // Una sola vista desplazable: en horizontal con el teclado abierto no cabe todo.
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          closeDrawer();
                          _mostrarModalHubStatus(context);
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              HubMark(colors: colors, size: 22),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text('Vantablack Hub',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                        color: colors.text,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.3)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (isDrawer)
                      IconButton(
                        tooltip: 'Cerrar',
                        icon: Icon(HubIcons.close_rounded,
                            color: colors.muted, size: 20),
                        onPressed: closeDrawer,
                      ),
                  ],
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Material(
                  color: colors.surfaceHigh,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      closeDrawer();
                      _crearNuevaInstanciaLocal(_activeThread.iaModel);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      child: Row(
                        children: [
                          Icon(HubIcons.edit_square,
                              size: 18, color: colors.text),
                          const SizedBox(width: 10),
                          Text('Nuevo chat',
                              style: TextStyle(
                                  color: colors.text,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                child: Text('Recientes',
                    style: TextStyle(
                        color: colors.muted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          sliver: SliverList.builder(
            itemCount: _threads.length,
            itemBuilder: (context, index) {
              final thread = _threads[index];
              final isSelected = thread.id == _activeThread.id;
              return Material(
                color: isSelected ? colors.surfaceHigh : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () {
                    setState(() => _activeThreadId = thread.id);
                    closeDrawer();
                  },
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12, top: 2, bottom: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            thread.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isSelected
                                  ? colors.text
                                  : colors.text.withValues(alpha: 0.78),
                              fontSize: 14,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                        if (isSelected && _threads.length > 1)
                          IconButton(
                            tooltip: 'Borrar chat',
                            icon: Icon(HubIcons.delete_outline_rounded,
                                size: 18, color: colors.muted),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _borrarThread(thread.id),
                          )
                        else
                          const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Divider(height: 1, color: colors.divider),
              const SizedBox(height: 6),
              _sidebarItem(colors, HubIcons.memory_rounded, 'Modelos',
                  trailing: '$downloadedModels/${_modelosDisponibles.length}',
                  onTap: () {
                closeDrawer();
                _mostrarModalModelos();
              }),
              _sidebarItem(colors, HubIcons.hub_rounded, 'Orquestador',
                  onTap: () {
                closeDrawer();
                showOrchestratorSheet(
                  context,
                  theme,
                  models: _modelosDisponibles,
                  totalRamGb: _totalRamGb,
                  onDownload: (model) => _descargarModeloLlmNativamente(
                      _activeThread,
                      model: model),
                );
              }),
              _sidebarItem(
                  colors, HubIcons.graphic_eq_rounded, 'Voz de Vantablack Hub',
                  onTap: () {
                closeDrawer();
                showVoiceSettingsSheet(context, theme);
              }),
              _sidebarItem(colors, HubIcons.palette_outlined, 'Tema',
                  onTap: () {
                closeDrawer();
                mostrarSelectorTemasModal(context, _currentThemeStyle,
                    (newTheme) {
                  setState(() => _currentThemeStyle = newTheme);
                  widget.onThemeChanged(newTheme);
                });
              }),
              _sidebarItem(colors, HubIcons.tune_rounded, 'Ajustes', onTap: () {
                closeDrawer();
                _mostrarModalAjustesTelemetria();
              }),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 15,
                      backgroundColor: colors.accent.withValues(alpha: 0.22),
                      child: Text(
                        widget.username.isNotEmpty
                            ? widget.username[0].toUpperCase()
                            : 'U',
                        style: TextStyle(
                            fontSize: 13,
                            color: colors.accent,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.username,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: colors.text,
                            fontSize: 14,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sidebarItem(ChatColors colors, IconData icon, String label,
      {String? trailing, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
        child: Row(
          children: [
            Icon(icon, size: 19, color: colors.muted),
            const SizedBox(width: 12),
            Expanded(
                child: Text(label,
                    style: TextStyle(color: colors.text, fontSize: 14))),
            if (trailing != null)
              Text(trailing,
                  style: TextStyle(color: colors.muted, fontSize: 12.5)),
          ],
        ),
      ),
    );
  }

  // --- ENCABEZADO MINIMALISTA ---
  Widget _buildHeader(AppThemeData theme, ChatColors colors,
      {required bool showMenuButton}) {
    final activeModelName = _getNomModel(_activeThread.iaModel);
    final isStudent = _currentMode == CoreMode.estudiante;

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Row(
        children: [
          if (showMenuButton)
            Builder(
              builder: (scaffoldContext) => IconButton(
                tooltip: 'Menú',
                icon: Icon(HubIcons.menu_rounded, color: colors.text),
                onPressed: () => Scaffold.of(scaffoldContext).openDrawer(),
              ),
            )
          else
            const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _mostrarModalModelos,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Vantablack Hub',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  color: colors.text,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w600)),
                          Text(
                            _descargandoModelo
                                ? 'Descargando $_descargandoNombre ${(_progresoModelo * 100).toStringAsFixed(0)} %'
                                : (_isEngineInitializing
                                    ? 'Cargando $activeModelName…'
                                    : activeModelName),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                TextStyle(color: colors.muted, fontSize: 11.5),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(HubIcons.keyboard_arrow_down_rounded,
                        size: 20, color: colors.muted),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: isStudent
                ? 'Modo Estudiante (toca para Normal)'
                : 'Modo Normal (toca para Estudiante)',
            icon: Icon(
                isStudent ? HubIcons.school_rounded : HubIcons.bolt_rounded,
                color: isStudent ? colors.accentSecondary : colors.muted),
            onPressed: () => setState(() => _currentMode =
                isStudent ? CoreMode.normal : CoreMode.estudiante),
          ),
          IconButton(
            tooltip: 'Modo Live (voz continua)',
            icon: Icon(HubIcons.graphic_eq_rounded, color: colors.muted),
            onPressed: () {
              Navigator.of(context).push(
                CupertinoPageRoute(
                  builder: (context) => _buildLiveScreen(),
                ),
              );
            },
          ),
          IconButton(
            tooltip: 'Nuevo chat',
            icon: Icon(HubIcons.edit_square, color: colors.muted, size: 21),
            onPressed: () => _crearNuevaInstanciaLocal(_activeThread.iaModel),
          ),
        ],
      ),
    );
  }

  // --- ÁREA DE CHAT ---
  Widget _buildChatArea(
    AppThemeData theme,
    ChatColors colors, {
    required bool showMenuButton,
    required BoxConstraints constraints,
  }) {
    final messages = _activeThread.messages;
    final isEmptyChat = !messages.any((m) => m["sender"] != "system");
    final contentWidth =
        constraints.maxWidth > 760 ? 720.0 : constraints.maxWidth;

    return Column(
      children: [
        _buildHeader(theme, colors, showMenuButton: showMenuButton),
        if (_descargandoModelo || _descargandoOta)
          LinearProgressIndicator(
            value: _descargandoModelo ? _progresoModelo : _progresoOta,
            minHeight: 2,
            color: colors.accent,
            backgroundColor: Colors.transparent,
          ),
        Expanded(
          child: Center(
            child: SizedBox(
              width: contentWidth,
              child: isEmptyChat
                  ? EmptyChatView(
                      username: widget.username,
                      colors: colors,
                      isEngineInitializing: _isEngineInitializing,
                      onSuggestion: (prompt) {
                        if (!_isGenerating) _procesarMensajeLocal(prompt);
                      },
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                      itemCount: messages.length,
                      itemBuilder: (context, index) {
                        final msg = messages[index];
                        if (msg["sender"] == "system")
                          return const SizedBox.shrink();
                        return _buildMessage(msg, colors, contentWidth,
                            isLast: index == messages.length - 1);
                      },
                    ),
            ),
          ),
        ),
        Center(
          child: SizedBox(
            width: contentWidth,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              child: ChatComposer(
                controller: _chatController,
                colors: colors,
                isGenerating: _isGenerating,
                isListening: _isListening,
                onSend: () => _procesarMensajeLocal(),
                onStop: _detenerGeneracion,
                onMic: _toggleListening,
                onAttach: () => _mostrarModalToolbox(context),
                webMode: OrchestratorSettings.instance.webSearch,
                onWebTap: () async {
                  await OrchestratorSettings.instance.cycleWebSearch();
                  if (!mounted) return;
                  final mode = OrchestratorSettings.instance.webSearch;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(SnackBar(
                        content: Text(
                            'Búsqueda en internet: ${mode.label}. ${mode.description}'),
                        duration: const Duration(seconds: 2)));
                },
                forcedRole: _forcedRole,
                onRoleTap: () => showRolePicker(context, theme, _forcedRole,
                    (role) => setState(() => _forcedRole = role)),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMessage(
      Map<String, String> msg, ChatColors colors, double contentWidth,
      {required bool isLast}) {
    final text = HubPersona.cleanEmotionTags(msg["text"] ?? '');

    if (msg["sender"] == "user") {
      return UserMessageBubble(
          text: text, colors: colors, maxWidth: contentWidth * 0.82);
    }

    // Solo la última respuesta escucha el streaming: el resto de la lista no se redibuja por token.
    if (_isGenerating && isLast) {
      return AnimatedBuilder(
        animation: Listenable.merge([_currentStreamingMessage, _runStatus]),
        builder: (context, _) {
          final st = _runStatus.value;
          final streaming = _currentStreamingMessage.value;
          return AssistantMessageView(
            text: HubPersona.cleanEmotionTags(
                streaming.isNotEmpty ? streaming : text),
            colors: colors,
            isStreaming: true,
            role: st.role,
            modelName: st.modelName,
            sources: st.sources,
            status: st.step,
            isThinking: st.thinking,
            onOpenSource: _abrirFuente,
          );
        },
      );
    }

    // Los mensajes de error de versiones anteriores empezaban con "⚠️".
    final isLegacyError = text.startsWith("⚠️");
    if (msg["error"] == "1" || isLegacyError) {
      return ChatErrorCard(
        message: isLegacyError
            ? "Vantablack Hub no pudo responder este mensaje."
            : text,
        colors: colors,
        onRetry: isLast && !_isGenerating ? _reintentarUltimoMensaje : null,
      );
    }

    final role = AgentRoleInfo.fromName(msg["role"]);
    final suggested = ModelCatalog.byId(_modelosDisponibles, msg["suggest"]);
    final suggestion = (suggested != null &&
            !suggested.isDownloaded &&
            role != null)
        ? "Para ${role.label.toLowerCase()}, instala ${suggested.name} (${suggested.size}) y responderé mucho mejor."
        : null;

    return AssistantMessageView(
      text: text,
      colors: colors,
      role: role,
      modelName: msg["model"],
      sources: WebSource.decodeList(msg["sources"]),
      webError: msg["webError"],
      suggestion: suggestion,
      onSuggestionTap: _mostrarModalModelos,
      onOpenSource: _abrirFuente,
      onSpeak: () =>
          HubTtsService.instance.speakWithEmotion(text, _currentHubEmotion),
    );
  }

  /// Abre una fuente en el navegador; si no se puede, copia el enlace.
  Future<void> _abrirFuente(WebSource source) async {
    final uri = Uri.tryParse(source.url);
    var opened = false;
    if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
      try {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!opened && mounted) {
      await Clipboard.setData(ClipboardData(text: source.url));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content:
                  Text('No pude abrir el enlace; lo copié al portapapeles.'),
              duration: Duration(seconds: 2)),
        );
      }
    }
  }

  /// Quita la respuesta fallida y vuelve a enviar el último mensaje del usuario.
  void _reintentarUltimoMensaje() {
    final messages = _activeThread.messages;
    final lastUser = messages.lastIndexWhere((m) => m["sender"] == "user");
    if (lastUser < 0) return;
    final prompt = messages[lastUser]["text"] ?? "";
    setState(() => messages.removeRange(lastUser, messages.length));
    _procesarMensajeLocal(prompt);
  }
}

/// Estado visible de la respuesta en curso: pasos del orquestador y fuentes encontradas.
class _RunStatus {
  final String step;
  final AgentRole? role;
  final String? modelName;
  final bool thinking;
  final List<WebSource> sources;

  const _RunStatus(
      {this.step = '',
      this.role,
      this.modelName,
      this.thinking = false,
      this.sources = const []});

  _RunStatus copyWith(
          {String? step,
          AgentRole? role,
          String? modelName,
          bool? thinking,
          List<WebSource>? sources}) =>
      _RunStatus(
        step: step ?? this.step,
        role: role ?? this.role,
        modelName: modelName ?? this.modelName,
        thinking: thinking ?? this.thinking,
        sources: sources ?? this.sources,
      );
}
