import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'web_position.dart';

const macLocationChannel = MethodChannel('agritech/location');

const _apiOverride = String.fromEnvironment('API_BASE', defaultValue: '');

// Node.js address. A browser page uses its own address.
String get apiBase {
  if (_apiOverride.isNotEmpty) return _apiOverride;
  if (kIsWeb) return Uri.base.origin;
  return 'http://127.0.0.1:3000';
}

const _placeKey = 'agritech.place';

// Saves latitude, longitude, and the place name on this device.
Future<void> rememberPlace(double latitude, double longitude, String place) async {
  final name = place.trim();
  if (name.isEmpty) return;
  writeBrowserPlace(latitude, longitude, name);
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(
    _placeKey,
    jsonEncode({'latitude': latitude, 'longitude': longitude, 'place': name}),
  );
}

Future<({double latitude, double longitude, String place})?> loadRememberedPlace() async {
  final browser = readBrowserPlace();
  if (browser != null && browser.place.trim().isNotEmpty) return browser;
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_placeKey);
  if (raw == null) return browser;
  final data = jsonDecode(raw);
  if (data is! Map) return browser;
  final latitude = (data['latitude'] as num?)?.toDouble();
  final longitude = (data['longitude'] as num?)?.toDouble();
  if (latitude == null || longitude == null) return browser;
  return (latitude: latitude, longitude: longitude, place: '${data['place'] ?? ''}');
}

const advice = {
  'wheat': ['450–650 mm', '15 November–15 December', 'MEWA and FAO'],
  'barley': ['450–650 mm', '15 November–15 December', 'MEWA and FAO'],
  'corn': ['500–800 mm', 'Warm local window, avoid frost', 'FAO'],
  'sorghum': ['450–650 mm', 'Warm local window', 'FAO'],
  'tomato': ['400–800 mm', 'Avoid extreme heat and frost', 'FAO'],
};

const npkRanges = {
  'nitrogen_gkg': [0.0, 2.663870988077275],
  'phosphorus_ppm': [0.0, 54.732627828968525],
  'potassium_ppm': [64.35008160263845, 401.7065956221852],
};

const shellGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFF0F1F16), Color(0xFF153528), Color(0xFF0D1C15), Color(0xFF08120E)],
  stops: [0, 0.38, 0.72, 1],
);

void main() {
  runApp(const AgriTechApp());
}

// Local account and notification switches. No server account is created.
class Session extends ChangeNotifier {
  static const _key = 'agritech.account';

  Map<String, dynamic>? result;
  String profileName = 'Farmer profile';
  String email = '';
  String _password = '';
  bool loggedIn = false;
  bool alerts = true;
  bool sms = false;
  bool quietHours = false;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw != null) {
      final data = jsonDecode(raw);
      if (data is Map) {
        profileName = '${data['name'] ?? profileName}';
        email = '${data['email'] ?? ''}';
        _password = '${data['password'] ?? ''}';
        loggedIn = data['loggedIn'] == true && email.isNotEmpty;
        alerts = data['alerts'] != false;
        sms = data['sms'] == true;
        quietHours = data['quietHours'] == true;
      }
    }
    notifyListeners();
  }

  Future<void> _write() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'name': profileName,
        'email': email,
        'password': _password,
        'loggedIn': loggedIn,
        'alerts': alerts,
        'sms': sms,
        'quietHours': quietHours,
      }),
    );
  }

  String? createAccount(String name, String nextEmail, String password) {
    final cleanName = name.trim();
    final cleanEmail = nextEmail.trim();
    if (cleanName.isEmpty) return 'Enter a name.';
    if (!_emailOk(cleanEmail)) return 'Enter an email address.';
    if (password.length < 4) return 'Use at least 4 characters for the password.';
    profileName = cleanName;
    email = cleanEmail;
    _password = password;
    loggedIn = true;
    notifyListeners();
    _write();
    return null;
  }

  String? logIn(String nextEmail, String password) {
    if (email.isEmpty || _password.isEmpty) return 'Create an account first.';
    if (nextEmail.trim() != email || password != _password) return 'Email or password is not correct.';
    loggedIn = true;
    notifyListeners();
    _write();
    return null;
  }

  String? updateAccount(String nextEmail, String password) {
    if (!loggedIn) return 'Log in first.';
    final cleanEmail = nextEmail.trim().isEmpty ? email : nextEmail.trim();
    if (!_emailOk(cleanEmail)) return 'Enter an email address.';
    if (password.isNotEmpty && password.length < 4) return 'Use at least 4 characters for the password.';
    email = cleanEmail;
    if (password.isNotEmpty) _password = password;
    notifyListeners();
    _write();
    return null;
  }

  bool _emailOk(String value) => value.contains('@') && value.contains('.');

  void saveResult(Map<String, dynamic> value) {
    result = value;
    notifyListeners();
  }

  void setAlerts(bool value) {
    alerts = value;
    notifyListeners();
    _write();
  }

  void setSms(bool value) {
    sms = value;
    notifyListeners();
    _write();
  }

  void setQuietHours(bool value) {
    quietHours = value;
    notifyListeners();
    _write();
  }
}

