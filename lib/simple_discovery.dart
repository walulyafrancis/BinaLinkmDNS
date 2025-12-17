import 'package:flutter/material.dart';
import 'package:bonsoir/bonsoir.dart';

class SimpleDiscoveryScreen extends StatefulWidget {
  const SimpleDiscoveryScreen({super.key});

  @override
  State<SimpleDiscoveryScreen> createState() => _SimpleDiscoveryScreenState();
}

class _SimpleDiscoveryScreenState extends State<SimpleDiscoveryScreen> {
  final List<BonsoirService> devices = [];
  BonsoirDiscovery? _discovery;

  Future<void> startDiscovery() async {
    // Stop any existing discovery
    await _discovery?.stop();

    // Create new discovery for HTTP services
    _discovery = BonsoirDiscovery(type: '_http._tcp.local');

    // Listen for events
    _discovery!.eventStream!.listen((event) {
      if (event.type == BonsoirDiscoveryEventType.discoveryServiceFound) {
        final service = event.service!;
        if (service.name.toLowerCase().contains('binalink')) {
          setState(() {
            if (!devices.any((d) => d.name == service.name)) {
              devices.add(service);
            }
          });
        }
      }
    });

    await _discovery!.ready;
    await _discovery!.start();
  }

  Future<void> stopDiscovery() async {
    await _discovery?.stop();
    setState(() => devices.clear());
  }

  @override
  void dispose() {
    stopDiscovery();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('BinaLink Discovery')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                ElevatedButton.icon(
                  icon: const Icon(Icons.search),
                  label: const Text('Start Discovery'),
                  onPressed: startDiscovery,
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.stop),
                  label: const Text('Stop'),
                  onPressed: stopDiscovery,
                ),
              ],
            ),
          ),
          Expanded(
            child: devices.isEmpty
                ? const Center(child: Text('No devices found'))
                : ListView.builder(
                    itemCount: devices.length,
                    itemBuilder: (context, index) {
                      final device = devices[index];
                      return ListTile(
                        title: Text(device.name ?? 'Unknown'),
                        subtitle: Text('${device.name}:${device.port}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _connectToDevice(device),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  void _connectToDevice(BonsoirService device) {
    print('Connecting to ${device.name}:${device.port}');
  }
}
