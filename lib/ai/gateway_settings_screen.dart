import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../app_locale.dart';

class GatewaySettingsScreen extends StatefulWidget {
  const GatewaySettingsScreen({super.key});

  @override
  State<GatewaySettingsScreen> createState() => _GatewaySettingsScreenState();
}

class _GatewaySettingsScreenState extends State<GatewaySettingsScreen> {
  static const _storage = FlutterSecureStorage();
  static const _baseUrlKey = 'ai_gateway_base_url';
  static const _apiKeyKey = 'ai_gateway_api_key';
  static const _modelKey = 'ai_gateway_model';
  static const _transcriptionModelKey = 'ai_transcription_model';

  static const _models = <String>[
    'gpt-6-luna',
    'gpt-6-sol',
    'gpt-6-astra',
    'gpt-6.1-sol',
    'gpt-6.1-terra',
    'gpt-6.2-sol',
    'gpt-6.2-astra',
    'gpt-5.6-luna',
    'gpt-5.6-sol',
    'gpt-5.6-terra',
    'gpt-5.5',
    'gpt-5.5-pro',
    'claude-haiku-5-5',
    'claude-sonnet-5-5',
    'claude-sonnet-5',
    'claude-opus-5-5',
  ];

  final _baseUrlController =
      TextEditingController(text: 'https://xerosharc.site/v1');
  final _apiKeyController = TextEditingController();
  final _transcriptionModelController = TextEditingController(text: 'whisper-1');

