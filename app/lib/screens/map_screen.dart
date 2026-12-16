import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/location.dart';
import '../services/native.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'share_screen.dart';

class MapScreen extends StatefulWidget {
  const MapScreen({super.key, required this.active});
  final bool active;
  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  LocationAccess? _access;
  bool? _mapsReady;
  Position? _pos;
  StreamSubscription<Position>? _sub;
  GoogleMapController? _map;
  bool _follow = true;

  @override
  void didUpdateWidget(MapScreen old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _start();
    if (!widget.active && old.active) _stop(); // no GPS use while the tab is hidden
  }

  Future<void> _start() async {
    _mapsReady ??= await Native.mapsConfigured();
    final access = await LocationService.ensureAccess();
    if (!mounted) return;
    setState(() => _access = access);
    if (access != LocationAccess.granted) return;
    final p = await LocationService.current();
    if (p != null && mounted) _update(p);
    _sub ??= Geolocator.getPositionStream(
      locationSettings: AndroidSettings(accuracy: LocationAccuracy.high, distanceFilter: 5),
    ).listen(_update, onError: (_) {});
  }

  void _stop() {
    _sub?.cancel();
    _sub = null;
  }

  void _update(Position p) {
    setState(() => _pos = p);
    if (_follow) _map?.animateCamera(CameraUpdate.newLatLng(LatLng(p.latitude, p.longitude)));
  }

  @override
  void dispose() {
    _stop();
    _map?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = _pos;
    return Scaffold(
      appBar: AppBar(title: const Text('My location')),
      body: switch (_access) {
        null => const Center(child: CircularProgressIndicator()),
        LocationAccess.granted => Stack(children: [
            if (_mapsReady == true && p != null)
              GoogleMap(
                initialCameraPosition: CameraPosition(target: LatLng(p.latitude, p.longitude), zoom: 16),
                myLocationEnabled: true,
                myLocationButtonEnabled: false,
                zoomControlsEnabled: false,
                mapToolbarEnabled: false,
                onMapCreated: (c) => _map = c,
                onCameraMoveStarted: () => _follow = false,
                padding: const EdgeInsets.only(bottom: 200),
              )
            else if (p == null)
              const Center(child: Text('Finding your location…', style: TextStyle(color: AppColors.muted)))
            else
              const Padding(
                padding: EdgeInsets.all(20),
                child: Notice(icon: Icons.map_outlined,
                    text: 'Map view needs a Google Maps API key (MAPS_API_KEY in android/local.properties). Your location below is still live.'),
              ),
            if (_mapsReady == true && p != null)
              Positioned(
                right: 16, top: 16,
                child: FloatingActionButton.small(
                  heroTag: 'recenter',
                  tooltip: 'Center on me',
                  backgroundColor: AppColors.surface, foregroundColor: AppColors.ink,
                  onPressed: () {
                    _follow = true;
                    _map?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(p.latitude, p.longitude), 16));
                  },
                  child: const Icon(Icons.my_location),
                ),
              ),
            if (p != null) Align(alignment: Alignment.bottomCenter, child: _InfoCard(p)),
          ]),
        LocationAccess.serviceOff => _Blocked(
            text: 'Location is turned off on this phone. SOS needs it to tell contacts where you are.',
            action: 'Turn on location',
            onAction: () async {
              await Geolocator.openLocationSettings();
              _start();
            },
          ),
        _ => _Blocked(
            text: 'SafeHer needs location permission to show where you are and to include it in SOS alerts.',
            action: _access == LocationAccess.deniedForever ? 'Open settings' : 'Allow location',
            onAction: () async {
              if (_access == LocationAccess.deniedForever) await Geolocator.openAppSettings();
              _start();
            },
          ),
      },
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard(this.p);
  final Position p;
  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: AppColors.line),
          boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 16, offset: Offset(0, 6))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.place, color: AppColors.sos),
            const SizedBox(width: 8),
            Expanded(child: Text('${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}',
                style: Theme.of(context).textTheme.titleMedium)),
            Text('±${p.accuracy.round()} m', style: const TextStyle(color: AppColors.muted)),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => launchUrl(Uri.parse(LocationService.mapsLink(p.latitude, p.longitude)),
                    mode: LaunchMode.externalApplication),
                child: const Text('Open Maps'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppColors.share),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ShareScreen())),
                child: const Text('Share live'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}

class _Blocked extends StatelessWidget {
  const _Blocked({required this.text, required this.action, required this.onAction});
  final String text, action;
  final VoidCallback onAction;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Icon(Icons.location_off_outlined, size: 48, color: AppColors.muted),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, height: 1.45)),
          const SizedBox(height: 24),
          FilledButton(onPressed: onAction, child: Text(action)),
        ]),
      );
}
