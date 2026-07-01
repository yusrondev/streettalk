import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sound_stream/sound_stream.dart';

void main() {
  runApp(const StreetTalkApp());
}

// ─── Design Tokens ───────────────────────────────────────────────────────────
class AppColors {
  static const bg1 = Color(0xFF0A0A1A);
  static const bg2 = Color(0xFF12122A);
  static const bg3 = Color(0xFF1A1A3A);
  static const accent = Color(0xFF6C6FFF);
  static const accentSoft = Color(0x336C6FFF);
  static const green = Color(0xFF30D158);
  static const red = Color(0xFFFF453A);
  static const glass = Color(0x1AFFFFFF);
  static const glassBorder = Color(0x33FFFFFF);
  static const textPrimary = Color(0xFFFFFFFF);
  static const textSecondary = Color(0xFFAEAEB2);
  static const textTertiary = Color(0xFF636366);
}

// ─── App ─────────────────────────────────────────────────────────────────────
class StreetTalkApp extends StatelessWidget {
  const StreetTalkApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'StreetTalk',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: AppColors.bg1,
        colorScheme: const ColorScheme.dark(
          primary: AppColors.accent,
          secondary: AppColors.green,
        ),
      ),
      home: const MainScreen(),
    );
  }
}

// ─── Main Screen ─────────────────────────────────────────────────────────────
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen>
    with TickerProviderStateMixin {
  final Strategy strategy = Strategy.P2P_CLUSTER;
  final String userName = 'Rider_${Random().nextInt(1000)}';

  List<String> logs = [];
  Map<String, String> discoveredDevices = {};
  Map<String, ConnectionInfo> connectedDevices = {};

  bool isAdvertising = false;
  bool isDiscovering = false;
  bool isAdvertisingLoading = false;
  bool isDiscoveringLoading = false;

  final RecorderStream _recorder = RecorderStream();
  final PlayerStream _player = PlayerStream();
  bool isStreamingMic = false;

  // Animation controllers
  late AnimationController _pulseController;
  late AnimationController _scanController;
  late Animation<double> _pulseAnim;
  late Animation<double> _scanAnim;

  @override
  void initState() {
    super.initState();
    _requestPermissions();
    _initAudio();

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnim = Tween<double>(begin: 0.85, end: 1.15).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _scanController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    _scanAnim = Tween<double>(begin: 0.0, end: 1.0).animate(_scanController);
  }

  @override
  void dispose() {
    _recorder.stop();
    _player.stop();
    _pulseController.dispose();
    _scanController.dispose();
    super.dispose();
  }

  void _log(String message) {
    setState(() {
      logs.insert(
          0, '${DateTime.now().toIso8601String().substring(11, 19)} $message');
    });
  }

  Future<void> _initAudio() async {
    try {
      await _recorder.initialize();
      await _player.initialize();
      await _player.start();
      _log('Audio ready');

      _recorder.audioStream.listen((data) {
        if (connectedDevices.isNotEmpty && isStreamingMic) {
          for (String id in connectedDevices.keys) {
            Nearby().sendBytesPayload(id, data);
          }
        }
      });
    } catch (e) {
      _log('Audio error: $e');
    }
  }

  Future<void> _requestPermissions() async {
    Map<Permission, PermissionStatus> statuses = await [
      Permission.bluetooth,
      Permission.bluetoothAdvertise,
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.location,
      Permission.nearbyWifiDevices,
      Permission.microphone,
    ].request();

    bool allGranted = statuses.values.every((s) => s.isGranted);
    _log(allGranted ? 'All permissions granted' : 'Some permissions denied');
  }

  void _toggleMic() async {
    if (isStreamingMic) {
      await _recorder.stop();
      setState(() => isStreamingMic = false);
      _log('Mic OFF');
    } else {
      await _recorder.start();
      setState(() => isStreamingMic = true);
      _log('Mic ON — streaming…');
    }
  }

  void _startAdvertising() async {
    setState(() => isAdvertisingLoading = true);
    try {
      bool a = await Nearby().startAdvertising(
        userName,
        strategy,
        onConnectionInitiated: _onConnectionInit,
        onConnectionResult: (id, status) {
          _log('Ad: $id → $status');
          if (status == Status.CONNECTED) {
            setState(() {
              connectedDevices[id] = ConnectionInfo(id, 'Unknown', true);
            });
          }
        },
        onDisconnected: (id) {
          _log('Disconnected: $id');
          setState(() => connectedDevices.remove(id));
        },
      );
      if (a) {
        setState(() => isAdvertising = true);
        _log('Advertising as $userName');
      }
    } catch (e) {
      _log('Advertising error: $e');
    } finally {
      setState(() => isAdvertisingLoading = false);
    }
  }

  void _stopAdvertising() async {
    setState(() => isAdvertisingLoading = true);
    await Nearby().stopAdvertising();
    setState(() {
      isAdvertising = false;
      isAdvertisingLoading = false;
    });
    _log('Advertising stopped');
  }

  void _startDiscovery() async {
    setState(() => isDiscoveringLoading = true);
    try {
      bool a = await Nearby().startDiscovery(
        userName,
        strategy,
        onEndpointFound: (id, name, serviceId) {
          _log('Found: $name');
          setState(() => discoveredDevices[id] = name);
        },
        onEndpointLost: (id) {
          _log('Lost: $id');
          setState(() => discoveredDevices.remove(id));
        },
      );
      if (a) {
        setState(() => isDiscovering = true);
        _log('Scanning for devices…');
      }
    } catch (e) {
      _log('Discovery error: $e');
    } finally {
      setState(() => isDiscoveringLoading = false);
    }
  }

  void _stopDiscovery() async {
    setState(() => isDiscoveringLoading = true);
    await Nearby().stopDiscovery();
    setState(() {
      isDiscovering = false;
      isDiscoveringLoading = false;
      discoveredDevices.clear();
    });
    _log('Discovery stopped');
  }

  void _onConnectionInit(String id, ConnectionInfo info) {
    _log('Connecting: ${info.endpointName}');
    Nearby().acceptConnection(
      id,
      onPayLoadRecieved: (endpointId, payload) {
        if (payload.type == PayloadType.BYTES) {
          _player.writeChunk(payload.bytes!);
        }
      },
      onPayloadTransferUpdate: (_, __) {},
    );
  }

  void _requestConnection(String id, String endpointName) async {
    try {
      _log('Connecting to $endpointName…');
      await Nearby().requestConnection(
        userName,
        id,
        onConnectionInitiated: _onConnectionInit,
        onConnectionResult: (id, status) {
          _log('Conn: $id → $status');
          if (status == Status.CONNECTED) {
            setState(() {
              connectedDevices[id] = ConnectionInfo(id, endpointName, true);
            });
          }
        },
        onDisconnected: (id) {
          _log('Disconnected: $id');
          setState(() => connectedDevices.remove(id));
        },
      );
    } catch (e) {
      _log('Connection error: $e');
    }
  }

  // ─── Build ──────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // ── Gradient background
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.bg1, AppColors.bg2, AppColors.bg3],
                stops: [0.0, 0.5, 1.0],
              ),
            ),
          ),
          // ── Ambient glow orbs
          Positioned(
            top: -80,
            left: -60,
            child: _glowOrb(200, AppColors.accent.withOpacity(0.15)),
          ),
          Positioned(
            bottom: 100,
            right: -80,
            child: _glowOrb(220, AppColors.green.withOpacity(0.10)),
          ),
          // ── Main content
          SafeArea(
            child: Column(
              children: [
                _buildHeader(),
                _buildStatusBar(),
                _buildMicButton(),
                const SizedBox(height: 8),
                Expanded(
                  child: _buildBottomPanel(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _glowOrb(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: color, blurRadius: size * 0.8, spreadRadius: size * 0.2),
        ],
      ),
    );
  }

  // ─── Header ─────────────────────────────────────────────────────────────────
  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        children: [
          // App icon + name
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              gradient: const LinearGradient(
                colors: [AppColors.accent, Color(0xFF9B59FF)],
              ),
            ),
            child: const Icon(Icons.spatial_audio_off_rounded,
                color: Colors.white, size: 22),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'StreetTalk',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
              Text(
                userName,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const Spacer(),
          // Connection count badge
          _GlassChip(
            label: '${connectedDevices.length} connected',
            color: connectedDevices.isEmpty
                ? AppColors.textTertiary
                : AppColors.green,
            icon: Icons.people_rounded,
          ),
        ],
      ),
    );
  }

  // ─── Status Bar ─────────────────────────────────────────────────────────────
  Widget _buildStatusBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: _GlassToggleButton(
              label: isAdvertisingLoading
                  ? (isAdvertising ? 'Stopping…' : 'Starting…')
                  : isAdvertising
                      ? 'Broadcasting'
                      : 'Broadcast',
              icon: isAdvertising
                  ? Icons.wifi_tethering_rounded
                  : Icons.wifi_tethering_off_rounded,
              active: isAdvertising,
              activeColor: AppColors.green,
              onTap: isAdvertisingLoading
                  ? null
                  : isAdvertising
                      ? _stopAdvertising
                      : _startAdvertising,
              isAnimating: isAdvertising,
              isLoading: isAdvertisingLoading,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _GlassToggleButton(
              label: isDiscoveringLoading
                  ? (isDiscovering ? 'Stopping…' : 'Starting…')
                  : isDiscovering
                      ? 'Scanning…'
                      : 'Scan',
              icon: isDiscovering
                  ? Icons.radar_rounded
                  : Icons.search_rounded,
              active: isDiscovering,
              activeColor: AppColors.accent,
              onTap: isDiscoveringLoading
                  ? null
                  : isDiscovering
                      ? _stopDiscovery
                      : _startDiscovery,
              isAnimating: isDiscovering,
              isLoading: isDiscoveringLoading,
            ),
          ),
        ],
      ),
    );
  }

  // ─── Mic Button ─────────────────────────────────────────────────────────────
  Widget _buildMicButton() {
    final bool canTalk = connectedDevices.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: [
          GestureDetector(
            onTap: canTalk ? _toggleMic : null,
            child: AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    // Outer pulse ring (only when active)
                    if (isStreamingMic)
                      Container(
                        width: 120 * _pulseAnim.value,
                        height: 120 * _pulseAnim.value,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.red.withOpacity(
                                0.5 * (1 - (_pulseAnim.value - 0.85) / 0.3)),
                            width: 2,
                          ),
                        ),
                      ),
                    // Second ring
                    if (isStreamingMic)
                      Container(
                        width: 100 * _pulseAnim.value,
                        height: 100 * _pulseAnim.value,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: AppColors.red.withOpacity(0.3),
                            width: 1.5,
                          ),
                        ),
                      ),
                    // Main button
                    ClipOval(
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 400),
                          curve: Curves.easeInOut,
                          width: 84,
                          height: 84,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: isStreamingMic
                                ? const LinearGradient(
                                    colors: [
                                      Color(0xFFFF453A),
                                      Color(0xFFFF6B35)
                                    ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  )
                                : LinearGradient(
                                    colors: canTalk
                                        ? [
                                            AppColors.accent,
                                            const Color(0xFF9B59FF)
                                          ]
                                        : [
                                            AppColors.textTertiary,
                                            AppColors.textTertiary
                                          ],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                            border: Border.all(
                              color: AppColors.glassBorder,
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: (isStreamingMic
                                        ? AppColors.red
                                        : canTalk
                                            ? AppColors.accent
                                            : Colors.transparent)
                                    .withOpacity(0.45),
                                blurRadius: 30,
                                spreadRadius: 4,
                              ),
                            ],
                          ),
                          child: Icon(
                            isStreamingMic
                                ? Icons.mic_rounded
                                : Icons.mic_off_rounded,
                            color: Colors.white,
                            size: 36,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            child: Text(
              key: ValueKey(isStreamingMic),
              isStreamingMic
                  ? 'Tap to mute'
                  : canTalk
                      ? 'Tap to talk'
                      : 'Connect a device to talk',
              style: TextStyle(
                color: isStreamingMic
                    ? AppColors.red
                    : canTalk
                        ? AppColors.textSecondary
                        : AppColors.textTertiary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                letterSpacing: 0.2,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ─── Bottom Panel ───────────────────────────────────────────────────────────
  Widget _buildBottomPanel() {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          decoration: const BoxDecoration(
            color: Color(0x1AFFFFFF),
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(
              top: BorderSide(color: AppColors.glassBorder, width: 1),
              left: BorderSide(color: AppColors.glassBorder, width: 0.5),
              right: BorderSide(color: AppColors.glassBorder, width: 0.5),
            ),
          ),
          child: Column(
            children: [
              // Drag handle
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 4),
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.glassBorder,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Expanded(
                child: DefaultTabController(
                  length: 3,
                  child: Column(
                    children: [
                      _buildTabBar(),
                      Expanded(
                        child: TabBarView(
                          physics: const BouncingScrollPhysics(),
                          children: [
                            _buildDeviceList(
                              devices: discoveredDevices,
                              emptyLabel: 'No devices nearby',
                              emptyIcon: Icons.radar_rounded,
                              trailing: (id, name) => _GlassPillButton(
                                label: 'Connect',
                                color: AppColors.accent,
                                onTap: () => _requestConnection(id, name),
                              ),
                            ),
                            _buildDeviceList(
                              devices: {
                                for (var e in connectedDevices.entries)
                                  e.key: e.value.endpointName
                              },
                              emptyLabel: 'No active connections',
                              emptyIcon: Icons.people_outline_rounded,
                              trailing: (id, _) => GestureDetector(
                                onTap: () =>
                                    Nearby().disconnectFromEndpoint(id),
                                child: Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppColors.red.withOpacity(0.15),
                                    border: Border.all(
                                        color: AppColors.red.withOpacity(0.4)),
                                  ),
                                  child: const Icon(Icons.close_rounded,
                                      color: AppColors.red, size: 16),
                                ),
                              ),
                            ),
                            _buildLogs(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Container(
        height: 36,
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.06),
          borderRadius: BorderRadius.circular(10),
        ),
        child: TabBar(
          indicator: BoxDecoration(
            color: AppColors.accent.withOpacity(0.25),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.accent.withOpacity(0.5)),
          ),
          indicatorSize: TabBarIndicatorSize.tab,
          dividerColor: Colors.transparent,
          labelColor: AppColors.textPrimary,
          unselectedLabelColor: AppColors.textTertiary,
          labelStyle: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
          tabs: [
            Tab(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.radar_rounded, size: 14),
                  const SizedBox(width: 4),
                  const Text('Nearby'),
                  if (discoveredDevices.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    _Badge(count: discoveredDevices.length),
                  ],
                ],
              ),
            ),
            Tab(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.people_rounded, size: 14),
                  const SizedBox(width: 4),
                  const Text('Active'),
                  if (connectedDevices.isNotEmpty) ...[
                    const SizedBox(width: 4),
                    _Badge(
                        count: connectedDevices.length,
                        color: AppColors.green),
                  ],
                ],
              ),
            ),
            const Tab(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.terminal_rounded, size: 14),
                  SizedBox(width: 4),
                  Text('Log'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeviceList({
    required Map<String, String> devices,
    required String emptyLabel,
    required IconData emptyIcon,
    required Widget Function(String id, String name) trailing,
  }) {
    if (devices.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(emptyIcon, color: AppColors.textTertiary, size: 40),
            const SizedBox(height: 10),
            Text(emptyLabel,
                style: const TextStyle(
                    color: AppColors.textTertiary, fontSize: 14)),
          ],
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      physics: const BouncingScrollPhysics(),
      itemCount: devices.length,
      itemBuilder: (context, index) {
        final id = devices.keys.elementAt(index);
        final name = devices[id]!;
        return _DeviceCard(
          name: name,
          id: id,
          trailing: trailing(id, name),
        );
      },
    );
  }

  Widget _buildLogs() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: logs.isEmpty
          ? const Center(
              child: Text('No logs yet',
                  style: TextStyle(color: AppColors.textTertiary)))
          : ListView.builder(
              physics: const BouncingScrollPhysics(),
              itemCount: logs.length,
              itemBuilder: (context, index) {
                final log = logs[index];
                final time = log.substring(0, 8);
                final msg = log.substring(9);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        time,
                        style: const TextStyle(
                          color: AppColors.accent,
                          fontSize: 11,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          msg,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 12,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

// ─── Reusable Widgets ─────────────────────────────────────────────────────────

class _GlassChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData icon;

  const _GlassChip(
      {required this.label, required this.color, required this.icon});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: color.withOpacity(0.35)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 13),
              const SizedBox(width: 5),
              Text(label,
                  style: TextStyle(
                      color: color, fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassToggleButton extends StatefulWidget {
  final String label;
  final IconData icon;
  final bool active;
  final Color activeColor;
  final VoidCallback? onTap;
  final bool isAnimating;
  final bool isLoading;

  const _GlassToggleButton({
    required this.label,
    required this.icon,
    required this.active,
    required this.activeColor,
    required this.onTap,
    required this.isAnimating,
    this.isLoading = false,
  });

  @override
  State<_GlassToggleButton> createState() => _GlassToggleButtonState();
}

class _GlassToggleButtonState extends State<_GlassToggleButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _blink;

  @override
  void initState() {
    super.initState();
    _blink = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final Color resolvedColor =
        widget.isLoading ? AppColors.textTertiary : widget.activeColor;

    return GestureDetector(
      onTap: widget.onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: widget.isLoading
                  ? Colors.white.withOpacity(0.04)
                  : widget.active
                      ? widget.activeColor.withOpacity(0.18)
                      : AppColors.glass,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: widget.isLoading
                    ? AppColors.textTertiary.withOpacity(0.25)
                    : widget.active
                        ? widget.activeColor.withOpacity(0.5)
                        : AppColors.glassBorder,
                width: 1,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Icon / Spinner area
                SizedBox(
                  width: 16,
                  height: 16,
                  child: widget.isLoading
                      ? CupertinoActivityIndicator(
                          color: resolvedColor,
                          radius: 7,
                        )
                      : AnimatedBuilder(
                          animation: _blink,
                          builder: (_, __) => Icon(
                            widget.icon,
                            size: 16,
                            color: widget.active
                                ? Color.lerp(
                                    widget.activeColor,
                                    widget.activeColor.withOpacity(0.4),
                                    _blink.value)
                                : AppColors.textSecondary,
                          ),
                        ),
                ),
                const SizedBox(width: 7),
                // Label
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    key: ValueKey(widget.label),
                    widget.label,
                    style: TextStyle(
                      color: widget.isLoading
                          ? AppColors.textTertiary
                          : widget.active
                              ? widget.activeColor
                              : AppColors.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      fontStyle: widget.isLoading
                          ? FontStyle.italic
                          : FontStyle.normal,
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
}

class _GlassPillButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _GlassPillButton(
      {required this.label, required this.color, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        decoration: BoxDecoration(
          color: color.withOpacity(0.18),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withOpacity(0.45)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: color,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  final String name;
  final String id;
  final Widget trailing;

  const _DeviceCard(
      {required this.name, required this.id, required this.trailing});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.glassBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.accent.withOpacity(0.15),
              border: Border.all(color: AppColors.accent.withOpacity(0.3)),
            ),
            child: const Icon(Icons.smartphone_rounded,
                color: AppColors.accent, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
                Text(id,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: AppColors.textTertiary, fontSize: 11)),
              ],
            ),
          ),
          trailing,
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final int count;
  final Color color;

  const _Badge({required this.count, this.color = AppColors.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        '$count',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
