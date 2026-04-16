import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:qr_code_tools/qr_code_tools.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------------------------------------------------------------------------
// Server URL configuration
// Stored in SharedPreferences under key 'serverUrl'.
// Default points to localhost for development.
// On the real network: http://192.168.x.x:5000
// ---------------------------------------------------------------------------
const _kDefaultServerUrl = 'http://192.168.1.1:5000';
const _kServerUrlKey = 'serverUrl';

Future<String> getServerUrl() async {
  final p = await SharedPreferences.getInstance();
  return p.getString(_kServerUrlKey) ?? _kDefaultServerUrl;
}

Future<void> saveServerUrl(String url) async {
  final p = await SharedPreferences.getInstance();
  await p.setString(_kServerUrlKey, url.trim().replaceAll(RegExp(r'/+$'), ''));
}

// ---------------------------------------------------------------------------

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SmartQ Attendance',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF32AD32)),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const HomePage(),
    );
  }
}

// ---------------------------------------------------------------------------
// Data models
// ---------------------------------------------------------------------------

class EmployeeInfo {
  final int id;
  final String name;
  final String role;
  final String? picture;

  const EmployeeInfo({
    required this.id,
    required this.name,
    required this.role,
    this.picture,
  });

  factory EmployeeInfo.fromJson(Map<String, dynamic> j) => EmployeeInfo(
    id: j['id'] is int ? j['id'] : int.parse(j['id'].toString()),
    name: j['name'] ?? '',
    role: j['role'] ?? '',
    picture: j['picture'] as String?,
  );
}

enum AppView { home, success, manualInput, onsiteService, settings }

class SuccessInfo {
  final EmployeeInfo employee;
  final String action; // 'IN' | 'OUT' | 'ONSITE'
  final String time;
  final String? site;

  const SuccessInfo({
    required this.employee,
    required this.action,
    required this.time,
    this.site,
  });
}

// ---------------------------------------------------------------------------
// API helpers
// ---------------------------------------------------------------------------

Future<EmployeeInfo?> fetchEmployee(String serverUrl, int empId) async {
  final uri = Uri.parse('$serverUrl/api/kiosk/employee/$empId');
  try {
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
    if (res.statusCode == 200) {
      final body = jsonDecode(res.body) as Map<String, dynamic>;
      return EmployeeInfo.fromJson(body);
    }
    return null;
  } catch (_) {
    return null;
  }
}

/// Returns {'ok': true, 'action': 'IN'|'OUT'|'ONSITE', 'time': '...'}
/// or {'ok': false, 'error': '...'}
Future<Map<String, dynamic>> postAttendance(
  String serverUrl, {
  required int employeeId,
  required String action,
  required String location,
  String? site,
}) async {
  final uri = Uri.parse('$serverUrl/api/kiosk/attendance');
  final body = <String, dynamic>{
    'employeeId': employeeId,
    'action': action,
    'location': location,
    if (site != null) 'site': site,
  };
  try {
    final res = await http
        .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 10));

    if (res.statusCode == 200 || res.statusCode == 201) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return {'ok': true, 'action': action, 'time': data['time'] ?? ''};
    }

    // 409 = already clocked in → caller should retry with OUT
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return {
      'ok': false,
      'status': res.statusCode,
      'error': data['error'] ?? data['message'] ?? 'Error',
    };
  } catch (e) {
    return {'ok': false, 'error': 'Network error: $e'};
  }
}

