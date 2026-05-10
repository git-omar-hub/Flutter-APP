// lib/features/system/presentation/screens/settings_screen.dart
//
// Settings screen — lets the user change the backend server URLs at runtime.
//
// CONTRACT (matches AppShell._onSettingsSaved):
//   onSave(String baseUrl, String wsUrl) is called only when both fields are
//   valid and the user explicitly taps "Save".  Persistence (shared_preferences)
//   is handled by UrlStorage inside AppShell; this screen does NOT call
//   UrlStorage directly.
//
// VALIDATION:
//   • baseUrl  must start with http:// or https://
//   • wsUrl    must start with ws://  or wss://
//   • Both must be non-empty
//
// UI:
//   • Two text fields (Base URL, WebSocket URL)
//   • "Auto-fill WS from HTTP" helper button — derives ws:// from http://
//   • Connection test button — fires a quick HTTP GET to /health
//   • Save button — validates → calls onSave → pops the route
//   • Reset button — restores compile-time defaults from AppConfig

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../../../core/utils/validators.dart';

// ─────────────────────────────────────────────────────────────────────────────
//  Screen
// ─────────────────────────────────────────────────────────────────────────────

class SettingsScreen extends StatefulWidget {
  final String currentBaseUrl;
  final String currentWsUrl;

  /// Called when the user saves valid URLs.
  /// Signature matches AppShell._onSettingsSaved.
  final Future<void> Function(String baseUrl, String wsUrl) onSave;

  const SettingsScreen({
    super.key,
    required this.currentBaseUrl,
    required this.currentWsUrl,
    required this.onSave,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _formKey    = GlobalKey<FormState>();
  late final TextEditingController _baseCtrl;
  late final TextEditingController _wsCtrl;

  bool   _saving    = false;
  bool   _testing   = false;
  String? _testResult;   // null = untested, non-null = last result message
  bool   _testOk    = false;

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _baseCtrl = TextEditingController(text: widget.currentBaseUrl);
    _wsCtrl   = TextEditingController(text: widget.currentWsUrl);
  }

  @override
  void dispose() {
    _baseCtrl.dispose();
    _wsCtrl.dispose();
    super.dispose();
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  /// Derives a ws:// URL from the current base URL field.
  /// e.g. http://192.168.0.102:5000  →  ws://192.168.0.102:5000/ws
  ///      https://my.server.com      →  wss://my.server.com/ws
  void _autoFillWs() {
    final base = _baseCtrl.text.trim();
    final derived = base
        .replaceFirst(RegExp(r'^https://'), 'wss://')
        .replaceFirst(RegExp(r'^http://'),  'ws://')
        .replaceAll(RegExp(r'/$'), '')        // strip trailing slash
        + '/ws';
    _wsCtrl.text = derived;
    setState(() {
      _testResult = null;
    });
  }

  void _resetToDefaults() {
    _baseCtrl.text = AppConfig.baseUrl;
    _wsCtrl.text   = AppConfig.wsUrl;
    setState(() { _testResult = null; });
  }

  Future<void> _testConnection() async {
    final base = _baseCtrl.text.trim();
    if (base.isEmpty) {
      setState(() { _testResult = 'Enter a Base URL first.'; _testOk = false; });
      return;
    }
    setState(() { _testing = true; _testResult = null; });
    try {
      final uri      = Uri.parse('$base/health');
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      setState(() {
        _testOk     = response.statusCode == 200;
        _testResult = _testOk
            ? '✓ Server reachable (HTTP ${response.statusCode})'
            : '✗ Server returned HTTP ${response.statusCode}';
      });
    } catch (e) {
      setState(() {
        _testOk     = false;
        _testResult = '✗ Could not reach server: ${_shortError(e)}';
      });
    } finally {
      setState(() { _testing = false; });
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() { _saving = true; });
    try {
      await widget.onSave(
        _baseCtrl.text.trim(),
        _wsCtrl.text.trim(),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content:         Text('Save failed: $e'),
            backgroundColor: _kError,
          ),
        );
      }
    } finally {
      if (mounted) setState(() { _saving = false; });
    }
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kSurface,
      appBar: AppBar(
        backgroundColor: _kSurface,
        elevation:       0,
        leading:         BackButton(color: _kText1),
        title:           Text(
          'Server Settings',
          style: TextStyle(
            color:      _kText1,
            fontWeight: FontWeight.w700,
            fontSize:   17,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _resetToDefaults,
            child: const Text(
              'Reset',
              style: TextStyle(color: _kText3, fontSize: 13),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _SectionLabel('BACKEND SERVER omar elbasty'),
                const SizedBox(height: 12),

                // ── Base URL ───────────────────────────────────────────────
                _UrlField(
                  controller:  _baseCtrl,
                  label:       'Base URL',
                  hint:        'http://192.168.0.102:5000',
                  prefixIcon:  Icons.dns_outlined,
                  onChanged:   (_) => setState(() { _testResult = null; }),
                  validator:   _validateBase,
                ),
                const SizedBox(height: 8),

                // ── Auto-fill helper ───────────────────────────────────────
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _autoFillWs,
                    icon:      const Icon(Icons.auto_fix_high, size: 15),
                    label:     const Text('Auto-fill WS from Base URL', style: TextStyle(fontSize: 12)),
                    style: TextButton.styleFrom(
                      foregroundColor: _kPrimary,
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    ),
                  ),
                ),
                const SizedBox(height: 4),

                // ── WebSocket URL ──────────────────────────────────────────
                _UrlField(
                  controller:  _wsCtrl,
                  label:       'WebSocket URL',
                  hint:        'ws://192.168.0.102:5000/ws',
                  prefixIcon:  Icons.swap_horiz,
                  onChanged:   (_) => setState(() { _testResult = null; }),
                  validator:   _validateWs,
                ),
                const SizedBox(height: 20),

                // ── Test connection ────────────────────────────────────────
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _testing || _saving ? null : _testConnection,
                    icon: _testing
                        ? const SizedBox(
                            width: 14, height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: _kPrimary),
                          )
                        : const Icon(Icons.network_check, size: 16, color: _kPrimary),
                    label: Text(
                      _testing ? 'Testing…' : 'Test Connection',
                      style: const TextStyle(color: _kPrimary, fontSize: 13),
                    ),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: _kPrimary, width: 1.5),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),

