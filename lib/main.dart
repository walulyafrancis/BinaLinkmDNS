import 'package:binalinkmdns/simple_discovery.dart';
import 'package:flutter/material.dart';
import 'package:multicast_dns/multicast_dns.dart';
import 'dart:io';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'BinaLink Device Discovery',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const DeviceDiscoveryScreen(),
    );
  }
}

class DeviceDiscoveryScreen extends StatefulWidget {
  const DeviceDiscoveryScreen({super.key});

  @override
  State<DeviceDiscoveryScreen> createState() => _DeviceDiscoveryScreenState();
}

class _DeviceDiscoveryScreenState extends State<DeviceDiscoveryScreen> {
  // Future to track discovery progress
  Future<List<DeviceInfo>>? _discoveryFuture;
  bool _isDiscovering = false;

  // Your ESP32 settings
  final String _devicePrefix = 'binalink';
  final String _serviceType =
      '_ws._tcp.local'; // _ws._tcp.local _http._tcp.local

  Future<List<DeviceInfo>> _discoverDevices() async {
    final List<DeviceInfo> devices = [];

    final MDnsClient client = MDnsClient(
      rawDatagramSocketFactory:
          (
            dynamic host,
            int port, {
            bool reuseAddress = true,
            bool reusePort = false,
            int ttl = 1,
          }) async {
            return await RawDatagramSocket.bind(
              host,
              port,
              reuseAddress: reuseAddress,
              reusePort: Platform.isAndroid || Platform.isIOS
                  ? false
                  : reusePort,
            );
          },
    );

    try {
      await client.start();

      // Look for HTTP services
      await for (final PtrResourceRecord ptr
          in client.lookup<PtrResourceRecord>(
            ResourceRecordQuery.serverPointer(_serviceType),
          )) {
        // Check if it's a BinaLink device
        if (ptr.domainName.toLowerCase().contains(_devicePrefix)) {
          await for (final SrvResourceRecord srv
              in client.lookup<SrvResourceRecord>(
                ResourceRecordQuery.service(ptr.domainName),
              )) {
            // Get IP address
            await for (final IPAddressResourceRecord ipRecord
                in client.lookup<IPAddressResourceRecord>(
                  ResourceRecordQuery.addressIPv4(srv.target),
                )) {
              final device = DeviceInfo(
                name: _extractDeviceName(ptr.domainName),
                ip: ipRecord.address.address,
                port: srv.port,
                hostname: srv.target,
                domain: ptr.domainName,
              );

              // Add unique device
              if (!devices.any((d) => d.ip == device.ip)) {
                devices.add(device);
              }
            }
          }
        }
      }
    } catch (e) {
      // If mDNS fails, try fallback
      devices.addAll(await _fallbackDiscovery());
    } finally {
      client.stop();
    }

    return devices;
  }

  Future<List<DeviceInfo>> _fallbackDiscovery() async {
    final List<DeviceInfo> devices = [];
    final localNetwork = await _getLocalNetworkPrefix();

    if (localNetwork == null) return devices;

    // Scan first 50 IPs (adjust as needed)
    for (int i = 1; i <= 50; i++) {
      final ip = '$localNetwork.$i';

      try {
        final socket = await Socket.connect(
          ip,
          80,
          timeout: Duration(milliseconds: 300),
        );
        socket.destroy();

        final device = DeviceInfo(
          name: 'Device at $ip',
          ip: ip,
          port: 80,
          hostname: 'unknown',
          domain: ip,
        );

        devices.add(device);
      } catch (e) {
        // Not a device or not reachable
      }
    }

    return devices;
  }

  Future<String?> _getLocalNetworkPrefix() async {
    for (final interface in await NetworkInterface.list()) {
      for (final addr in interface.addresses) {
        if (!addr.isLoopback && addr.type == InternetAddressType.IPv4) {
          final parts = addr.address.split('.');
          if (parts.length == 4) {
            return '${parts[0]}.${parts[1]}.${parts[2]}';
          }
        }
      }
    }
    return null;
  }

  String _extractDeviceName(String domainName) {
    final parts = domainName.split('.');
    if (parts.isNotEmpty) {
      String name = parts[0];
      // Clean up common prefixes
      name = name.replaceAll('_', ' ').replaceAll('-', ' ');
      // Capitalize first letters
      return name
          .split(' ')
          .map((word) {
            if (word.isNotEmpty) {
              return word[0].toUpperCase() + word.substring(1).toLowerCase();
            }
            return word;
          })
          .join(' ');
    }
    return 'Unknown Device';
  }

  void _startDiscovery() {
    setState(() {
      _isDiscovering = true;
      _discoveryFuture = _discoverDevices();
    });
  }

  void _resetDiscovery() {
    setState(() {
      _isDiscovering = false;
      _discoveryFuture = null;
    });
  }

