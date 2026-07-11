import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart' hide BluetoothService;

import 'login.dart';
import 'services/auth_service.dart';
import 'services/bluetooth_service.dart';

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
    BluetoothService.instance.init();

    // Listen to scanning state to trigger pulse animation
    BluetoothService.instance.isScanning.addListener(_onScanStateChanged);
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
    _pulseController.dispose();
    super.dispose();
  }

  Future<void> _handleToggleScan() async {
    final error = await BluetoothService.instance.toggleScan();
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _handleConnect(BluetoothDevice device) async {
    final error = await BluetoothService.instance.connectToDevice(device);
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  Future<void> _handleDisconnect(BluetoothDevice device) async {
    final error = await BluetoothService.instance.disconnectDevice(device);
    if (error != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
    }
  }

  // ── UI Components ────────────────────────────────────────────────────────

  Widget _buildBluetoothEndDrawer() {
    return Drawer(
      width: 350,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header with scan button
            Container(
              padding: const EdgeInsets.all(20),
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Column(
                children: [
                  const Text(
                    'Device Manager',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 20),
                  GestureDetector(
                    onTap: _handleToggleScan,
                    child: ValueListenableBuilder<bool>(
                      valueListenable: BluetoothService.instance.isScanning,
                      builder: (context, isScanning, child) {
                        return AnimatedBuilder(
                          animation: _pulseAnimation,
                          builder: (context, child) {
                            return Transform.scale(
                              scale: isScanning ? _pulseAnimation.value : 1.0,
                              child: Container(
                                width: 80,
                                height: 80,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isScanning
                                      ? Theme.of(context).colorScheme.primary.withAlpha(50)
                                      : Theme.of(context).colorScheme.surface,
                                  border: Border.all(
                                    color: isScanning
                                        ? Theme.of(context).colorScheme.primary
                                        : Colors.transparent,
                                    width: 3,
                                  ),
                                ),
                                child: Icon(
                                  isScanning ? Icons.bluetooth_searching : Icons.bluetooth,
                                  size: 36,
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            );
                          }
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  ValueListenableBuilder<bool>(
                    valueListenable: BluetoothService.instance.isScanning,
                    builder: (context, isScanning, child) {
                      return Text(isScanning ? 'Scanning...' : 'Tap to scan');
                    },
                  ),
                ],
              ),
            ),
            
            // Device Lists
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Connected Devices List
                  ValueListenableBuilder<List<BluetoothDevice>>(
                    valueListenable: BluetoothService.instance.connectedDevices,
                    builder: (context, connectedDevices, child) {
                      if (connectedDevices.isEmpty) return const SizedBox.shrink();
                      
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Active Connections', style: TextStyle(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          ...connectedDevices.map((d) => _buildDeviceCard(device: d, isConnected: true)),
                          const Divider(height: 32),
                        ],
                      );
                    },
                  ),
                  
                  // Discovered Devices List
                  ValueListenableBuilder<bool>(
                    valueListenable: BluetoothService.instance.isScanning,
                    builder: (context, isScanning, child) {
                      return ValueListenableBuilder<List<ScanResult>>(
                        valueListenable: BluetoothService.instance.discoveredDevices,
                        builder: (context, discoveredDevices, child) {
                          if (!isScanning && discoveredDevices.isEmpty) {
                             return const SizedBox.shrink();
                          }
                          
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Discovered Devices', style: TextStyle(fontWeight: FontWeight.bold)),
                              const SizedBox(height: 8),
                              if (discoveredDevices.isEmpty && isScanning)
                                const Center(child: Padding(
                                  padding: EdgeInsets.all(20),
                                  child: CircularProgressIndicator(),
                                ))
                              else
                                ...discoveredDevices.map((r) {
                                  // Don't show if it's already connected
                                  final isConnected = BluetoothService.instance.connectedDevices.value
                                      .any((d) => d.remoteId == r.device.remoteId);
                                  if (isConnected) return const SizedBox.shrink();
                                  
                                  final advName = r.advertisementData.advName;
                                  final customName = r.device.platformName.isNotEmpty ? r.device.platformName : (advName.isNotEmpty ? advName : 'Unknown Device');

                                  return _buildDeviceCard(device: r.device, isConnected: false, customName: customName);
                                }),
                            ],
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeviceCard({required BluetoothDevice device, required bool isConnected, String? customName}) {
    final name = customName ?? (device.platformName.isNotEmpty ? device.platformName : 'Unknown Device');
    return Card(
      elevation: 0,
      color: isConnected 
          ? Theme.of(context).colorScheme.primaryContainer.withAlpha(100) 
          : Theme.of(context).colorScheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        side: BorderSide(
          color: isConnected ? Theme.of(context).colorScheme.primary : Colors.transparent,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        leading: Icon(Icons.devices_other, color: Theme.of(context).colorScheme.primary),
        title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        subtitle: Text('${device.remoteId.str}\n${isConnected ? 'Connected' : 'Available'}', style: const TextStyle(fontSize: 12)),
        trailing: TextButton(
          onPressed: () => isConnected ? _handleDisconnect(device) : _handleConnect(device),
          child: Text(isConnected ? 'Disconnect' : 'Connect'),
        ),
      ),
    );
  }

  // Common list of navigation items
  final List<NavigationRailDestination> _navItems = const [
    NavigationRailDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: Text('Dashboard')),
    NavigationRailDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: Text('Patients')),
    NavigationRailDestination(icon: Icon(Icons.assignment_outlined), selectedIcon: Icon(Icons.assignment), label: Text('Forms')),
    NavigationRailDestination(icon: Icon(Icons.calendar_today_outlined), selectedIcon: Icon(Icons.calendar_today), label: Text('Follow-ups')),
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
            decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary),
            child: const Text('Myopia App', style: TextStyle(color: Colors.white, fontSize: 24)),
          ),
          for (int i = 0; i < _navItems.length; i++)
            ListTile(
              leading: _selectedIndex == i ? _navItems[i].selectedIcon : _navItems[i].icon,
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
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.dashboard, size: 80, color: Theme.of(context).colorScheme.primary.withAlpha(100)),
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
        ],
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
                    if (connectedDevices.isEmpty) return const SizedBox.shrink();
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
                  }
                )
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
                _username?.isNotEmpty == true ? _username![0].toUpperCase() : 'U',
                style: TextStyle(color: Theme.of(context).colorScheme.onPrimaryContainer),
              ),
            ),
            onSelected: (value) {
              if (value == 'logout') _logout();
            },
            itemBuilder: (BuildContext context) => [
              PopupMenuItem<String>(
                enabled: false,
                child: Text('Logged in as ${_username ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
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
          Expanded(
            child: _buildDashboard(),
          ),
        ],
      ),
    );
  }
}