                // ── Test result banner ─────────────────────────────────────
                if (_testResult != null) ...[
                  const SizedBox(height: 10),
                  _TestResultBanner(message: _testResult!, ok: _testOk),
                ],

                const SizedBox(height: 24),
                const Divider(height: 1, color: _kBorder),
                const SizedBox(height: 24),

                // ── Info card ──────────────────────────────────────────────
                _InfoCard(
                  baseUrl: _baseCtrl.text.trim(),
                  wsUrl:   _wsCtrl.text.trim(),
                ),
                const SizedBox(height: 28),

                // ── Save button ────────────────────────────────────────────
                SizedBox(
                  width:  double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: _saving
                        ? const SizedBox(
                            width: 16, height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_alt, size: 18, color: Colors.white),
                    label: Text(
                      _saving ? 'Saving…' : 'Save & Reconnect',
                      style: const TextStyle(
                        color:      Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize:   15,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _kPrimary,
                      disabledBackgroundColor: _kPrimary.withOpacity(0.5),
                      elevation:   4,
                      shadowColor: _kPrimary.withOpacity(0.35),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // ── Cancel ─────────────────────────────────────────────────
                SizedBox(
                  width: double.infinity,
                  child: TextButton(
                    onPressed: _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(color: _kText3, fontSize: 14),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Validators ─────────────────────────────────────────────────────────────

  String? _validateBase(String? v) {
    final s = v?.trim() ?? '';
    if (s.isEmpty) return 'Base URL is required';
    if (!s.startsWith('http://') && !s.startsWith('https://')) {
      return 'Must start with http:// or https://';
    }
    return null;
  }

  String? _validateWs(String? v) {
    final s = v?.trim() ?? '';
    if (s.isEmpty) return 'WebSocket URL is required';
    if (!s.startsWith('ws://') && !s.startsWith('wss://')) {
      return 'Must start with ws:// or wss://';
    }
    return null;
  }

  // ── Util ───────────────────────────────────────────────────────────────────

  String _shortError(Object e) {
    final msg = e.toString();
    if (msg.length > 80) return '${msg.substring(0, 80)}…';
    return msg;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Sub-widgets
// ─────────────────────────────────────────────────────────────────────────────

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize:      11,
        fontWeight:    FontWeight.w700,
        color:         _kText3,
        letterSpacing: 1.2,
      ),
    );
  }
}

class _UrlField extends StatelessWidget {
  final TextEditingController controller;
  final String                label;
  final String                hint;
  final IconData              prefixIcon;
  final ValueChanged<String>  onChanged;
  final FormFieldValidator<String> validator;

  const _UrlField({
    required this.controller,
    required this.label,
    required this.hint,
    required this.prefixIcon,
    required this.onChanged,
    required this.validator,
  });

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller:   controller,
      keyboardType: TextInputType.url,
      autocorrect:  false,
      onChanged:    onChanged,
      validator:    validator,
      style: const TextStyle(fontSize: 13, color: _kText1, fontFamily: 'monospace'),
      decoration: InputDecoration(
        labelText:     label,
        hintText:      hint,
        labelStyle:    const TextStyle(color: _kText3, fontSize: 13),
        hintStyle:     const TextStyle(color: _kText3, fontSize: 12),
        prefixIcon:    Icon(prefixIcon, size: 18, color: _kText3),
        filled:        true,
        fillColor:     _kPanel,
        border:        _border(),
        enabledBorder: _border(),
        focusedBorder: _border(color: _kPrimary, width: 1.8),
        errorBorder:   _border(color: _kError),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      ),
    );
  }

  OutlineInputBorder _border({Color color = _kBorder, double width = 1.5}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide:   BorderSide(color: color, width: width),
      );
}

class _TestResultBanner extends StatelessWidget {
  final String message;
  final bool   ok;
  const _TestResultBanner({required this.message, required this.ok});