  String _selectedModel = 'gpt-6-luna';
  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
  bool _modelTesting = false;
  String? _modelReply;
  bool _obscureKey = true;
  String? _status;
  bool? _connectionOk;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  @override
  void dispose() {
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _transcriptionModelController.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final values = await Future.wait([
        _storage.read(key: _baseUrlKey),
        _storage.read(key: _apiKeyKey),
        _storage.read(key: _modelKey),
        _storage.read(key: _transcriptionModelKey),
      ]);
      if (!mounted) return;
      _baseUrlController.text =
          values[0] ?? 'https://xerosharc.site/v1';
      _apiKeyController.text = values[1] ?? '';
      _transcriptionModelController.text = values[3] ?? 'whisper-1';
      final savedModel = values[2];
      if (savedModel != null && _models.contains(savedModel)) {
        _selectedModel = savedModel;
      }
    } catch (_) {
      if (mounted) {
        _setStatus(AppLocale.text('Не удалось прочитать защищённые настройки устройства.', 'Could not read secure settings on this device.'), false);
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _normalizedBaseUrl() {
    var value = _baseUrlController.text.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    if (value.endsWith('/v1')) return value;
    return '$value/v1';
  }

  Future<void> _saveSettings() async {
    final key = _apiKeyController.text.trim();
    if (key.isEmpty) {
      _setStatus(AppLocale.text('Сначала введите API-ключ.', 'Enter your API key first.'), false);
      return;
    }

    setState(() {
      _saving = true;
      _status = null;
      _connectionOk = null;
    });

    try {
      await _storage.write(key: _baseUrlKey, value: _normalizedBaseUrl());
      await _storage.write(key: _apiKeyKey, value: key);
      await _storage.write(key: _modelKey, value: _selectedModel);
      await _storage.write(key: _transcriptionModelKey, value: _transcriptionModelController.text.trim().isEmpty ? 'whisper-1' : _transcriptionModelController.text.trim());
      if (!mounted) return;
      _setStatus(AppLocale.text('Настройки надёжно сохранены на устройстве.', 'Settings saved securely on this device.'), true);
    } catch (_) {
      if (mounted) _setStatus(AppLocale.text('Не удалось безопасно сохранить настройки.', 'Could not save settings securely.'), false);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testConnection() async {
    final key = _apiKeyController.text.trim();
    if (key.isEmpty) {
      _setStatus(AppLocale.text('Сначала введите API-ключ.', 'Enter your API key first.'), false);
      return;
    }

    setState(() {
      _testing = true;
      _status = null;
      _connectionOk = null;
    });

    try {
      final response = await http
          .get(
            Uri.parse('${_normalizedBaseUrl()}/models'),
            headers: {'Authorization': 'Bearer $key'},
          )
          .timeout(const Duration(seconds: 25));

      if (response.statusCode != 200) {
        var detail = 'HTTP ${response.statusCode}';
        try {
          final body = jsonDecode(response.body);
          if (body is Map && body['error'] is Map) {
            detail = body['error']['message']?.toString() ?? detail;
          }
        } catch (_) {
          // Keep the HTTP status when the gateway does not return JSON.
        }
        if (mounted) _setStatus(AppLocale.text('Ошибка подключения: $detail', 'Connection failed: $detail'), false);
        return;
      }

      final decoded = jsonDecode(response.body);
      final data = decoded is Map ? decoded['data'] : null;
      final models = data is List
          ? data
              .whereType<Map>()
              .map((item) => item['id']?.toString())
              .whereType<String>()
              .toSet()
          : <String>{};

      if (mounted) {
        if (models.isEmpty) {
          _setStatus(AppLocale.text('Сервер ответил, но список моделей распознать не удалось.', 'Server responded, but its model list was not recognized.'), false);
        } else if (!models.contains(_selectedModel)) {
          _setStatus(
            AppLocale.text('Подключено. Найдено моделей: ${models.length}, но $_selectedModel отсутствует в списке.', 'Connected. ${models.length} models found, but $_selectedModel is not in the list.'),
            true,
          );
        } else {
          _setStatus(
            AppLocale.text('Подключено. Найдено моделей: ${models.length}; $_selectedModel доступна.', 'Connected. ${models.length} models found; $_selectedModel is available.'),
            true,
          );
        }
      }
    } catch (error) {
      if (mounted) {
        _setStatus(AppLocale.text('Ошибка подключения: ${error.runtimeType}. Проверьте сеть и адрес.', 'Connection error: ${error.runtimeType}. Check your network and URL.'), false);
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _testModel() async {
    final key = _apiKeyController.text.trim();
    if (key.isEmpty) {
      _setStatus(AppLocale.text('Сначала введите API-ключ.', 'Enter your API key first.'), false);
      return;
    }

    setState(() {
      _modelTesting = true;
      _modelReply = null;
      _status = null;
      _connectionOk = null;
    });

    try {
      final response = await http
          .post(
            Uri.parse('${_normalizedBaseUrl()}/chat/completions'),
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': _selectedModel,
              'messages': [
                {
                  'role': 'user',
                  'content': 'Ответь одним словом: OK. Reply with one word: OK.',
                },
              ],
              'max_tokens': 32,
            }),
          )
          .timeout(const Duration(seconds: 45));

      final decoded = jsonDecode(response.body);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        var detail = 'HTTP ${response.statusCode}';
        if (decoded is Map && decoded['error'] is Map) {
          detail = decoded['error']['message']?.toString() ?? detail;
        }
        if (mounted) {
          _setStatus(
            AppLocale.text('Запрос к модели завершился ошибкой: $detail', 'Model request failed: $detail'),
            false,
          );
        }
        return;
      }

      String? answer;
      if (decoded is Map && decoded['choices'] is List) {
        final choices = decoded['choices'] as List;
        if (choices.isNotEmpty && choices.first is Map) {
          final message = (choices.first as Map)['message'];
          if (message is Map) {
            final content = message['content'];
            if (content is String) {
              answer = content.trim();
            } else if (content is List) {
              answer = content
                  .whereType<Map>()
                  .map((part) => part['text']?.toString() ?? '')
                  .where((part) => part.isNotEmpty)
                  .join('\n')
                  .trim();
            }
          }
        }
      }

      if (answer == null || answer.isEmpty) {
        if (mounted) {
          _setStatus(
            AppLocale.text('Сервер ответил, но текст ответа модели не распознан.', 'The server responded, but the model reply could not be read.'),
            false,
          );
        }
        return;
      }

      if (mounted) {
        setState(() {
          _modelReply = answer;
          _status = AppLocale.text(
            'Модель $_selectedModel ответила успешно.',
            'Model $_selectedModel responded successfully.',
          );
          _connectionOk = true;
        });
      }
    } catch (error) {
      if (mounted) {
        _setStatus(
          AppLocale.text('Ошибка запроса: ${error.runtimeType}. Проверьте шлюз и сеть.', 'Request error: ${error.runtimeType}. Check the gateway and network.'),
          false,
        );
      }
    } finally {
      if (mounted) setState(() => _modelTesting = false);
    }
  }

  void _setStatus(String message, bool success) {
    setState(() {
      _status = message;
      _connectionOk = success;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: AppLocale.isRussian,
      builder: (context, isRussian, _) => Scaffold(
      appBar: AppBar(
        title: Text(AppLocale.text('Провайдер ИИ', 'AI provider')),
        actions: [
          IconButton(
            tooltip: isRussian ? 'Switch to English' : 'Переключить на русский',
            onPressed: AppLocale.toggle,
            icon: const Icon(Icons.language_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                children: [
                  const _InfoCard(),
                  const SizedBox(height: 22),
                  Text(
                    AppLocale.text('Адрес шлюза', 'Gateway URL'),
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _baseUrlController,
                    keyboardType: TextInputType.url,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      hintText: 'https://example.com/v1',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    AppLocale.text('API-ключ', 'API key'),
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _apiKeyController,
                    obscureText: _obscureKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      hintText: AppLocale.text('Вставьте личный API-ключ', 'Paste your private key'),
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: _obscureKey ? AppLocale.text('Показать ключ', 'Show key') : AppLocale.text('Скрыть ключ', 'Hide key'),
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                        icon: Icon(_obscureKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(AppLocale.text('Модель распознавания речи', 'Speech recognition model'), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  TextField(controller: _transcriptionModelController, autocorrect: false, decoration: const InputDecoration(hintText: 'whisper-1', helperText: 'OpenAI-compatible /audio/transcriptions endpoint', border: OutlineInputBorder())),
                  const SizedBox(height: 18),
                  Text(
                    AppLocale.text('Модель', 'Model'),
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: _selectedModel,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                    ),
                    items: _models
                        .map((model) => DropdownMenuItem(
                              value: model,
                              child: Text(model),
                            ))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _selectedModel = value);
                      }
                    },
                  ),
                  const SizedBox(height: 22),
                  if (_status != null) ...[
                    Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: (_connectionOk == true
                                ? const Color(0xFF55D6B0)
                                : const Color(0xFFFF7777))
                            .withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: (_connectionOk == true
                                  ? const Color(0xFF55D6B0)
                                  : const Color(0xFFFF7777))
                              .withValues(alpha: 0.35),
                        ),
                      ),
                      child: Text(_status!),
                    ),
                    const SizedBox(height: 16),
                  ],
                  FilledButton.icon(
                    onPressed: _testing ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering_rounded),
                    label: Text(_testing ? AppLocale.text('Проверка…', 'Checking…') : AppLocale.text('Проверить подключение', 'Check connection')),
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: _modelTesting ? null : _testModel,
                    icon: _modelTesting
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.psychology_alt_rounded),
                    label: Text(_modelTesting
                        ? AppLocale.text('Запрос к модели…', 'Testing model…')
                        : AppLocale.text('Проверить модель', 'Test model')),
                  ),
                  if (_modelReply != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF55D6B0).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFF55D6B0).withValues(alpha: 0.3),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            AppLocale.text('Ответ модели', 'Model response'),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          SelectableText(_modelReply!),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _saveSettings,
                    icon: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.lock_outline_rounded),
                    label: Text(_saving ? AppLocale.text('Сохранение…', 'Saving…') : AppLocale.text('Сохранить настройки', 'Save settings')),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    AppLocale.text('Ключ хранится в защищённом хранилище Android и не попадает в репозиторий GitHub. В этой тестовой сборке запросы отправляются напрямую к указанному шлюзу.', 'The key is stored in Android secure storage and is not written to the GitHub repository. Requests from this personal test build go directly to the configured gateway.'),
                    style: TextStyle(
                      color: Colors.white54,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF9B7BFF).withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF9B7BFF).withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.hub_outlined, color: Color(0xFFB39BFF)),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocale.text('Шлюз XEROSHARC', 'XEROSHARC gateway'),
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 5),
                Text(
                  AppLocale.text('Укажите совместимый API-адрес, выберите модель и проверьте доступ к каталогу моделей.', 'Configure the compatible API endpoint, choose a model, then test access to the model catalog.'),
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