class AgriTechApp extends StatefulWidget {
  const AgriTechApp({super.key});

  @override
  State<AgriTechApp> createState() => _AgriTechAppState();
}

class _AgriTechAppState extends State<AgriTechApp> {
  final session = Session();

  @override
  void initState() {
    super.initState();
    session.load();
  }

  @override
  void dispose() {
    session.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = GoogleFonts.sourceSans3TextTheme(ThemeData.dark().textTheme).apply(
      bodyColor: Colors.white,
      displayColor: Colors.white,
    );
    return SessionScope(
      session: session,
      child: MaterialApp(
        title: 'AgriTech',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF08120E),
          textTheme: text,
          splashFactory: NoSplash.splashFactory,
        ),
        builder: (context, child) {
          final page = child ?? const SizedBox.shrink();
          final phoneScreen = kIsWeb && MediaQuery.sizeOf(context).width < 700;
          if (phoneScreen) return page;
          return PhoneFrame(child: page);
        },
        home: const ShellPage(),
      ),
    );
  }
}

class SessionScope extends InheritedNotifier<Session> {
  const SessionScope({super.key, required Session session, required super.child})
      : super(notifier: session);

  static Session of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<SessionScope>()!.notifier!;
  }
}

class PhoneFrame extends StatelessWidget {
  const PhoneFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF101410),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = math.min(420.0, math.max(320.0, constraints.maxWidth - 24));
          final height = math.min(880.0, math.max(640.0, constraints.maxHeight - 24));
          return Center(
            child: Container(
              width: width,
              height: height,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: const Color(0xFF08120E),
                borderRadius: BorderRadius.circular(28),
                border: Border.all(color: const Color(0xFF1C1C1C), width: 6),
              ),
              child: child,
            ),
          );
        },
      ),
    );
  }
}

class ShellPage extends StatefulWidget {
  const ShellPage({super.key});

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> {
  var tab = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      HomePage(onOpen: (index) => setState(() => tab = index)),
      const ResultsPage(embedded: true),
      const ProfilePage(),
    ];
    return AppShell(
      tab: tab,
      onTab: (index) => setState(() => tab = index),
      body: pages[tab],
    );
  }
}

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.body, required this.tab, required this.onTab});

  final Widget body;
  final int tab;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: shellGradient),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(bottom: false, child: body),
        bottomNavigationBar: BottomNav(tab: tab, onTab: onTab),
      ),
    );
  }
}

class BottomNav extends StatelessWidget {
  const BottomNav({super.key, required this.tab, required this.onTab});

  final int tab;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0x8508160E),
        border: Border(top: BorderSide(color: Color(0x24FFFFFF))),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _item(0, Icons.home_rounded, 'Home'),
          _item(1, Icons.pie_chart_rounded, 'Results'),
          _item(2, Icons.person_rounded, 'Profile'),
        ],
      ),
    );
  }

  Widget _item(int index, IconData icon, String label) {
    final active = tab == index;
    final color = active ? const Color(0xFFC8E6C9) : const Color(0x85FFFFFF);
    return InkWell(
      onTap: () => onTab(index),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }
}

// Home screen, in English. No crop is recommended here.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.onOpen});

  final ValueChanged<int> onOpen;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset('assets/images/home-hero-countryside.png', fit: BoxFit.cover, alignment: Alignment.center),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x59000000), Color(0x00000000), Color(0x26000000)],
              stops: [0, 0.42, 1],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 16, 28, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Center(child: BrandLogo(onLight: true)),
              const Spacer(flex: 4),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0x332E7D32),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0x99C8E6C9)),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Welcome back',
                        textAlign: TextAlign.left,
                        style: GoogleFonts.fraunces(
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          height: 1.05,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Location-based crop recommendations and a clear view of your field insights.',
                        textAlign: TextAlign.left,
                        style: TextStyle(color: Colors.white, fontSize: 16, height: 1.45, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0x6643A047),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.fromLTRB(22, 12, 16, 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: Color(0xCCD5EBB4)),
                  ),
                  elevation: 0,
                ),
                onPressed: () {
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const LocationPage()));
                },
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Start analysis', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    SizedBox(width: 8),
                    Icon(Icons.chevron_right_rounded, size: 18),
                  ],
                ),
              ),
              const Spacer(flex: 4),
            ],
          ),
        ),
      ],
    );
  }
}

