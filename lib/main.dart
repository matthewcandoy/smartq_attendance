import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() => runApp(const App());

class App extends StatelessWidget {
  const App({super.key});
  
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2ecc71)),
        useMaterial3: true,
        fontFamily: 'Roboto',
      ),
      home: const HomePage(),
    );
  }
}

enum View { home, success, logout, onsite }

class Emp {
  final String id, name, dept;
  const Emp({required this.id, required this.name, required this.dept});
}

class Record {
  final String id, empId, empName, date, timeIn, loc;
  String? timeOut, site;
  
  Record({
    required this.id,
    required this.empId,
    required this.empName,
    required this.date,
    required this.timeIn,
    this.timeOut,
    required this.loc,
    this.site,
  });

  factory Record.fromMap(Map m) => Record(
    id: m['id'],
    empId: m['empId'],
    empName: m['empName'],
    date: m['date'],
    timeIn: m['timeIn'],
    timeOut: m['timeOut'],
    loc: m['loc'],
    site: m['site'],
  );

  Map toMap() => {
    'id': id,
    'empId': empId,
    'empName': empName,
    'date': date,
    'timeIn': timeIn,
    'timeOut': timeOut,
    'loc': loc,
    'site': site,
  };
}

const emps = [
  Emp(id: 'EMP001', name: 'JUAN DELA CRUZ', dept: 'Engineering'),
  Emp(id: 'EMP002', name: 'MARIA SANTOS', dept: 'HR'),
  Emp(id: 'EMP003', name: 'PEDRO GARCIA', dept: 'Sales'),
  Emp(id: 'EMP004', name: 'ANNA REYES', dept: 'Engineering'),
  Emp(id: 'EMP005', name: 'JOSE CRUZ', dept: 'Marketing'),
];

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomeState();
}