  void _connectToDevice(DeviceInfo device) {
    final url = 'http://${device.ip}:${device.port}';
    print('Connecting to $url');

    // Show connection dialog
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Connect to Device'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Name: ${device.name}'),
            Text('IP: ${device.ip}'),
            Text('Port: ${device.port}'),
            Text('Hostname: ${device.hostname}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              // Navigate to device control screen
              // Navigator.push(context, MaterialPageRoute(
              //   builder: (_) => DeviceControlScreen(device: device),
              // ));
            },
            child: const Text('Connect'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('BinaLink Device Discovery'),
        centerTitle: true,
        leading: IconButton(
          onPressed: () {
            MaterialPageRoute(builder: (context) => SimpleDiscoveryScreen());
          },
          icon: Icon(Icons.wifi),
        ),
      ),
      body: Container(
        width: double.infinity, // Full width
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch, // Full width children
          children: [
            // Control buttons with full width
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: ElevatedButton.icon(
                      icon: _isDiscovering
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.search),
                      label: Text(
                        _isDiscovering ? 'Discovering...' : 'Start Discovery',
                      ),
                      onPressed: _isDiscovering ? null : _startDiscovery,
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: ElevatedButton.icon(
                      icon: const Icon(Icons.refresh),
                      label: const Text('Reset'),
                      onPressed: _resetDiscovery,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.grey[300],
                        foregroundColor: Colors.black87,
                      ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            // Discovery status
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Discovery Status',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _isDiscovering
                          ? 'Searching for BinaLink devices on the network...'
                          : 'Ready to discover devices',
                      style: TextStyle(
                        color: _isDiscovering ? Colors.blue : Colors.grey[600],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 20),

            // Results header
            Row(
              children: [
                const Text(
                  'Discovered Devices',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                Icon(Icons.sensors, color: Theme.of(context).primaryColor),
              ],
            ),

            const SizedBox(height: 10),
            const Divider(),

            // FutureBuilder for discovery results
            Expanded(
              child: _discoveryFuture == null
                  ? _buildEmptyState()
                  : FutureBuilder<List<DeviceInfo>>(
                      future: _discoveryFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return _buildLoadingState();
                        } else if (snapshot.hasError) {
                          return _buildErrorState(snapshot.error.toString());
                        } else if (snapshot.hasData) {
                          final devices = snapshot.data!;
                          if (devices.isEmpty) {
                            return _buildNoDevicesState();
                          }
                          return _buildDeviceList(devices);
                        } else {
                          return _buildEmptyState();
                        }
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.search_off, size: 64, color: Colors.grey[400]),
          const SizedBox(height: 16),
          const Text(
            'No discovery started',
            style: TextStyle(fontSize: 18, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Text(
            'Press "Start Discovery" to find BinaLink devices',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.grey[600]),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 20),
          Text(
            'Searching for devices...',
            style: TextStyle(fontSize: 16, color: Colors.grey[700]),
          ),
          const SizedBox(height: 10),
          Text(
            'This may take a few seconds',
            style: TextStyle(fontSize: 14, color: Colors.grey[500]),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(String error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: Colors.red[400]),
            const SizedBox(height: 16),
            const Text(
              'Discovery Failed',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.red,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              error.length > 100 ? '${error.substring(0, 100)}...' : error,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: Colors.grey),
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              onPressed: _startDiscovery,
              child: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoDevicesState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.search_off, size: 64, color: Colors.orange[400]),
          const SizedBox(height: 16),
          const Text(
            'No Devices Found',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              'Make sure your BinaLink device is powered on and connected to the same network',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: Colors.grey),
            ),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            children: [
              FilledButton.tonal(
                onPressed: _startDiscovery,
                child: const Text('Search Again'),
              ),
              OutlinedButton(
                onPressed: () {
                  // Show help dialog
                  showDialog(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: const Text('Troubleshooting'),
                      content: const SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('If devices are not found:'),
                            SizedBox(height: 10),
                            Text('• Ensure device is powered on'),
                            Text('• Check WiFi connection'),
                            Text('• Verify both devices are on same network'),
                            Text('• Try restarting the ESP32 device'),
                            Text('• Check firewall settings'),
                          ],
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  );
                },
                child: const Text('Get Help'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceList(List<DeviceInfo> devices) {
    return ListView.builder(
      itemCount: devices.length,
      itemBuilder: (context, index) {
        final device = devices[index];
        return Card(
          margin: const EdgeInsets.symmetric(vertical: 6),
          child: ListTile(
            leading: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: Theme.of(context).primaryColor.withOpacity(0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.sensors, color: Theme.of(context).primaryColor),
            ),
            title: Text(
              device.name,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 4),
                Text(
                  '${device.ip}:${device.port}',
                  style: const TextStyle(fontSize: 12),
                ),
                Text(
                  device.hostname,
                  style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                ),
              ],
            ),
            trailing: IconButton(
              icon: const Icon(Icons.chevron_right),
              onPressed: () => _connectToDevice(device),
            ),
            onTap: () => _connectToDevice(device),
          ),
        );
      },
    );
  }
}

class DeviceInfo {
  final String name;
  final String ip;
  final int port;
  final String hostname;
  final String domain;

  DeviceInfo({
    required this.name,
    required this.ip,
    required this.port,
    required this.hostname,
    required this.domain,
  });

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DeviceInfo && other.ip == ip;
  }

  @override
  int get hashCode => ip.hashCode;
}