class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.onLight = false});

  final bool onLight;

  @override
  Widget build(BuildContext context) {
    final title = onLight ? const Color(0xFF143024) : const Color(0xFFD5EBB4);
    final sub = onLight ? const Color(0xFF1E4634) : const Color(0xFFC5DE9E);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset('assets/images/logo-mark.png', height: 74),
        const SizedBox(height: 6),
        Text(
          'AgriTech',
          style: GoogleFonts.fraunces(fontSize: 26, fontWeight: FontWeight.w600, color: title, letterSpacing: 0.4, height: 1),
        ),
        const SizedBox(height: 2),
        Text(
          'SMART AGRI-RECOMMENDATION',
          style: GoogleFonts.sourceSans3(fontSize: 10, fontWeight: FontWeight.w600, letterSpacing: 1.1, color: sub),
        ),
      ],
    );
  }
}

class LeafLabel extends StatelessWidget {
  const LeafLabel({super.key});

  @override
  Widget build(BuildContext context) {
    return const Center(child: BrandLogo());
  }
}

// Back arrow on the screens opened from Profile.
class GlassHeader extends StatelessWidget {
  const GlassHeader({super.key, required this.title, this.showBack = true, this.logo = false});

  final String title;
  final bool showBack;
  final bool logo;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x38FFFFFF)),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: showBack ? () => Navigator.maybePop(context) : null,
            icon: Icon(Icons.arrow_back_rounded, color: showBack ? Colors.white : Colors.transparent),
          ),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (logo) ...[
                  Image.asset('assets/images/logo-mark.png', height: 28),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    title,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.fraunces(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

// Map, typed coordinates, or the device position.
class LocationPage extends StatefulWidget {
  const LocationPage({super.key});

  @override
  State<LocationPage> createState() => _LocationPageState();
}

class _LocationPageState extends State<LocationPage> {
  final mapController = MapController();
  final lat = TextEditingController(text: '24.71');
  final lon = TextEditingController(text: '46.68');
  final phosphorus = TextEditingController();
  final potassium = TextEditingController();
  final ph = TextEditingController();
  var point = const LatLng(24.71, 46.68);
  String statusTitle = 'Ready';
  String statusMessage = 'Use current location, or tap the map to move the pin.';
  var locating = false;
  var needsSettings = false;
  String? error;
  String placeName = '';
  var _lookup = 0;

  @override
  void initState() {
    super.initState();
    restorePlace();
    prepareBrowserLocation(
      onStart: () {
        if (!mounted) return;
        setState(() {
          locating = true;
          needsSettings = false;
          error = null;
          statusTitle = 'Finding location';
          statusMessage = 'Allow location if the browser asks.';
        });
      },
      onFix: (latitude, longitude) {
        if (!mounted) return;
        movePin(
          LatLng(latitude, longitude),
          title: 'Current location',
          message: 'The pin and the numbers below are your current location.',
        );
        setState(() => locating = false);
      },
      onError: (message) {
        if (!mounted) return;
        final denied = message.toLowerCase().contains('denied');
        setState(() {
          locating = false;
          needsSettings = denied;
          statusTitle = denied ? 'Location is off' : 'Ready';
          statusMessage = denied
              ? 'Location access is off. You can place the pin on the map.'
              : 'Tap the map to place the pin.';
        });
      },
    );
  }

  @override
  void dispose() {
    lat.dispose();
    lon.dispose();
    phosphorus.dispose();
    potassium.dispose();
    ph.dispose();
    super.dispose();
  }

  Future<void> restorePlace() async {
    final saved = await loadRememberedPlace();
    if (!mounted) return;
    if (saved != null) {
      setState(() {
        point = LatLng(saved.latitude, saved.longitude);
        lat.text = saved.latitude.toStringAsFixed(5);
        lon.text = saved.longitude.toStringAsFixed(5);
        placeName = saved.place;
      });
      try {
        mapController.move(point, 14);
      } catch (_) {}
    }
    lookupPlace(point);
  }

  void movePin(LatLng next, {String? title, String? message}) {
    setState(() {
      point = next;
      lat.text = next.latitude.toStringAsFixed(5);
      lon.text = next.longitude.toStringAsFixed(5);
      statusTitle = title ?? 'Location set';
      statusMessage = message ?? 'Pin updated. You can continue.';
      needsSettings = false;
      error = null;
    });
    try {
      mapController.move(next, 14);
    } catch (_) {}
    lookupPlace(next);
  }

  Future<void> lookupPlace(LatLng next) async {
    final id = ++_lookup;
    try {
      final response = await http
          .get(Uri.parse('$apiBase/place?lat=${next.latitude}&lon=${next.longitude}'))
          .timeout(const Duration(seconds: 8));
      if (!mounted || id != _lookup) return;
      final decoded = jsonDecode(response.body);
      final place = decoded is Map ? '${decoded['place'] ?? ''}'.trim() : '';
      if (place.isEmpty) return;
      setState(() => placeName = place);
      rememberPlace(next.latitude, next.longitude, place);
    } catch (_) {}
  }

  Future<LatLng?> _macFix() async {
    try {
      final raw = await macLocationChannel.invokeMapMethod<String, dynamic>('current');
      final latitude = (raw?['latitude'] as num?)?.toDouble();
      final longitude = (raw?['longitude'] as num?)?.toDouble();
      if (latitude == null || longitude == null) return null;
      return LatLng(latitude, longitude);
    } catch (_) {
      return null;
    }
  }

  Future<void> useCurrentLocation() async {
    final mac = !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;
    setState(() {
      locating = true;
      needsSettings = false;
      error = null;
      statusTitle = 'Finding location';
      statusMessage = mac ? 'Looking up this Mac’s location.' : 'Allow location if the browser asks.';
    });
    try {
      if (mac) {
        final here = await _macFix().timeout(const Duration(seconds: 50), onTimeout: () => null);
        if (!mounted) return;
        if (here == null) {
          setState(() {
            statusTitle = 'Ready';
            statusMessage = 'Tap the map to place the pin.';
          });
          return;
        }
        movePin(
          here,
          title: 'Current location',
          message: 'The pin and the numbers below are your current location.',
        );
        return;
      }
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        throw Exception('Location services are turned off in System Settings.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        needsSettings = true;
        throw Exception('Location access is off. You can place the pin on the map.');
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 15)),
      );
      if (!mounted) return;
      movePin(
        LatLng(position.latitude, position.longitude),
        title: 'Current location',
        message: 'The pin and the numbers below are your current location.',
      );
    } catch (err) {
      if (!mounted) return;
      final raw = err is PlatformException ? '${err.code} ${err.message ?? ''}' : err.toString();
      final denied = raw.toLowerCase().contains('denied');
      setState(() {
        needsSettings = denied;
        statusTitle = denied ? 'Location is off' : 'Ready';
        statusMessage = denied
            ? 'Location access is off. You can place the pin on the map.'
            : 'Tap the map to place the pin.';
      });
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  Future<void> continueAnalysis() async {
    final latitude = double.tryParse(lat.text);
    final longitude = double.tryParse(lon.text);
    if (latitude == null || longitude == null) {
      setState(() => error = 'Enter a latitude and a longitude.');
      return;
    }
    final body = <String, dynamic>{'latitude': latitude, 'longitude': longitude, 'top_k': 5};
    final p = double.tryParse(phosphorus.text);
    final k = double.tryParse(potassium.text);
    if (phosphorus.text.trim().isNotEmpty && p != null) body['phosphorus_ppm'] = p;
    if (potassium.text.trim().isNotEmpty && k != null) body['potassium_ppm'] = k;
    if (placeName.trim().isNotEmpty) {
      body['place'] = placeName.trim();
      await rememberPlace(latitude, longitude, placeName.trim());
    }
    final payload = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(builder: (_) => ProcessingPage(body: body)),
    );
    if (!mounted || payload == null) return;
    SessionScope.of(context).saveResult(payload);
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const ResultsPage(showBack: true)));
  }

  @override
  Widget build(BuildContext context) {
    return AppShell(
      tab: 0,
      onTab: (index) {
        Navigator.pop(context);
      },
      body: Column(
        children: [
          const GlassHeader(title: 'Select Location', logo: true),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              children: [
          GlassPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: SizedBox(
                      height: 250,
                      child: FlutterMap(
                        mapController: mapController,
                        options: MapOptions(
                          initialCenter: point,
                          initialZoom: 10,
                          onTap: (_, next) => movePin(next),
                        ),
                        children: [
                          TileLayer(
                            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.agritech.app',
                          ),
                          MarkerLayer(
                            markers: [
                              Marker(
                                point: point,
                                width: 36,
                                height: 36,
                                child: const Icon(Icons.location_on, color: Color(0xFF2E7D32), size: 36),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text('Tap the map to move the pin.', style: TextStyle(color: Color(0xB3FFFFFF), fontSize: 13)),
                  const SizedBox(height: 14),
                  browserLocateButton() ??
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0x38FFFFFF)),
                          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                        ),
                        onPressed: locating ? null : useCurrentLocation,
                        icon: Icon(locating ? Icons.hourglass_top_rounded : Icons.my_location_rounded, size: 18),
                        label: Text(locating ? 'Finding location…' : 'Use current location'),
                      ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.location_on_rounded, color: Color(0xFFC8E6C9)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(statusTitle, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(statusMessage, style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 13)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (needsSettings)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: OutlinedButton(
                        onPressed: Geolocator.openAppSettings,
                        child: const Text('Open Settings'),
                      ),
                    ),
                  if (placeName.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(placeName, style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _field('Latitude', lat)),
                      const SizedBox(width: 10),
                      Expanded(child: _field('Longitude', lon)),
                    ],
                  ),
                  const Text(
                    'Optional soil test. Leave blank to use the regional value.',
                    style: TextStyle(color: Color(0xB3FFFFFF), fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _field('Phosphorus (ppm)', phosphorus, hint: 'Optional')),
                      const SizedBox(width: 10),
                      Expanded(child: _field('Potassium (ppm)', potassium, hint: 'Optional')),
                    ],
                  ),
                  _field('pH', ph, hint: 'Optional'),
                  if (_phWarning != null) Text(_phWarning!, style: const TextStyle(color: Color(0xFFFFCC80))),
                  if (error != null) Text(error!, style: const TextStyle(color: Color(0xFFFF8A80))),
                ],
              ),
            ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: SizedBox(
              width: double.infinity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  gradient: const LinearGradient(colors: [Color(0xEB2E7D32), Color(0xF000695C)]),
                ),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    shadowColor: Colors.transparent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: continueAnalysis,
                  child: const Text('Continue', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String? get _phWarning {
    final text = ph.text.trim();
    if (text.isEmpty) return null;
    final value = double.tryParse(text);
    if (value == null || value < 4.30 || value > 8.48) {
      return 'pH $text is outside the training range, 4.30 to 8.48.';
    }
    return null;
  }

  Widget _field(String label, TextEditingController controller, {String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 13, color: Color(0xD9FFFFFF))),
          const SizedBox(height: 4),
          TextField(
            controller: controller,
            onChanged: (_) => setState(() {}),
            keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: Color(0x66FFFFFF)),
              isDense: true,
              filled: true,
              fillColor: const Color(0x1AFFFFFF),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0x38FFFFFF))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0x38FFFFFF))),
            ),
          ),
        ],
      ),
    );
  }
}

