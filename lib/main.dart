import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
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
        .post(uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body))
        .timeout(const Duration(seconds: 10));

    if (res.statusCode == 200 || res.statusCode == 201) {
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      return {'ok': true, 'action': action, 'time': data['time'] ?? ''};
    }

    // 409 = already clocked in → caller should retry with OUT
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    return {'ok': false, 'status': res.statusCode, 'error': data['error'] ?? data['message'] ?? 'Error'};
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
  bool _onsiteLoading = false;
  String _onsiteError = '';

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
    _serverUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadServerUrl() async {
    final url = await getServerUrl();
    if (mounted) setState(() => _serverUrl = url);
  }

  void _goHome() {
    setState(() {
      _view = AppView.home;
      _success = null;
      _manualIdCtrl.clear();
      _onsiteIdCtrl.clear();
      _onsiteSiteCtrl.clear();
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

  // ---- Manual Input (clock in / out by typing ID) -------------------------

  Future<void> _submitManualId() async {
    final raw = _manualIdCtrl.text.trim();
    if (raw.isEmpty) return;

    final empId = int.tryParse(raw);
    if (empId == null) {
      setState(() => _manualError = 'Employee ID must be a number.');
      return;
    }

    setState(() { _manualLoading = true; _manualError = ''; });

    final emp = await fetchEmployee(_serverUrl, empId);
    if (!mounted) return;

    if (emp == null) {
      setState(() { _manualLoading = false; _manualError = 'Employee not found.'; });
      return;
    }

    // Try IN first
    var result = await postAttendance(_serverUrl, employeeId: empId, action: 'IN', location: 'OFFICE');
    if (!mounted) return;

    String finalAction = 'IN';
    if (!result['ok'] && result['status'] == 409) {
      // Already clocked in — clock out instead
      result = await postAttendance(_serverUrl, employeeId: empId, action: 'OUT', location: 'OFFICE');
      finalAction = 'OUT';
    }

    if (!mounted) return;
    setState(() => _manualLoading = false);

    if (result['ok'] == true) {
      _showSuccess(SuccessInfo(employee: emp, action: finalAction, time: result['time'].toString()));
    } else {
      setState(() => _manualError = result['error'] ?? 'Something went wrong.');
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

    setState(() { _onsiteLoading = true; _onsiteError = ''; });

    final emp = await fetchEmployee(_serverUrl, empId);
    if (!mounted) return;

    if (emp == null) {
      setState(() { _onsiteLoading = false; _onsiteError = 'Employee not found.'; });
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
      _showSuccess(SuccessInfo(employee: emp, action: 'ONSITE', time: result['time'].toString(), site: site));
    } else {
      // Common case: forgot to clock in first
      String err = result['error'] ?? 'Something went wrong.';
      if ((result['status'] ?? 0) == 409) {
        err = 'You have not clocked in yet today. Please use Manual Input to clock in first.';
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
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Server URL saved.')),
    );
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
      elevation: 0,
      toolbarHeight: 80,
      centerTitle: true,
      title: Image.asset(
        'assets/header_logo.png',
        height: 60,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => const Text(
          'SmartQ',
          style: TextStyle(color: Color(0xFF32AD32), fontWeight: FontWeight.bold, fontSize: 22),
        ),
      ),
      actions: [
        if (_view == AppView.home)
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
        // Clock
        Text(timeStr,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold, color: Color(0xFF32AD32))),
        const SizedBox(height: 4),
        Text(dateStr,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.grey[600])),
        const SizedBox(height: 32),

        // Reminder banner
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.green[50],
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF32AD32)),
          ),
          child: Text(
            'REMINDER: For onsite service, tap ONSITE SERVICE after clocking in. '
            'Do not forget to TIME OUT — your attendance record serves as your activity log.',
            style: TextStyle(fontSize: 12, color: Colors.green[800]),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 32),

        // Main action
        ElevatedButton.icon(
          onPressed: () {
            _manualIdCtrl.clear();
            setState(() { _view = AppView.manualInput; _manualError = ''; });
          },
          icon: const Icon(Icons.badge, color: Colors.white),
          label: const Text('CLOCK IN / CLOCK OUT',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF32AD32),
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
        const SizedBox(height: 16),

        // Onsite
        OutlinedButton.icon(
          onPressed: () {
            _onsiteIdCtrl.clear();
            _onsiteSiteCtrl.clear();
            setState(() { _view = AppView.onsiteService; _onsiteError = ''; });
          },
          icon: const Icon(Icons.location_on, color: Color(0xFF32AD32)),
          label: const Text('ONSITE SERVICE',
              style: TextStyle(color: Color(0xFF32AD32), fontWeight: FontWeight.bold, fontSize: 16)),
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: Color(0xFF32AD32), width: 2),
            padding: const EdgeInsets.symmetric(vertical: 18),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),

        const SizedBox(height: 32),
        Text('Server: $_serverUrl',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11, color: Colors.grey[400])),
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
        Text(actionLabel,
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 24, fontWeight: FontWeight.bold, color: Color(0xFF32AD32))),
        const SizedBox(height: 8),
        Text('Screenshot this as proof of attendance',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Colors.grey[600])),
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
              Text(info.employee.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 20, fontWeight: FontWeight.bold, color: Color(0xFF32AD32))),
              Text(info.employee.role,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: Colors.grey[600])),
              const Divider(height: 24),
              _infoRow('Employee ID', info.employee.id.toString()),
              _infoRow('Time', timeStr),
              _infoRow('Date', DateFormat('EEEE, MMMM d, yyyy').format(DateTime.now())),
              if (info.site != null) _infoRow('Site', info.site!),
            ],
          ),
        ),
        const SizedBox(height: 24),
        TextButton(
          onPressed: _goHome,
          child: const Text('Back to Home'),
        ),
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
        child: const Icon(Icons.person, size: 48, color: Colors.grey));
  }

  Widget _infoRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            Expanded(
                child: Text(value,
                    textAlign: TextAlign.end,
                    style: const TextStyle(fontSize: 14))),
          ],
        ),
      );

  // ---- Manual Input screen ------------------------------------------------

  Widget _buildManualInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text('Clock In / Clock Out',
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 26, fontWeight: FontWeight.bold, color: Color(0xFF32AD32))),
        const SizedBox(height: 8),
        Text('Enter your Employee ID',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.grey[600])),
        const SizedBox(height: 32),
        TextField(
          controller: _manualIdCtrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          onSubmitted: (_) => _submitManualId(),
          decoration: InputDecoration(
            labelText: 'Employee ID',
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            prefixIcon: const Icon(Icons.badge),
          ),
        ),
        if (_manualError.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(_manualError,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.red, fontSize: 13)),
        ],
        const SizedBox(height: 24),
        ElevatedButton(
          onPressed: _manualLoading ? null : _submitManualId,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF32AD32),
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: _manualLoading
              ? const SizedBox(height: 20, width: 20,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
              : const Text('SUBMIT',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _goHome,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: const Text('CANCEL',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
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
        Text('Onsite Service',
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 26, fontWeight: FontWeight.bold, color: Color(0xFF32AD32))),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.amber[50],
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.amber.shade300),
          ),
          child: const Text(
            'You must have already clocked in today before using Onsite Service.',
            style: TextStyle(fontSize: 12),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 24),
        TextField(
          controller: _onsiteIdCtrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Employee ID',
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            prefixIcon: const Icon(Icons.badge),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _onsiteSiteCtrl,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: 'Site / Location Name',
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            prefixIcon: const Icon(Icons.location_on),
          ),
        ),
        if (_onsiteError.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(_onsiteError,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.red, fontSize: 13)),
        ],
        const SizedBox(height: 24),
        ElevatedButton(
          onPressed: _onsiteLoading ? null : _submitOnsite,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF32AD32),
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: _onsiteLoading
              ? const SizedBox(height: 20, width: 20,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
              : const Text('CONFIRM ONSITE',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _goHome,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: const Text('CANCEL',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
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
        Text('Server Settings',
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 26, fontWeight: FontWeight.bold, color: Color(0xFF32AD32))),
        const SizedBox(height: 8),
        Text('Set the IP address of the attendance server.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Colors.grey[600])),
        const SizedBox(height: 32),
        TextField(
          controller: _serverUrlCtrl,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: 'Server URL',
            hintText: 'http://192.168.1.100:5000',
            labelStyle: const TextStyle(fontWeight: FontWeight.bold),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            prefixIcon: const Icon(Icons.dns),
          ),
        ),
        const SizedBox(height: 24),
        ElevatedButton(
          onPressed: _saveSettings,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF32AD32),
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: const Text('SAVE',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _goHome,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: const Text('CANCEL',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        ),
      ],
    );
  }
}


