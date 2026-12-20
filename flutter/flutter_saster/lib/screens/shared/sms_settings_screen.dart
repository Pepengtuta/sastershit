import 'package:flutter/material.dart';

import '../../constants/app_colors.dart';
import '../../services/sms_fallback_service.dart';
import '../../widgets/app_button.dart';

class SmsSettingsScreen extends StatefulWidget {
  const SmsSettingsScreen({super.key});

  @override
  State<SmsSettingsScreen> createState() => _SmsSettingsScreenState();
}

class _SmsSettingsScreenState extends State<SmsSettingsScreen> {
  final _numberCtrl = TextEditingController();
  final _bnetCtrl = TextEditingController();
  final _ssmmssUrlCtrl = TextEditingController();
  final _ssmmssKeyCtrl = TextEditingController();

  String _backupMode = 'none';
  bool _loading = true;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await SmsFallbackService.loadSettings();
    if (!mounted) return;
    _numberCtrl.text = s.gatewayNumber;
    _backupMode = s.backupMode;
    _bnetCtrl.text = s.bnetUrl;
    _ssmmssUrlCtrl.text = s.ssmmssUrl;
    _ssmmssKeyCtrl.text = s.ssmmssApiKey;
    setState(() => _loading = false);
  }

  Future<void> _save() async {
    await SmsFallbackService.saveSettings(
      SmsSettings(
        gatewayNumber: _numberCtrl.text,
        backupMode: _backupMode,
        bnetUrl: _bnetCtrl.text,
        ssmmssUrl: _ssmmssUrlCtrl.text,
        ssmmssApiKey: _ssmmssKeyCtrl.text,
      ),
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('SMS settings saved.'),
        backgroundColor: AppColors.successGreen,
      ),
    );
  }

  Future<void> _testUgyonGateway() async {
    setState(() => _testing = true);
    final res = await SmsFallbackService.testUgyonGateway(_bnetCtrl.text);
    if (!mounted) return;
    setState(() => _testing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.success ? AppColors.successGreen : AppColors.primaryRed,
      ),
    );
  }

  Future<void> _testSsmmss() async {
    setState(() => _testing = true);
    final res = await SmsFallbackService.testSsmmssGateway(
      _ssmmssUrlCtrl.text,
      _ssmmssKeyCtrl.text,
    );
    if (!mounted) return;
    setState(() => _testing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(res.message),
        backgroundColor: res.success ? AppColors.successGreen : AppColors.primaryRed,
      ),
    );
  }

  @override
  void dispose() {
    _numberCtrl.dispose();
    _bnetCtrl.dispose();
    _ssmmssUrlCtrl.dispose();
    _ssmmssKeyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('SMS Settings')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Phone SIM sends SMS first when offline. Configure a backup gateway below in case this phone has no load.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _numberCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Gateway Receiver SIM Number',
                    hintText: '09XXXXXXXXX',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _backupMode,
                  decoration: const InputDecoration(
                    labelText: 'Backup Gateway (when SIM has no load)',
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('None (Phone SMS app only)')),
                    DropdownMenuItem(value: 'bnet', child: Text('Ugyon Gateway')),
                    DropdownMenuItem(value: 'ssmmss', child: Text('ssmmss API')),
                  ],
                  onChanged: (v) => setState(() => _backupMode = v ?? 'none'),
                ),
                if (_backupMode == 'bnet') ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _bnetCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Ugyon Gateway URL',
                            hintText: 'http://192.168.1.100:8030',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _testing ? null : _testUgyonGateway,
                        child: Text(_testing ? '...' : 'Test'),
                      ),
                    ],
                  ),
                ],
                if (_backupMode == 'ssmmss') ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: _ssmmssUrlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'ssmmss Base URL',
                      hintText: 'http://192.168.1.100:3000',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _ssmmssKeyCtrl,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'ssmmss API Key',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerRight,
                    child: OutlinedButton(
                      onPressed: _testing ? null : _testSsmmss,
                      child: Text(_testing ? 'Testing...' : 'Test Connection & Key'),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                AppButton(text: 'Save SMS Settings', onPressed: _save),
              ],
            ),
    );
  }
}