class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0x1FFFFFFF),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0x47FFFFFF)),
      ),
      child: child,
    );
  }
}

// Stays open for at least five seconds. This is a screen wait.
class ProcessingPage extends StatefulWidget {
  const ProcessingPage({super.key, required this.body});

  final Map<String, dynamic> body;

  @override
  State<ProcessingPage> createState() => _ProcessingPageState();
}

class _ProcessingPageState extends State<ProcessingPage> {
  String? error;
  var finished = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    final started = DateTime.now();
    if (error != null && mounted) setState(() => error = null);
    try {
      final response = await http
          .post(
            Uri.parse('$apiBase/recommend'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(widget.body),
          )
          .timeout(const Duration(seconds: 45));
      final decodedRaw = jsonDecode(response.body);
      if (decodedRaw is! Map) {
        throw Exception('The server did not return JSON.');
      }
      final decoded = Map<String, dynamic>.from(decodedRaw);
      if (response.statusCode != 200) {
        throw Exception(decoded['error'] ?? 'Request failed.');
      }
      final remain = const Duration(seconds: 5) - DateTime.now().difference(started);
      if (remain > Duration.zero) await Future.delayed(remain);
      if (!mounted || finished) return;
      finished = true;
      Navigator.pop(context, decoded);
    } catch (err) {
      if (!mounted || finished) return;
      setState(() => error = _processingMessage(err));
    }
  }