  @override
  Widget build(BuildContext context) {
    final color = ok ? _kOnline : _kError;
    final bg    = ok ? _kOnlineBg : _kErrorBg;
    return Container(
      width:   double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color:        bg,
        borderRadius: BorderRadius.circular(10),
        border:       Border.all(color: color.withOpacity(0.35)),
      ),
      child: Text(
        message,
        style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w500),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final String baseUrl;
  final String wsUrl;
  const _InfoCard({required this.baseUrl, required this.wsUrl});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color:        _kPanel,
        borderRadius: BorderRadius.circular(12),
        border:       Border.all(color: _kBorder, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Current configuration',
            style: TextStyle(
              fontSize:   11,
              fontWeight: FontWeight.w600,
              color:      _kText3,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 10),
          _InfoRow(label: 'Base URL', value: baseUrl.isEmpty ? '—' : baseUrl),
          const SizedBox(height: 6),
          _InfoRow(label: 'WS  URL',  value: wsUrl.isEmpty  ? '—' : wsUrl),
          const SizedBox(height: 10),
          const Text(
            'Saving will disconnect the current WebSocket and reconnect '
            'to the new server.  The camera will restart automatically.',
            style: TextStyle(fontSize: 11, color: _kText3, height: 1.5),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 68,
          child: Text(
            label,
            style: const TextStyle(
              fontSize:   12,
              color:      _kText3,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize:   12,
              color:      _kText1,
              fontFamily: 'monospace',
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Design tokens (self-contained, no theme dependency)
// ─────────────────────────────────────────────────────────────────────────────

const _kPrimary  = Color(0xFF2C6E49);
const _kSurface  = Color(0xFFF4F7F5);
const _kPanel    = Color(0xFFFFFFFF);
const _kBorder   = Color(0xFFD6E4DC);
const _kText1    = Color(0xFF1A2B22);
const _kText3    = Color(0xFF8FA49A);
const _kError    = Color(0xFFD94040);
const _kErrorBg  = Color(0xFFFFF1F1);
const _kOnline   = Color(0xFF2C6E49);
const _kOnlineBg = Color(0xFFEAF4EE);