// ---------------------------------------------------------------------------
// Home page
// ---------------------------------------------------------------------------

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  AppView _view = AppView.home;
  SuccessInfo? _success;

  // Shared
  String _serverUrl = _kDefaultServerUrl;

  // Manual input screen
  final _manualIdCtrl = TextEditingController();
  bool _manualLoading = false;
  String _manualError = '';

  // Onsite screen
  final _onsiteIdCtrl = TextEditingController();
  final _onsiteSiteCtrl = TextEditingController();
  final _onsiteTimeInCtrl = TextEditingController();
  final _onsiteTimeOutCtrl = TextEditingController();
  bool _onsiteLoading = false;
  String _onsiteError = '';

  // QR upload
  bool _isProcessingQr = false;

  // Settings screen
  final _serverUrlCtrl = TextEditingController();

  // Clock
  DateTime _now = DateTime.now();
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _loadServerUrl();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _manualIdCtrl.dispose();
    _onsiteIdCtrl.dispose();
    _onsiteSiteCtrl.dispose();
    _onsiteTimeInCtrl.dispose();
    _onsiteTimeOutCtrl.dispose();
    _serverUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadServerUrl() async {
    final url = await getServerUrl();
    if (mounted) setState(() => _serverUrl = url);
  }

  Future<void> _showUploadMessage() async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'QR upload is not available yet. Please use Manual Input or Onsite Service.',
        ),
      ),
    );
  }

  Future<TimeOfDay?> _pickTime(TextEditingController controller) async {
    final initialTime = TimeOfDay.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: initialTime,
    );
    if (picked != null) {
      controller.text = picked.format(context);
    }
    return picked;
  }

  void _goHome() {
    setState(() {
      _view = AppView.home;
      _success = null;
      _manualIdCtrl.clear();
      _onsiteIdCtrl.clear();
      _onsiteSiteCtrl.clear();
      _onsiteTimeInCtrl.clear();
      _onsiteTimeOutCtrl.clear();
      _manualError = '';
      _onsiteError = '';
    });
  }

  void _showSuccess(SuccessInfo info) {
    setState(() {
      _success = info;
      _view = AppView.success;
    });
    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) _goHome();
    });
  }

  void _showQrMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  int? _parseEmployeeIdFromQr(String qrData) {
    final raw = qrData.trim();
    if (raw.isEmpty) return null;

    final empId = int.tryParse(raw);
    if (empId != null) return empId;

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final dynamic idField =
            decoded['employeeId'] ?? decoded['id'] ?? decoded['empId'];
        if (idField is int) return idField;
        if (idField is String) return int.tryParse(idField);
      }
    } catch (_) {
      // Ignore invalid JSON
    }

    final digits = RegExp(r'\d+').firstMatch(raw)?.group(0);
    return digits != null ? int.tryParse(digits) : null;
  }

  Future<String?> _processEmployeeAttendance(int empId) async {
    final emp = await fetchEmployee(_serverUrl, empId);
    if (!mounted) return 'Operation cancelled.';
    if (emp == null) return 'Employee not found.';

    var result = await postAttendance(
      _serverUrl,
      employeeId: empId,
      action: 'IN',
      location: 'OFFICE',
    );
    if (!mounted) return 'Operation cancelled.';

    String finalAction = 'IN';
    if (!result['ok'] && result['status'] == 409) {
      result = await postAttendance(
        _serverUrl,
        employeeId: empId,
        action: 'OUT',
        location: 'OFFICE',
      );
      finalAction = 'OUT';
    }

    if (!mounted) return 'Operation cancelled.';
    if (result['ok'] == true) {
      _showSuccess(
        SuccessInfo(
          employee: emp,
          action: finalAction,
          time: result['time'].toString(),
        ),
      );
      return null;
    }

    return result['error'] ?? 'Something went wrong.';
  }

  Future<void> _submitQrData(String qrData) async {
    final empId = _parseEmployeeIdFromQr(qrData);
    if (empId == null) {
      _showQrMessage('Invalid QR code. Please upload a valid employee QR.');
      setState(() => _isProcessingQr = false);
      return;
    }

    final error = await _processEmployeeAttendance(empId);
    if (!mounted) return;

    if (error != null) {
      _showQrMessage(error);
      setState(() => _isProcessingQr = false);
    }
  }

  Future<void> _pickAndProcessQrImage() async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(source: ImageSource.gallery);

    if (image == null) return;

    setState(() => _isProcessingQr = true);

    try {
      final qrData = await _decodeQrFromImage(File(image.path));
      if (qrData != null) {
        await _submitQrData(qrData);
      } else {
        _showQrMessage(
          'No QR code found in the selected image. Please try a different image.',
        );
      }
    } catch (e) {
      _showQrMessage('Failed to process the image. Please try again.');
    } finally {
      setState(() => _isProcessingQr = false);
    }
  }

  Future<String?> _decodeQrFromImage(File imageFile) async {
    try {
      // Use qr_code_tools to decode the QR code from the image file
      final data = await QrCodeToolsPlugin.decodeFrom(imageFile.path);
      return data;
    } catch (e) {
      return null;
    }
  }

  // ---- Manual Input (clock in / out by typing ID) -------------------------

  Future<void> _submitManualId() async {
    final raw = _manualIdCtrl.text.trim();
    if (raw.isEmpty) return;

    final empId = int.tryParse(raw);
    if (empId == null) {
      setState(() => _manualError = 'Employee ID must be a number.');
      return;
    }

    setState(() {
      _manualLoading = true;
      _manualError = '';
    });

    final error = await _processEmployeeAttendance(empId);
    if (!mounted) return;

    setState(() => _manualLoading = false);
    if (error != null) {
      setState(() => _manualError = error);
    }
  }

  // ---- Onsite Service -----------------------------------------------------

  Future<void> _submitOnsite() async {
    final raw = _onsiteIdCtrl.text.trim();
    final site = _onsiteSiteCtrl.text.trim();

    if (raw.isEmpty || site.isEmpty) {
      setState(() => _onsiteError = 'Fill in all fields.');
      return;
    }

    final empId = int.tryParse(raw);
    if (empId == null) {
      setState(() => _onsiteError = 'Employee ID must be a number.');
      return;
    }

    setState(() {
      _onsiteLoading = true;
      _onsiteError = '';
    });

    final emp = await fetchEmployee(_serverUrl, empId);
    if (!mounted) return;

    if (emp == null) {
      setState(() {
        _onsiteLoading = false;
        _onsiteError = 'Employee not found.';
      });
      return;
    }

    final result = await postAttendance(
      _serverUrl,
      employeeId: empId,
      action: 'IN',
      location: 'ONSITE',
      site: site,
    );
    if (!mounted) return;
    setState(() => _onsiteLoading = false);

    if (result['ok'] == true) {
      _showSuccess(
        SuccessInfo(
          employee: emp,
          action: 'ONSITE',
          time: result['time'].toString(),
          site: site,
        ),
      );
    } else {
      // Common case: forgot to clock in first
      String err = result['error'] ?? 'Something went wrong.';
      if ((result['status'] ?? 0) == 409) {
        err =
            'You have not clocked in yet today. Please use Manual Input to clock in first.';
      }
      setState(() => _onsiteError = err);
    }
  }

  // ---- Settings -----------------------------------------------------------

  Future<void> _saveSettings() async {
    final url = _serverUrlCtrl.text.trim();
    if (url.isEmpty) return;
    await saveServerUrl(url);
    if (!mounted) return;
    setState(() => _serverUrl = url.replaceAll(RegExp(r'/+$'), ''));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Server URL saved.')));
    _goHome();
  }

  // ---- UI -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _view == AppView.home,
      onPopInvokedWithResult: (_, __) {
        if (_view != AppView.home) _goHome();
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: _buildAppBar(),
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: switch (_view) {
            AppView.home => _buildHome(),
            AppView.success => _buildSuccess(),
            AppView.manualInput => _buildManualInput(),
            AppView.onsiteService => _buildOnsiteService(),
            AppView.settings => _buildSettings(),
          },
        ),
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.white,
      shadowColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      toolbarHeight: 80,
      centerTitle: true,
      title: Image.asset(
        'assets/header_logo.png',
        height: 60,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Text(
          'SmartQ',
          style: TextStyle(
            color: Color(0xFF32AD32),
            fontWeight: FontWeight.bold,
            fontSize: 22,
          ),
        ),
      ),
      actions: [
        if (_view != AppView.success)
          IconButton(
            icon: const Icon(Icons.settings, color: Color(0xFF32AD32)),
            onPressed: () {
              _serverUrlCtrl.text = _serverUrl;
              setState(() => _view = AppView.settings);
            },
          ),
        if (_view != AppView.home && _view != AppView.success)
          IconButton(
            icon: const Icon(Icons.arrow_back, color: Color(0xFF32AD32)),
            onPressed: _goHome,
          ),
      ],
    );
  }

  // ---- Home screen --------------------------------------------------------

  Widget _buildHome() {
    final timeStr = DateFormat('hh:mm:ss a').format(_now);
    final dateStr = DateFormat('EEEE, MMMM d, yyyy').format(_now);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Upload your QR',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.bold,
            color: Color(0xFF32AD32),
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            color: Colors.green[50],
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF32AD32)),
          ),
          child: const Text(
            'REMINDER: For onsite service, click ONSITE SERVICE to time out. Don\'t forget to TIME OUT after office or during onsite service because your attendance serves as your activity.',
            style: TextStyle(fontSize: 13, color: Color(0xFF2D7A2D)),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 16),
        Container(
          height: 260,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF32AD32), width: 2),
          ),
          child: const Center(
            child: Icon(Icons.qr_code, size: 120, color: Color(0xFF32AD32)),
          ),
        ),
        const SizedBox(height: 24),
        ElevatedButton(
          onPressed: _isProcessingQr ? null : _pickAndProcessQrImage,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF32AD32),
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: _isProcessingQr
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Text(
                  'UPLOAD',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 18,
                  ),
                ),
        ),
        const SizedBox(height: 24),
        OutlinedButton(
          onPressed: () {
            _onsiteIdCtrl.clear();
            _onsiteSiteCtrl.clear();
            _onsiteTimeInCtrl.clear();
            _onsiteTimeOutCtrl.clear();
            setState(() {
              _view = AppView.onsiteService;
              _onsiteError = '';
            });
          },
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Color(0xFF32AD32), width: 2),
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'ONSITE SERVICE',
            style: TextStyle(
              color: Color(0xFF32AD32),
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () {
            _manualIdCtrl.clear();
            setState(() {
              _view = AppView.manualInput;
              _manualError = '';
            });
          },
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Color(0xFF32AD32), width: 2),
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'MANUAL INPUT',
            style: TextStyle(
              color: Color(0xFF32AD32),
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Server: $_serverUrl',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: Colors.grey[500]),
        ),
      ],
    );
  }

  // ---- Success screen -----------------------------------------------------

  Widget _buildSuccess() {
    final info = _success;
    if (info == null) return const SizedBox.shrink();

    final actionLabel = switch (info.action) {
      'IN' => 'Clocked In',
      'OUT' => 'Clocked Out',
      'ONSITE' => 'Location Updated — Onsite',
      _ => info.action,
    };

    final timeStr = () {
      try {
        final dt = DateTime.parse(info.time);
        return DateFormat('hh:mm:ss a').format(dt.toLocal());
      } catch (_) {
        return info.time;
      }
    }();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Icon(Icons.check_circle, color: const Color(0xFF32AD32), size: 80),
        const SizedBox(height: 16),
        Text(
          actionLabel,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: Color(0xFF32AD32),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Screenshot this as proof of attendance',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Colors.grey[600]),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFF32AD32), width: 2),
            borderRadius: BorderRadius.circular(12),
            color: Colors.green[50],
          ),
          child: Column(
            children: [
              // Photo or fallback
              _buildEmployeePhoto(info.employee.picture),
              const SizedBox(height: 16),
              Text(
                info.employee.name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF32AD32),
                ),
              ),
              Text(
                info.employee.role,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: Colors.grey[600]),
              ),
              const Divider(height: 24),
              _infoRow('Employee ID', info.employee.id.toString()),
              _infoRow('Time', timeStr),
              _infoRow(
                'Date',
                DateFormat('EEEE, MMMM d, yyyy').format(DateTime.now()),
              ),
              if (info.site != null) _infoRow('Site', info.site!),
            ],
          ),
        ),
        const SizedBox(height: 24),
        TextButton(onPressed: _goHome, child: const Text('Back to Home')),
      ],
    );
  }

  Widget _buildEmployeePhoto(String? picture) {
    if (picture != null && picture.contains(',')) {
      try {
        final base64Str = picture.split(',').last;
        final bytes = base64Decode(base64Str);
        return CircleAvatar(radius: 48, backgroundImage: MemoryImage(bytes));
      } catch (_) {}
    }
    return CircleAvatar(
      radius: 48,
      backgroundColor: Colors.grey[200],
      child: const Icon(Icons.person, size: 48, color: Colors.grey),
    );
  }

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 14),
          ),
        ),
      ],
    ),
  );

  // ---- Manual Input screen ------------------------------------------------

  Widget _buildManualInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text(
          'Input your Employee ID',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: Color(0xFF32AD32),
          ),
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _manualIdCtrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          onSubmitted: (_) => _submitManualId(),
          decoration: InputDecoration(
            hintText: 'Enter Employee ID',
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 18,
            ),
            prefixIcon: const Icon(Icons.badge, color: Color(0xFF32AD32)),
          ),
        ),
        if (_manualError.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            _manualError,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.red, fontSize: 13),
          ),
        ],
        const SizedBox(height: 28),
        ElevatedButton(
          onPressed: _manualLoading ? null : _submitManualId,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF32AD32),
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: _manualLoading
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Text(
                  'ENTER',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _goHome,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'CANCEL',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
      ],
    );
  }

  // ---- Onsite Service screen ----------------------------------------------

  Widget _buildOnsiteService() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text(
          'Onsite Service',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: Color(0xFF32AD32),
          ),
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _onsiteIdCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            hintText: 'EMPLOYEE ID',
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 18,
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _onsiteSiteCtrl,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            hintText: 'SITE',
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 18,
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _onsiteTimeInCtrl,
          readOnly: true,
          onTap: () => _pickTime(_onsiteTimeInCtrl),
          decoration: InputDecoration(
            hintText: 'TIME IN',
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 18,
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _onsiteTimeOutCtrl,
          readOnly: true,
          onTap: () => _pickTime(_onsiteTimeOutCtrl),
          decoration: InputDecoration(
            hintText: 'TIME OUT',
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 18,
            ),
          ),
        ),
        if (_onsiteError.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            _onsiteError,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.red, fontSize: 13),
          ),
        ],
        const SizedBox(height: 28),
        ElevatedButton(
          onPressed: _onsiteLoading ? null : _submitOnsite,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF32AD32),
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: _onsiteLoading
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2,
                  ),
                )
              : const Text(
                  'SAVE SCHEDULE',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _goHome,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          child: const Text(
            'CANCEL',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
      ],
    );
  }

  // ---- Settings screen ----------------------------------------------------

  Widget _buildSettings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text(
          'Server Settings',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.bold,
            color: Color(0xFF32AD32),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Set the IP address of the attendance server.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: Colors.grey[600]),
        ),
        const SizedBox(height: 32),
        TextField(
          controller: _serverUrlCtrl,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: 'Server URL',
            hintText: 'http://192.168.1.100:5000',
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 16,
            ),
            prefixIcon: const Icon(Icons.dns),
          ),
        ),
        const SizedBox(height: 24),
        ElevatedButton(
          onPressed: _saveSettings,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF32AD32),
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text(
            'SAVE',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _goHome,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          child: const Text(
            'CANCEL',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
        ),
      ],
    );
  }
}