  String _processingMessage(Object err) {
    final text = err.toString();
    if (text.contains('TimeoutException')) {
      return 'The request took too long. Keep the Python and Node windows open, then try again.';
    }
    if (text.contains('Connection') || text.contains('SocketException') || text.contains('ClientException')) {
      return 'The server did not respond. Keep the Python service and the Node window on port 3000 open.';
    }
    return text.replaceFirst('Exception: ', '');
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: shellGradient),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              children: [
                const Spacer(),
                const BrandLogo(),
                const SizedBox(height: 18),
                Text('Processing…', style: GoogleFonts.fraunces(fontSize: 32, fontWeight: FontWeight.w600)),
                const SizedBox(height: 28),
                if (error == null)
                  const SizedBox(
                    width: 54,
                    height: 54,
                    child: CircularProgressIndicator(strokeWidth: 3, color: Color(0xFFC8E6C9)),
                  ),
                const SizedBox(height: 22),
                Text(
                  error ?? 'Reading weather and soil for your location, then running the selected SVM.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xD9FFFFFF), fontSize: 15, height: 1.45),
                ),
                const SizedBox(height: 18),
                if (error != null)
                  TextButton(
                    onPressed: _run,
                    child: const Text('Retry'),
                  ),
                TextButton(
                  onPressed: () {
                    finished = true;
                    Navigator.pop(context);
                  },
                  child: const Text('Back to location'),
                ),
                const Spacer(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// Five ranked crops. These scores belong to this request only.
class ResultsPage extends StatelessWidget {
  const ResultsPage({super.key, this.showBack = false, this.embedded = false});

  final bool showBack;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final rows = (session.result?['recommendations'] as List<dynamic>? ?? []);
    final features = ((session.result?['inputs'] as Map?)?['features'] as Map?) ?? {};
    final body = ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          GlassHeader(
            title: 'Results',
            showBack: showBack,
            logo: true,
          ),
          if (features.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('About this location', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            _metricGrid(features, session.result),
          ],
          const SizedBox(height: 18),
          const Text('RECOMMENDATIONS', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: Color(0xFFC8E6C9))),
          const SizedBox(height: 12),
          if (rows.isNotEmpty && session.alerts && !session.quietHours)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                session.sms ? 'Alert: recommendation ready. SMS is on for this device.' : 'Alert: recommendation ready.',
                style: const TextStyle(color: Color(0xFFC8E6C9)),
              ),
            ),
          if (rows.isNotEmpty && session.quietHours)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('Quiet hours are on, so the alert is hidden.', style: TextStyle(color: Color(0xB3FFFFFF))),
            ),
          if (rows.isEmpty)
            const Text(
              'No recommendation yet. Start an analysis from Home.',
              style: TextStyle(color: Color(0xB3FFFFFF)),
            ),
          for (var i = 0; i < rows.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _ResultCard(
                index: i,
                row: rows[i] as Map<String, dynamic>,
                features: Map<String, dynamic>.from(features),
              ),
            ),
        ],
    );
    if (embedded) return body;
    return AppShell(
      tab: 1,
      onTab: (_) {
        if (showBack) Navigator.pop(context);
      },
      body: body,
    );
  }

  Widget _metricGrid(Map features, Map<String, dynamic>? result) {
    String text(Object? value, int digits) {
      final parsed = value is num ? value.toDouble() : double.tryParse('$value');
      if (parsed == null) return '—';
      return parsed.toStringAsFixed(digits);
    }

    final tiles = [
      ['Lat', text(result?['latitude'], 2)],
      ['Lon', text(result?['longitude'], 2)],
      ['Temp', '${text(features['temp_c'], 1)}°C'],
      ['Humidity', '${text(features['rh_pct'], 0)}%'],
      ['Rain', '${text(features['rain_mm'], 1)} mm'],
      ['N', text(features['nitrogen_gkg'], 2)],
      ['P', '${text(features['phosphorus_ppm'], 1)} ppm'],
      ['K', '${text(features['potassium_ppm'], 0)} ppm'],
      ['pH', text(features['ph'], 1)],
      ['Moisture', text(features['soil_moisture_m3m3'], 3)],
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final tile in tiles)
              Container(
                width: width,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0x1AFFFFFF),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0x33FFFFFF)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tile[0], style: const TextStyle(fontSize: 11, letterSpacing: 0.6, color: Color(0xFFC8E6C9), fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(tile[1], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.index, required this.row, required this.features});

  final int index;
  final Map<String, dynamic> row;
  final Map<String, dynamic> features;

  @override
  Widget build(BuildContext context) {
    final crop = '${row['crop'] ?? ''}'.toLowerCase();
    final score = row['match_score'] is num ? (row['match_score'] as num).toDouble() : 0.0;
    final hero = index == 0;
    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => CropPage(crop: crop, score: score, features: features)),
        );
      },
      child: Container(
        padding: EdgeInsets.fromLTRB(hero ? 18 : 16, hero ? 18 : 14, 14, hero ? 18 : 14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: hero ? const Color(0x29FFFFFF) : const Color(0x1AFFFFFF),
          border: Border.all(color: hero ? const Color(0x47FFFFFF) : const Color(0x38FFFFFF)),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 28,
              child: Text('${index + 1}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF80CBC4))),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.asset('assets/images/crop-icon-$crop.png', width: 42, height: 42, fit: BoxFit.cover),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_title(crop), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  const Text('Match score', style: TextStyle(color: Color(0x8CFFFFFF), fontSize: 13)),
                ],
              ),
            ),
            ScoreDonut(score: score),
          ],
        ),
      ),
    );
  }
}

