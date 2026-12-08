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

  String _selectedModel = 'gpt-6-luna';
  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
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
    super.dispose();
  }

  Future<void> _loadSettings() async {
    try {
      final values = await Future.wait([
        _storage.read(key: _baseUrlKey),
        _storage.read(key: _apiKeyKey),
        _storage.read(key: _modelKey),
      ]);
      if (!mounted) return;
      _baseUrlController.text =
          values[0] ?? 'https://xerosharc.site/v1';
      _apiKeyController.text = values[1] ?? '';
      final savedМодель = values[2];
      if (savedМодель != null && _models.contains(savedМодель)) {
        _selectedModel = savedМодель;
      }
    } catch (_) {
      if (mounted) {
        _setStatus('Не удалось прочитать защищённые настройки устройства.', false);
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
      _setStatus('Сначала введите API-ключ.', false);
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
      if (!mounted) return;
      _setStatus('Настройки надёжно сохранены на устройстве.', true);
    } catch (_) {
      if (mounted) _setStatus('Не удалось безопасно сохранить настройки.', false);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testConnection() async {
    final key = _apiKeyController.text.trim();
    if (key.isEmpty) {
      _setStatus('Сначала введите API-ключ.', false);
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
        if (mounted) _setStatus('Ошибка подключения: $detail', false);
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
          _setStatus('Сервер ответил, но список моделей распознать не удалось.', false);
        } else if (!models.contains(_selectedModel)) {
          _setStatus(
            'Подключено. Найдено моделей: ${models.length}, но $_selectedModel отсутствует в списке.',
            true,
          );
        } else {
          _setStatus(
            'Подключено. Найдено моделей: ${models.length}; $_selectedModel доступна.',
            true,
          );
        }
      }
    } catch (error) {
      if (mounted) {
        _setStatus('Ошибка подключения: ${error.runtimeType}. Проверьте сеть и адрес.', false);
      }
    } finally {
      if (mounted) setState(() => _testing = false);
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
        title: Text(isRussian ? 'Провайдер ИИ' : 'AI provider'),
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
                  const Text(
                    'Адрес шлюза',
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
                  const Text(
                    'API-ключ',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _apiKeyController,
                    obscureText: _obscureKey,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      hintText: 'Вставьте личный API-ключ',
                      border: const OutlineInputBorder(),
                      suffixIcon: IconButton(
                        tooltip: _obscureKey ? 'Показать ключ' : 'Скрыть ключ',
                        onPressed: () =>
                            setState(() => _obscureKey = !_obscureKey),
                        icon: Icon(_obscureKey
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Модель',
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
                    label: Text(_testing ? 'Проверка…' : 'Проверить подключение'),
                  ),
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
                    label: Text(_saving ? 'Сохранение…' : 'Сохранить настройки'),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Ключ хранится в защищённом хранилище Android и не попадает в репозиторий GitHub. В этой тестовой сборке запросы отправляются напрямую к указанному шлюзу.',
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
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.hub_outlined, color: Color(0xFFB39BFF)),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Шлюз XEROSHARC',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 5),
                Text(
                  'Укажите совместимый API-адрес, выберите модель и проверьте доступ к каталогу моделей.',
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
