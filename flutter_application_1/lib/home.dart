import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' hide BluetoothService;

import 'login.dart';
import 'services/auth_service.dart';
import 'services/bluetooth_service.dart';
import 'services/qr_service.dart';
import 'services/wifi_service.dart';

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with SingleTickerProviderStateMixin {
  String? _username;
  String? _role;

  // Navigation State
  int _selectedIndex = 0;
  bool _isRailExtended = true;
  bool _bluetoothPanelOpen = false;

  Map<String, dynamic>? _scannedData;

  late AnimationController _pulseController;
  late Animation<double> _pulseAnimation;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    _loadUserData();

    // Setup pulse animation for the scan button
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    _pulseAnimation = Tween<double>(begin: 1.0, end: 1.2).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    // Initialize Bluetooth Service
    unawaited(BluetoothService.instance.init());
    
    // Initialize Wi-Fi Monitoring
    WiFiService.instance.startMonitoring();

    // Listen to scanning state to trigger pulse animation
    BluetoothService.instance.isScanning.addListener(_onScanStateChanged);
    BluetoothService.instance.statusMessage.addListener(_onBluetoothMessage);
  }

  void _onScanStateChanged() {
    if (mounted) {
      if (BluetoothService.instance.isScanning.value) {
        _pulseController.repeat(reverse: true);
      } else {
        _pulseController.stop();
        _pulseController.reset();
      }
    }
  }

  void _onBluetoothMessage() {
    final message = BluetoothService.instance.statusMessage.value;
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
    BluetoothService.instance.statusMessage.value = null;
  }

  Future<void> _loadUserData() async {
    final username = await AuthService.getUsername();
    final role = await AuthService.getRole();
    if (mounted) {
      setState(() {
        _username = username ?? 'User';
        _role = role ?? 'user';
      });
    }
  }

  Future<void> _logout() async {
    await AuthService.logout();
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const Login()),
    );
  }

  @override
  void dispose() {
    BluetoothService.instance.isScanning.removeListener(_onScanStateChanged);
    BluetoothService.instance.statusMessage.removeListener(_onBluetoothMessage);
    WiFiService.instance.stopMonitoring();
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _handleScanQR() async {
    final result = await QRService.openScanner(context);
    if (result != null) {
      final data = QRService.validateAndParse(result);
      setState(() {
        _scannedData = data ?? {'raw': result, 'error': 'Invalid JSON'};
      });
    }
  }

  Future<void> _handleConnectWifi() async {
    if (_scannedData != null && _scannedData!.containsKey('ssid')) {
      final ssid = _scannedData!['ssid'] as String;
      final password = _scannedData!['password'] as String? ?? '';
      
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Connecting to $ssid...')));
      final success = await WiFiService.instance.connect(ssid, password);
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(success ? 'Connected to WiFi!' : 'Failed to connect')),
        );
      }
    }
  }

  Future<void> _showManualConnectDialog() async {
    final ssidController = TextEditingController();
    final passwordController = TextEditingController();
    
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Connect to Wi-Fi manually'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ssidController,
              decoration: const InputDecoration(labelText: 'Network Name (SSID)'),
            ),
            TextField(
              controller: passwordController,
              decoration: const InputDecoration(labelText: 'Password'),
              obscureText: true,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context, {
                'ssid': ssidController.text.trim(),
                'password': passwordController.text,
              });
            },
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    
    if (result != null && result['ssid']!.isNotEmpty) {
      setState(() {
        _scannedData = result;
      });
      await _handleConnectWifi();
    }
  }

  Future<void> _handleToggleScan() async {
    final error = await BluetoothService.instance.toggleScan();
    if (error != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _handleRefresh() async {
    final error = await BluetoothService.instance.refresh();
    if (error != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _handleConnect(BluetoothDevice device) async {
    final error = await BluetoothService.instance.connectToDevice(device);
    if (error != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _handleDisconnect(BluetoothDevice device) async {
    final error = await BluetoothService.instance.disconnectDevice(device);
    if (error != null && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  // ── UI Components ────────────────────────────────────────────────────────

  Widget _buildBluetoothEndDrawer() => Drawer(
    width: 350,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Column(
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Device Manager',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Rescan devices',
                      onPressed: _handleRefresh,
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                ),
                GestureDetector(
                  onTap: _handleToggleScan,
                  child: ValueListenableBuilder<bool>(
                    valueListenable: BluetoothService.instance.isScanning,
                    builder: (context, isScanning, _) => AnimatedBuilder(
                      animation: _pulseAnimation,
                      builder: (context, _) => Transform.scale(
                        scale: isScanning ? _pulseAnimation.value : 1,
                        child: CircleAvatar(
                          radius: 40,
                          backgroundColor: Theme.of(
                            context,
                          ).colorScheme.surface,
                          child: Icon(
                            isScanning
                                ? Icons.bluetooth_searching
                                : Icons.bluetooth,
                            size: 36,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ValueListenableBuilder<bool>(
                  valueListenable: BluetoothService.instance.isScanning,
                  builder: (context, scanning, _) =>
                      Text(scanning ? 'Scanning…' : 'Tap to scan'),
                ),
                DropdownButton<DeviceSort>(
                  value: BluetoothService.instance.sort,
                  underline: const SizedBox.shrink(),
                  onChanged: (value) {
                    if (value != null) BluetoothService.instance.setSort(value);
                  },
                  items: const [
                    DropdownMenuItem(
                      value: DeviceSort.connected,
                      child: Text('Connected first'),
                    ),
                    DropdownMenuItem(
                      value: DeviceSort.signal,
                      child: Text('Strongest signal'),
                    ),
                    DropdownMenuItem(
                      value: DeviceSort.name,
                      child: Text('Alphabetical'),
                    ),
                  ],
                ),
                ValueListenableBuilder<Duration>(
                  valueListenable: BluetoothService.instance.scanTimeout,
                  builder: (context, timeout, _) => DropdownButton<Duration>(
                    value: timeout,
                    underline: const SizedBox.shrink(),
                    onChanged: (value) {
                      if (value != null) {
                        BluetoothService.instance.setScanTimeout(value);
                      }
                    },
                    items: const [
                      DropdownMenuItem(
                        value: Duration(seconds: 10),
                        child: Text('Scan for 10 seconds'),
                      ),
                      DropdownMenuItem(
                        value: Duration(seconds: 15),
                        child: Text('Scan for 15 seconds'),
                      ),
                      DropdownMenuItem(
                        value: Duration(seconds: 30),
                        child: Text('Scan for 30 seconds'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ValueListenableBuilder<List<BleDeviceRecord>>(
              valueListenable: BluetoothService.instance.devices,
              builder: (context, devices, _) => RefreshIndicator(
                onRefresh: _handleRefresh,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: devices.isEmpty
                      ? const [
                          Padding(
                            padding: EdgeInsets.only(top: 48),
                            child: Center(
                              child: Text(
                                'No devices found yet. Pull down to rescan.',
                              ),
                            ),
                          ),
                        ]
                      : devices.map(_buildDeviceCard).toList(),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildDeviceCard(BleDeviceRecord record) {
    final status = switch (record.connectionState) {
      BleConnectionStatus.connected => 'Connected',
      BleConnectionStatus.connecting => 'Connecting…',
      BleConnectionStatus.disconnecting => 'Disconnecting…',
      BleConnectionStatus.disconnected => 'Disconnected',
    };

    String mfgText = '';
    if (record.manufacturerData.isNotEmpty) {
      final mfgEntries = record.manufacturerData.entries.map((e) {
        final hexId = '0x${e.key.toRadixString(16).padLeft(4, '0').toUpperCase()}';
        final hexData = e.value.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(' ');
        return '$hexId: [$hexData]';
      }).join(', ');
      mfgText = '\nMfg: $mfgEntries';
    }

    return Card(
      elevation: 0,
      color: record.isConnected
          ? Theme.of(context).colorScheme.primaryContainer.withAlpha(100)
          : Theme.of(context).colorScheme.surfaceContainerHighest,
      child: ListTile(
        leading: Icon(
          Icons.devices_other,
          color: Theme.of(context).colorScheme.primary,
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                record.name,
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
            if (record.isFavorite)
              const Icon(Icons.star, color: Colors.amber, size: 18),
          ],
        ),
        subtitle: Text(
          '${record.device.remoteId.str}\n$status • ${record.rssi} dBm$mfgText',
          style: const TextStyle(fontSize: 12),
        ),
        isThreeLine: true,
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (record.isBusy)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              TextButton(
                onPressed: () => record.isConnected
                    ? _handleDisconnect(record.device)
                    : _handleConnect(record.device),
                child: Text(record.isConnected ? 'Disconnect' : 'Connect'),
              ),
            IconButton(
              tooltip: record.isFavorite ? 'Remove favorite' : 'Save favorite',
              visualDensity: VisualDensity.compact,
              onPressed: () =>
                  BluetoothService.instance.toggleFavorite(record.device),
              icon: Icon(record.isFavorite ? Icons.star : Icons.star_border),
            ),
          ],
        ),
      ),
    );
  }

  // Common list of navigation items
  final List<NavigationRailDestination> _navItems = const [
    NavigationRailDestination(
      icon: Icon(Icons.dashboard_outlined),
      selectedIcon: Icon(Icons.dashboard),
      label: Text('Dashboard'),
    ),
    NavigationRailDestination(
      icon: Icon(Icons.people_outline),
      selectedIcon: Icon(Icons.people),
      label: Text('Patients'),
    ),
    NavigationRailDestination(
      icon: Icon(Icons.assignment_outlined),
      selectedIcon: Icon(Icons.assignment),
      label: Text('Forms'),
    ),
    NavigationRailDestination(
      icon: Icon(Icons.calendar_today_outlined),
      selectedIcon: Icon(Icons.calendar_today),
      label: Text('Follow-ups'),
    ),
  ];

  Widget _buildSidebar(bool isWideScreen) {
    if (isWideScreen) {
      return NavigationRail(
        extended: _isRailExtended,
        selectedIndex: _selectedIndex,
        onDestinationSelected: (int index) {
          setState(() => _selectedIndex = index);
        },
        leading: IconButton(
          icon: const Icon(Icons.menu),
          onPressed: () {
            setState(() => _isRailExtended = !_isRailExtended);
          },
        ),
        destinations: _navItems,
      );
    }

    // Mobile Drawer
    return Drawer(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary,
            ),
            child: const Text(
              'Myopia App',
              style: TextStyle(color: Colors.white, fontSize: 24),
            ),
          ),
          for (int i = 0; i < _navItems.length; i++)
            ListTile(
              leading: _selectedIndex == i
                  ? _navItems[i].selectedIcon
                  : _navItems[i].icon,
              title: _navItems[i].label,
              selected: _selectedIndex == i,
              onTap: () {
                setState(() => _selectedIndex = i);
                Navigator.pop(context); // Close drawer
              },
            ),
        ],
      ),
    );
  }

  Widget _buildDashboard() {
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.dashboard,
              size: 80,
              color: Theme.of(context).colorScheme.primary.withAlpha(100),
            ),
            const SizedBox(height: 20),
            Text(
              'Welcome, ${_username ?? ''}',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Select an item from the sidebar to begin.',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 40),
            ElevatedButton.icon(
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan Device QR'),
              onPressed: _handleScanQR,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.edit),
              label: const Text('Enter Network Manually'),
              onPressed: _showManualConnectDialog,
            ),
            const SizedBox(height: 20),
            if (_scannedData != null)
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      const Text('Scanned Data:', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 8),
                      Text(_scannedData.toString()),
                      const SizedBox(height: 16),
                      if (_scannedData!.containsKey('ssid'))
                        ElevatedButton.icon(
                          icon: const Icon(Icons.wifi),
                          label: const Text('Connect to Wi-Fi'),
                          onPressed: _handleConnectWifi,
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 20),
            ValueListenableBuilder<bool>(
              valueListenable: WiFiService.instance.isConnected,
              builder: (context, isConnected, child) {
                return ValueListenableBuilder<String?>(
                  valueListenable: WiFiService.instance.currentIp,
                  builder: (context, ip, child) {
                    return Text(
                      isConnected ? 'Wi-Fi: Connected (IP: ${ip ?? 'Unknown'})' : 'Wi-Fi: Disconnected',
                      style: TextStyle(
                        color: isConnected ? Colors.green : Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    );
                  }
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Determine layout based on screen width
    final isWideScreen = MediaQuery.of(context).size.width > 800;

    return Scaffold(
      key: _scaffoldKey,
      drawer: isWideScreen ? null : _buildSidebar(false),
      endDrawer: _buildBluetoothEndDrawer(),
      onEndDrawerChanged: (isOpened) {
        _bluetoothPanelOpen = isOpened;
        if (isOpened) {
          final messenger = ScaffoldMessenger.of(context);
          unawaited(
            BluetoothService.instance.openPanel().then((error) {
              if (error != null && mounted && _bluetoothPanelOpen) {
                messenger.showSnackBar(SnackBar(content: Text(error)));
              }
            }),
          );
        } else {
          unawaited(BluetoothService.instance.closePanel());
        }
      },
      appBar: AppBar(
        // If wide screen, hide default hamburger (we use the rail's menu button instead)
        leading: isWideScreen ? const SizedBox.shrink() : null,
        title: const Text('Myopia App'),
        actions: [
          // Bluetooth Button
          IconButton(
            icon: Stack(
              children: [
                const Icon(Icons.bluetooth),
                // Show green dot if we have active connections
                ValueListenableBuilder<List<BluetoothDevice>>(
                  valueListenable: BluetoothService.instance.connectedDevices,
                  builder: (context, connectedDevices, child) {
                    if (connectedDevices.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Positioned(
                      right: 0,
                      top: 0,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                          color: Colors.greenAccent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            tooltip: 'Bluetooth Devices',
            onPressed: () {
              // Open the endDrawer manually
              _scaffoldKey.currentState?.openEndDrawer();
            },
          ),
          const SizedBox(width: 8),
          // User Profile Popup Menu
          PopupMenuButton<String>(
            tooltip: 'Profile',
            icon: CircleAvatar(
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Text(
                _username?.isNotEmpty == true
                    ? _username![0].toUpperCase()
                    : 'U',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
            onSelected: (value) {
              if (value == 'logout') _logout();
            },
            itemBuilder: (BuildContext context) => [
              PopupMenuItem<String>(
                enabled: false,
                child: Text(
                  'Logged in as ${_username ?? ''}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              PopupMenuItem<String>(
                enabled: false,
                child: Text('Role: ${(_role ?? 'user').toUpperCase()}'),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem<String>(
                value: 'logout',
                child: ListTile(
                  leading: Icon(Icons.logout, color: Colors.red),
                  title: Text('Logout', style: TextStyle(color: Colors.red)),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Row(
        children: [
          if (isWideScreen) _buildSidebar(true),
          if (isWideScreen) const VerticalDivider(thickness: 1, width: 1),
          Expanded(child: _buildDashboard()),
        ],
      ),
    );
  }
}