class ScoreDonut extends StatelessWidget {
  const ScoreDonut({super.key, required this.score});

  final double score;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 64,
      height: 64,
      child: CustomPaint(
        painter: _DonutPainter(score.clamp(0, 100) / 100),
        child: Center(
          child: Text('${score.toStringAsFixed(2)}%', textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.fraction);

  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = const Color(0x33FFFFFF);
    canvas.drawArc(rect.deflate(4), 0, math.pi * 2, false, paint);
    paint.color = const Color(0xFF81C784);
    canvas.drawArc(rect.deflate(4), -math.pi / 2, math.pi * 2 * fraction, false, paint);
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => oldDelegate.fraction != fraction;
}

class CropPage extends StatelessWidget {
  const CropPage({super.key, required this.crop, required this.score, required this.features});

  final String crop;
  final double score;
  final Map<String, dynamic> features;

  @override
  Widget build(BuildContext context) {
    final note = advice[crop];
    final temp = features['temp_c'];
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: shellGradient),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 16, 8),
                child: Row(
                  children: [
                    IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back_rounded)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Crop details', style: TextStyle(color: Color(0xB3FFFFFF), fontSize: 12)),
                        Text(_title(crop), style: GoogleFonts.fraunces(fontSize: 24, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Image.asset('assets/images/$crop-hero.png', height: 220, width: double.infinity, fit: BoxFit.cover),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    _dataCard('Match score', '${score.toStringAsFixed(2)}%'),
                    if (note != null)
                      _dataCard('Water need', note[0], icon: Icons.water_drop_rounded, iconColor: const Color(0xFF90CAF9), iconBg: const Color(0xCC1E3A5F)),
                    _dataCard('Temperature', temp is num ? '${temp.toStringAsFixed(1)}°C' : '—', icon: Icons.thermostat_rounded, iconColor: const Color(0xFFFFCC80), iconBg: const Color(0xCC5F340E)),
                    const SizedBox(height: 4),
                    _npk(features),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dataCard(String label, String value, {IconData? icon, Color? iconColor, Color? iconBg}) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0x12FFFFFF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x24FFFFFF)),
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label.toUpperCase(), style: const TextStyle(color: Color(0x8CC8E6C9), fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.6)),
                const SizedBox(height: 2),
                Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Color(0xFFE8F5E9))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _npk(Map<String, dynamic> features) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0x1AFFFFFF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x38FFFFFF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('NPK level', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          _bar('N', features['nitrogen_gkg'], npkRanges['nitrogen_gkg']!, ' g/kg', 2),
          _bar('P', features['phosphorus_ppm'], npkRanges['phosphorus_ppm']!, ' ppm', 0),
          _bar('K', features['potassium_ppm'], npkRanges['potassium_ppm']!, ' ppm', 0),
        ],
      ),
    );
  }

  Widget _bar(String letter, Object? raw, List<double> range, String unit, int digits) {
    final value = raw is num ? raw.toDouble() : double.tryParse('$raw');
    final fraction = value == null ? 0.0 : ((value - range[0]) / (range[1] - range[0])).clamp(0.0, 1.0);
    final label = value == null ? '—' : '${value.toStringAsFixed(digits)}$unit';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(width: 18, child: Text(letter, style: const TextStyle(fontWeight: FontWeight.w800))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: fraction,
                minHeight: 8,
                backgroundColor: const Color(0x33FFFFFF),
                color: const Color(0xFF81C784),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(width: 72, child: Text(label, textAlign: TextAlign.right, style: const TextStyle(fontSize: 12))),
        ],
      ),
    );
  }
}

