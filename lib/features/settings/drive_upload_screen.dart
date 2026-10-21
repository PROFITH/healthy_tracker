// lib/features/settings/drive_upload_screen.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/export/drive_upload.dart';
import '../forms/eating/barcode_scanner_modal.dart';

/// «Envío a Google Drive»: la dirección del script del estudio y su clave.
/// Con ellas, cada vez que se abre la app el móvil envía a la carpeta de
/// Drive lo que aún no ha salido de él, y ⟳ envía ahí en lugar de a REDCap.
/// Devuelve true al guardar o quitar.
class DriveUploadScreen extends StatefulWidget {
  const DriveUploadScreen({super.key});

  @override
  State<DriveUploadScreen> createState() => _DriveUploadScreenState();
}

class _DriveUploadScreenState extends State<DriveUploadScreen> {
  DriveUploadSettings get _settings => DriveUploadSettings.instance;

  late final TextEditingController _urlController = TextEditingController(text: _settings.url);
  late final TextEditingController _keyController = TextEditingController(text: _settings.key);
  bool _showKey = false;
  bool _checking = false;

  /// Resultado de «Probar envío» con la dirección y la clave de ahora.
  String? _ok;
  DriveUploadError? _error;

  @override
  void dispose() {
    _urlController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  void _invalidate() {
    if (_ok != null || _error != null) {
      setState(() {
        _ok = null;
        _error = null;
      });
    }
  }

  String? _problem() {
    if (DriveUploadSettings.normalizeUrl(_urlController.text) == null) {
      return 'Pega la dirección del script: empieza por https:// y termina en /exec.';
    }
    if (_keyController.text.trim().length < 16) return 'Pega la clave del estudio (la del script).';
    return null;
  }

  Future<void> _paste(TextEditingController controller) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty || !mounted) return;
    if (!_useLink(text)) controller.text = text;
    _invalidate();
  }

  /// El enlace del estudio lleva la dirección y la clave: rellena las dos.
  bool _useLink(String text) {
    final link = DriveUploadSettings.parseLink(text);
    if (link == null) return false;
    _urlController.text = link.url;
    _keyController.text = link.key;
    return true;
  }

  Future<void> _scan() async {
    final text = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScannerModal(title: 'Código del estudio')),
    );
    if (text == null || !mounted) return;
    if (!_useLink(text)) {
      setState(() => _error = const DriveUploadError(
            'Ese código no es el del estudio: tiene que llevar la dirección del script con su clave.',
          ));
      return;
    }
    _invalidate();
  }

  Future<void> _check() async {
    FocusScope.of(context).unfocus();
    final problem = _problem();
    if (problem != null) {
      setState(() => _error = DriveUploadError(problem));
      return;
    }
    setState(() {
      _checking = true;
      _ok = null;
      _error = null;
    });
    try {
      final answer = await DriveUpload.check(url: _urlController.text.trim(), key: _keyController.text.trim());
      if (mounted) setState(() => _ok = answer);
    } on DriveUploadError catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _save() async {
    final problem = _problem();
    if (problem != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(problem), backgroundColor: Colors.red));
      return;
    }
    await _settings.save(url: _urlController.text, key: _keyController.text);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Envío a Google Drive guardado.'), backgroundColor: Colors.teal),
    );
    Navigator.of(context).pop(true);
  }

  Future<void> _clear() async {
    await _settings.clear();
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  String _when(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(t.day)}/${two(t.month)} a las ${two(t.hour)}:${two(t.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final lastSent = _settings.lastSent;
    final lastError = DriveUpload.lastError;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Envío a Google Drive'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Para cuando el móvil no puede llegar a REDCap. Cada vez que se abre la app, los registros que aún no '
            'han salido del móvil, con sus fotos, se envían a la carpeta de Google Drive del estudio. Desde allí, '
            'lab_protocol_timer los pasa a REDCap en el ordenador.\n\n'
            'La dirección y la clave salen del script del estudio: con ellas solo se pueden guardar archivos en la '
            'carpeta, no leerlos. El enlace del estudio, o su código QR, trae las dos.',
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            key: const ValueKey('drive_scan'),
            onPressed: _scan,
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Escanear el código QR del estudio'),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('drive_url'),
            controller: _urlController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (text) {
              _useLink(text);
              _invalidate();
            },
            decoration: InputDecoration(
              labelText: 'Dirección del script',
              hintText: 'https://script.google.com/macros/s/…/exec',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                tooltip: 'Pegar',
                icon: const Icon(Icons.content_paste),
                onPressed: () => _paste(_urlController),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('drive_key'),
            controller: _keyController,
            obscureText: !_showKey,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => _invalidate(),
            decoration: InputDecoration(
              labelText: 'Clave del estudio',
              border: const OutlineInputBorder(),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: _showKey ? 'Ocultar' : 'Mostrar',
                    icon: Icon(_showKey ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _showKey = !_showKey),
                  ),
                  IconButton(
                    tooltip: 'Pegar',
                    icon: const Icon(Icons.content_paste),
                    onPressed: () => _paste(_keyController),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            key: const ValueKey('drive_check'),
            onPressed: _checking ? null : _check,
            icon: _checking
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.wifi_tethering),
            label: const Text('Probar envío'),
          ),
          if (_ok != null)
            Card(
              key: const ValueKey('drive_check_ok'),
              color: Colors.green.shade50,
              child: ListTile(leading: const Icon(Icons.check_circle, color: Colors.green), title: Text(_ok!)),
            ),
          if (_error != null)
            Card(
              key: const ValueKey('drive_check_error'),
              color: Colors.red.shade50,
              child: ListTile(
                leading: const Icon(Icons.error, color: Colors.red),
                title: Text(_error!.message),
                subtitle: _error!.detail == null ? null : SelectableText('Detalle técnico: ${_error!.detail}'),
              ),
            ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('drive_save'),
            onPressed: _save,
            style: FilledButton.styleFrom(backgroundColor: Colors.teal),
            child: const Text('Guardar'),
          ),
          if (_settings.isConfigured) ...[
            const SizedBox(height: 8),
            TextButton(
              key: const ValueKey('drive_clear'),
              onPressed: _clear,
              child: const Text('Quitar el envío a Google Drive'),
            ),
          ],
          if (_settings.isConfigured) ...[
            const SizedBox(height: 16),
            Text(
              lastSent == null ? 'Aún no se ha enviado nada.' : 'Último envío: ${_when(lastSent)}.',
              style: TextStyle(color: Colors.grey.shade700),
            ),
            if (lastError != null)
              Text('Último intento: ${lastError.message}', style: TextStyle(color: Colors.red.shade700)),
          ],
        ],
      ),
    );
  }
}