class _HomeState extends State<HomePage> {
  View view = View.home;
  Record? rec;
  Emp? emp;
  String id = '', logId = '', onsiteId = '', site = '', tin = '', tout = '';
  DateTime now = DateTime.now();
  List<Record> recs = [];
  Timer? timer;
  final ImagePicker _picker = ImagePicker();
  bool isProcessing = false;

  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => now = DateTime.now());
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future load() async {
    final p = await SharedPreferences.getInstance();
    final j = p.getString('r');
    if (j != null) {
      try {
        recs = (jsonDecode(j) as List).map((x) => Record.fromMap(x)).toList();
      } catch (_) {}
    }
    setState(() {});
  }

  Future save() => SharedPreferences.getInstance().then(
    (p) => p.setString('r', jsonEncode(recs.map((x) => x.toMap()))),
  );

  String get date => DateTime.now().toIso8601String().split('T')[0];
  String get time => DateFormat('hh:mm:ss a').format(DateTime.now());

  Emp? find(String i) {
    try {
      return emps.firstWhere((e) => e.id.toUpperCase() == i.trim().toUpperCase());
    } catch (_) {
      return null;
    }
  }

  Record? open(String i) {
    try {
      return recs.firstWhere((r) =>
          r.empId.toUpperCase() == i.toUpperCase() &&
          r.date == date &&
          r.timeOut == null);
    } catch (_) {
      return null;
    }
  }

  Future<void> pickQRCode() async {
    try {
      setState(() => isProcessing = true);
      
      final XFile? image = await _picker.pickImage(source: ImageSource.gallery);
      setState(() => isProcessing = false);
      
      if (image == null) return;

      if (!mounted) return;
      
      // Show dialog to enter employee ID
      showDialog(
        context: context,
        builder: (ctx) => _buildIDDialog(ctx),
      );
    } catch (e) {
      setState(() => isProcessing = false);
      if (!mounted) return;
      msg('Error picking image');
    }
  }

  Widget _buildIDDialog(BuildContext context) {
    String tempId = '';
    return AlertDialog(
      title: const Text('Enter Employee ID'),
      content: TextField(
        onChanged: (v) => tempId = v.toUpperCase(),
        decoration: const InputDecoration(
          hintText: 'Employee ID',
          border: OutlineInputBorder(),
        ),
        textCapitalization: TextCapitalization.characters,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(context);
            final e = find(tempId);
            if (e != null) {
              clock(e);
            } else {
              msg('Employee not found');
            }
          },
          child: const Text('Clock In'),
        ),
      ],
    );
  }

  void clock(Emp e) {
    final o = open(e.id);
    if (o != null) {
      o.timeOut = time;
      emp = e;
      rec = o;
      save();
      back();
      return;
    }

    recs.add(Record(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      empId: e.id,
      empName: e.name,
      date: date,
      timeIn: time,
      loc: 'Co',
    ));
    emp = e;
    rec = recs.last;
    save();
    back();
  }

  void manualPunch(Emp e) {
    final o = open(e.id);
    if (o == null) {
      // No existing open record: clock in manually
      recs.add(Record(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        empId: e.id,
        empName: e.name,
        date: date,
        timeIn: time,
        loc: 'Ma',
      ));
      emp = e;
      rec = recs.last;
      save();
      msg('Manual clock in successful');
      back();
      return;
    }

    // Existing open record: clock out manually
    o.timeOut = time;
    emp = e;
    rec = o;
    save();
    msg('Manual clock out successful');
    back();
  }

  bool ok(String v) =>
      RegExp(r'^(0[1-9]|1[0-2]):[0-5][0-9]\s(AM|PM)$', caseSensitive: false)
          .hasMatch(v.trim().toUpperCase());

  void onsite() {
    if (onsiteId.isEmpty || site.isEmpty || tin.isEmpty || tout.isEmpty) {
      msg('Fill all fields');
      return;
    }
    if (!ok(tin) || !ok(tout)) {
      msg('Time format: HH:MM AM/PM');
      return;
    }

    final e = find(onsiteId);
    if (e == null) {
      msg('Employee not found');
      return;
    }

    recs.add(Record(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      empId: e.id,
      empName: e.name,
      date: date,
      timeIn: tin.toUpperCase(),
      timeOut: tout.toUpperCase(),
      loc: 'On',
      site: site,
    ));
    emp = e;
    rec = recs.last;
    save();
    back();
    onsiteId = '';
    site = '';
    tin = '';
    tout = '';
  }

  void back() {
    setState(() => view = View.success);
    Future.delayed(const Duration(seconds: 3), () {
      if (!mounted) return;
      setState(() {
        view = View.home;
        rec = null;
        emp = null;
      });
    });
  }

  void msg(String m) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: view == View.home,
      onPopInvokedWithResult: (_, __) {
        if (view != View.home) setState(() => view = View.home);
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          toolbarHeight: 100,
          centerTitle: true,
          title: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              SizedBox(
                height: 80,
                child: Image.asset(
                  'assets/header_logo.png',
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stackTrace) => const Icon(Icons.image_not_supported, color: Colors.grey, size: 40),
                ),
              ),

          
            ],
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (view == View.home) ...[
                Container(
                  padding: const EdgeInsets.all(1),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'REMINDER: For onsite service, click ONSITE SERVICE to time out. Don\'t forget to TIME OUT after office or during onsite service because your attendance serves as your activity',
                    style: TextStyle(fontSize: 12, color: Colors.green[700]),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 36),
                Text(
                  'Upload your QR',
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    color: const Color(0xFF2ecc71),
                    fontWeight: FontWeight.w900,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFF2ecc71), width: 2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.qr_code_2, size: 160, color: const Color(0xFF2ecc71)),
                      const SizedBox(height: 1),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: isProcessing ? null : pickQRCode,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2ecc71),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: Text(
                    isProcessing ? 'PROCESSING...' : 'UPLOAD',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 48),
                OutlinedButton(
                  onPressed: () => setState(() { view = View.onsite; onsiteId = ''; site = ''; tin = ''; tout = ''; }),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF2ecc71), width: 2),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('ONSITE SERVICE', style: TextStyle(color: Color(0xFF2ecc71), fontWeight: FontWeight.bold, fontSize: 14)),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => setState(() { view = View.logout; logId = ''; }),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: Color(0xFF2ecc71), width: 2),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('MANUAL INPUT', style: TextStyle(color: Color(0xFF2ecc71), fontWeight: FontWeight.bold, fontSize: 14)),
                ),
              ] else if (view == View.success && emp != null && rec != null) ...[
                const SizedBox(height: 16),
                Text(
                  rec!.timeOut == null ? 'You\'re Clocked In!' : 'You\'re Clocked Out!',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    color: const Color(0xFF2ecc71),
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                Text(
                  'Make sure you screenshot this for proof of attendance',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFF2ecc71), width: 2),
                    borderRadius: BorderRadius.circular(8),
                    color: Colors.green[50],
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.account_circle, size: 80, color: Colors.grey[400]),
                      const SizedBox(height: 16),
                      Text(
                        emp!.name,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2ecc71),
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      _row('Time In', rec!.timeIn),
                      if (rec!.timeOut != null) _row('Time Out', rec!.timeOut!),
                      _row('Date', DateFormat('EEEE, MMMM d, yyyy').format(DateTime.parse(rec!.date))),
                    ],
                  ),
                ),
              ] else if (view == View.onsite) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'REMINDER: For onsite service, click ONSITE SERVICE to time out. Don\'t forget to TIME OUT after office or during onsite service because your attendance serves as your activity',
                    style: TextStyle(fontSize: 12, color: Colors.green[700]),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Onsite Service',
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    color: const Color(0xFF2ecc71),
                    fontWeight: FontWeight.w900,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextField(
                  onChanged: (v) => setState(() => onsiteId = v.toUpperCase()),
                  decoration: InputDecoration(
                    labelText: 'EMPLOYEE ID',
                    labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                  textCapitalization: TextCapitalization.characters,
                ),
                const SizedBox(height: 16),
                TextField(
                  onChanged: (v) => setState(() => site = v),
                  decoration: InputDecoration(
                    labelText: 'SITE',
                    labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  onChanged: (v) => setState(() => tin = v),
                  decoration: InputDecoration(
                    labelText: 'TIME IN',
                    hintText: '08:30 AM',
                    labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                  textCapitalization: TextCapitalization.characters,
                ),
                const SizedBox(height: 16),
                TextField(
                  onChanged: (v) => setState(() => tout = v),
                  decoration: InputDecoration(
                    labelText: 'TIME OUT',
                    hintText: '05:00 PM',
                    labelStyle: const TextStyle(fontWeight: FontWeight.bold),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                  textCapitalization: TextCapitalization.characters,
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: onsite,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2ecc71),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('SAVE SCHEDULE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => setState(() => view = View.home),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('CANCEL', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
                ),
              ] else if (view == View.logout) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'REMINDER: For onsite service, click ONSITE SERVICE to time out. Don\'t forget to TIME OUT after office or during onsite service because your attendance serves as your activity',
                    style: TextStyle(fontSize: 12, color: Colors.green[700]),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Input your Employee ID',
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    color: const Color(0xFF2ecc71),
                    fontWeight: FontWeight.w900,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                TextField(
                  onChanged: (v) => setState(() => logId = v.toUpperCase()),
                  onSubmitted: (_) {
                    final e = find(logId);
                    if (e != null) manualPunch(e);
                  },
                  decoration: InputDecoration(
                    hintText: 'Enter Employee ID',
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                  textCapitalization: TextCapitalization.characters,
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: () {
                    final e = find(logId);
                    if (e != null) manualPunch(e);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2ecc71),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('ENTER', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => setState(() => view = View.home),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('CANCEL', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 14)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(String l, String v) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(l, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        Expanded(child: Text(v, textAlign: TextAlign.end, style: const TextStyle(fontSize: 14))),
      ],
    ),
  );
}