// Opens account, farm units, and notification screens.
class ProfilePage extends StatelessWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
      children: [
        const GlassHeader(title: 'Profile', showBack: false, logo: true),
        const SizedBox(height: 16),
        GlassPanel(
          child: Column(
            children: [
              const CircleAvatar(radius: 28, backgroundColor: Color(0x332E7D32), child: Icon(Icons.person_rounded, color: Colors.white)),
              const SizedBox(height: 10),
              Text(session.profileName, style: GoogleFonts.fraunces(fontSize: 24, fontWeight: FontWeight.w600)),
              Text(
                session.loggedIn ? session.email : 'Manage your account and farm preferences',
                style: const TextStyle(color: Color(0xB3FFFFFF)),
              ),
              const SizedBox(height: 16),
              const Align(alignment: Alignment.centerLeft, child: Text('Settings', style: TextStyle(fontWeight: FontWeight.w700))),
              const SizedBox(height: 8),
              _setting(context, 'Create account', 'Name, email & password', Icons.person_add_alt_1_rounded, const AccountPage(create: true)),
              _setting(context, 'Account Settings', 'Password, email & security', Icons.manage_accounts_rounded, const AccountPage(create: false)),
              _setting(context, 'Farm Units', 'Plots, zones & labels', Icons.grid_view_rounded, const FarmPage()),
              _setting(context, 'Notification Preferences', 'Alerts, SMS & quiet hours', Icons.notifications_rounded, const NotificationsPage()),
            ],
          ),
        ),
      ],
    );
  }

  Widget _setting(BuildContext context, String title, String sub, IconData icon, Widget page) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: const Color(0xFFC8E6C9)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(sub, style: const TextStyle(color: Color(0xB3FFFFFF))),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => page)),
    );
  }
}

// Saves or checks the account on this device.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key, required this.create});

  final bool create;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  late final name = TextEditingController();
  final email = TextEditingController();
  final password = TextEditingController();
  String? error;
  var _filledEmail = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_filledEmail || widget.create) return;
    final session = SessionScope.of(context);
    if (session.loggedIn) email.text = session.email;
    _filledEmail = true;
  }

  @override
  void dispose() {
    name.dispose();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    final editing = !widget.create && session.loggedIn;
    final title = widget.create ? 'Create account' : (editing ? 'Account settings' : 'Log in');
    return AppShell(
      tab: 2,
      onTab: (_) => Navigator.pop(context),
      body: Column(
        children: [
          const GlassHeader(title: 'Account'),
          Expanded(
            child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
        children: [
          Text(title, style: GoogleFonts.fraunces(fontSize: 26, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          if (widget.create) _box('Name', name),
          _box('Email', email),
          _box(editing ? 'New password' : 'Password', password, obscure: true),
          if (error != null) Text(error!, style: const TextStyle(color: Color(0xFFFF8A80))),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF2E7D32)),
            onPressed: () {
              final problem = widget.create
                  ? session.createAccount(name.text, email.text, password.text)
                  : editing
                      ? session.updateAccount(email.text.isEmpty ? session.email : email.text, password.text)
                      : session.logIn(email.text, password.text);
              if (problem != null) {
                setState(() => error = problem);
                return;
              }
              Navigator.pop(context);
            },
            child: Text(widget.create ? 'Create account' : (editing ? 'Save' : 'Log in')),
          ),
        ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _box(String label, TextEditingController controller, {bool obscure = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        obscureText: obscure,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}

// Six preset places. Not a new recorded test.
class FarmPage extends StatelessWidget {
  const FarmPage({super.key});

  static const units = [
    ['Riyadh', 24.71, 46.68, 'Central'],
    ['Buraydah', 26.33, 43.97, 'Central'],
    ['Taif', 21.43, 40.51, 'Western highlands'],
    ['Jazan', 16.89, 42.55, 'Southern coast'],
    ['Abha', 18.22, 42.50, 'Southwest highlands'],
    ['Al-Ahsa', 25.38, 49.59, 'Eastern'],
  ];

  Future<void> openUnit(BuildContext context, List<Object> unit) async {
    final latitude = (unit[1] as num).toDouble();
    final longitude = (unit[2] as num).toDouble();
    final place = await cityName(latitude, longitude) ?? '${unit[0]}';
    await rememberPlace(latitude, longitude, place);
    if (!context.mounted) return;
    final payload = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => ProcessingPage(body: {
          'latitude': latitude,
          'longitude': longitude,
          'top_k': 5,
          'place': place,
        }),
      ),
    );
    if (!context.mounted || payload == null) return;
    SessionScope.of(context).saveResult(payload);
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const ResultsPage(showBack: true)));
  }

  @override
  Widget build(BuildContext context) {
    final place = SessionScope.of(context).result?['place'];
    return AppShell(
      tab: 2,
      onTab: (_) => Navigator.pop(context),
      body: Column(
        children: [
          const GlassHeader(title: 'Farm Units'),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              children: [
                const LeafLabel(),
                const SizedBox(height: 12),
                const Text('Plots, zones & labels', style: TextStyle(color: Color(0xB3FFFFFF), fontWeight: FontWeight.w700)),
                if (place != null) ...[
                  const SizedBox(height: 6),
                  Text('Last recommendation: $place.', style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 13)),
                ],
                const SizedBox(height: 12),
                for (final unit in units)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      color: const Color(0x1AFFFFFF),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(color: Color(0x38FFFFFF)),
                      ),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => openUnit(context, unit),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          child: Row(
                            children: [
                              const Icon(Icons.grid_view_rounded, color: Color(0xFFC8E6C9)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text('${unit[0]}', style: const TextStyle(fontWeight: FontWeight.w700)),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${unit[3]} · ${(unit[1] as num).toStringAsFixed(2)}, ${(unit[2] as num).toStringAsFixed(2)}',
                                      style: const TextStyle(color: Color(0xA6FFFFFF), fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.chevron_right_rounded, color: Color(0x73FFFFFF)),
                            ],
                          ),
                        ),
                      ),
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

// Saves the switches on this device. No SMS is sent.
class NotificationsPage extends StatelessWidget {
  const NotificationsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final session = SessionScope.of(context);
    return AppShell(
      tab: 2,
      onTab: (_) => Navigator.pop(context),
      body: Column(
        children: [
          const GlassHeader(title: 'Notifications'),
          Expanded(
            child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
        children: [
          const Text('Alerts, SMS & quiet hours', style: TextStyle(color: Color(0xB3FFFFFF))),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Alerts'),
            value: session.alerts,
            onChanged: session.setAlerts,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('SMS'),
            value: session.sms,
            onChanged: session.setSms,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Quiet hours'),
            value: session.quietHours,
            onChanged: session.setQuietHours,
          ),
        ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<String?> cityName(double latitude, double longitude) async {
  try {
    final response = await http
        .get(Uri.parse('$apiBase/place?lat=$latitude&lon=$longitude'))
        .timeout(const Duration(seconds: 8));
    final decoded = jsonDecode(response.body);
    final place = decoded is Map ? '${decoded['place'] ?? ''}'.trim() : '';
    if (place.isEmpty) return null;
    return place;
  } catch (_) {
    return null;
  }
}

String _title(String crop) {
  if (crop.isEmpty) return crop;
  return crop[0].toUpperCase() + crop.substring(1);
}
