import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class MapPage extends StatefulWidget {
  final ValueChanged<String> onOpenPost;

  const MapPage({super.key, required this.onOpenPost});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  static const LatLng _defaultCenter = LatLng(36.1231, -97.0654);

  late final Stream<QuerySnapshot<Map<String, dynamic>>> _listingsStream;
  String? _selectedPostId;

  @override
  void initState() {
    super.initState();
    _listingsStream = FirebaseFirestore.instance
        .collection('listings')
        .snapshots();
  }

  LatLng? _coordinatesFor(Map<String, dynamic> listing) {
    final latitude = listing['lat'];
    final longitude = listing['lng'];

    if (latitude is! num || longitude is! num) {
      return null;
    }

    final lat = latitude.toDouble();
    final lng = longitude.toDouble();
    if (!lat.isFinite ||
        !lng.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      return null;
    }

    return LatLng(lat, lng);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _listingsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text('Error loading map listings: ${snapshot.error}'),
          );
        }

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final listings = snapshot.data!.docs;
        final locatedListings = listings
            .where((listing) => _coordinatesFor(listing.data()) != null)
            .toList();
        final coordinates = locatedListings
            .map((listing) => _coordinatesFor(listing.data())!)
            .toList();
        QueryDocumentSnapshot<Map<String, dynamic>>? selectedPost;
        if (_selectedPostId != null) {
          for (final listing in listings) {
            if (listing.id == _selectedPostId) {
              selectedPost = listing;
              break;
            }
          }
        }

        return Stack(
          children: [
            FlutterMap(
              options: MapOptions(
                initialCenter: coordinates.isEmpty
                    ? _defaultCenter
                    : coordinates.first,
                initialZoom: 15,
                initialCameraFit: coordinates.length > 1
                    ? CameraFit.coordinates(
                        coordinates: coordinates,
                        padding: const EdgeInsets.fromLTRB(40, 100, 40, 120),
                        minZoom: 3,
                        maxZoom: 15,
                      )
                    : null,
                onTap: (_, _) {
                  if (_selectedPostId != null) {
                    setState(() => _selectedPostId = null);
                  }
                },
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.example.mobile',
                ),
                MarkerLayer(
                  markers: locatedListings.map((listing) {
                    final data = listing.data();
                    final name = (data['foodName'] ?? 'Food listing')
                        .toString();

                    return Marker(
                      point: _coordinatesFor(data)!,
                      width: 140,
                      height: 72,
                      child: GestureDetector(
                        onTap: () {
                          setState(() => _selectedPostId = listing.id);
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.location_on,
                              size: 38,
                              color: Colors.deepOrange,
                            ),
                            Container(
                              constraints: const BoxConstraints(maxWidth: 140),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(4),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Colors.black26,
                                    blurRadius: 3,
                                  ),
                                ],
                              ),
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
            if (locatedListings.isEmpty)
              Positioned(
                top: 16,
                left: 20,
                right: 20,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      listings.isEmpty
                          ? 'No food posts are available yet.'
                          : 'No food posts have a valid map location.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ),
            if (locatedListings.isNotEmpty)
              Positioned(
                top: 12,
                right: 12,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Text(
                      '${locatedListings.length} food '
                      '${locatedListings.length == 1 ? 'post' : 'posts'} on map',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            if (selectedPost != null)
              Positioned(
                bottom: 40,
                left: 20,
                right: 20,
                child: _buildPostCard(selectedPost),
              ),
            Positioned(
              bottom: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  '© OpenStreetMap contributors',
                  style: TextStyle(fontSize: 10, color: Colors.black54),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPostCard(QueryDocumentSnapshot<Map<String, dynamic>> post) {
    final data = post.data();
    final foodName = (data['foodName'] ?? 'Food listing').toString();
    final location = (data['location'] ?? '').toString();
    final description = (data['description'] ?? '').toString();

    return Card(
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    foodName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                      color: Colors.deepOrange,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close, size: 20),
                  onPressed: () => setState(() => _selectedPostId = null),
                ),
              ],
            ),
            if (location.isNotEmpty) ...[
              Text(location, style: const TextStyle(color: Colors.black54)),
              const SizedBox(height: 8),
            ],
            if (description.isNotEmpty) ...[
              Text(description, maxLines: 3, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 12),
            ],
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => widget.onOpenPost(post.id),
                child: const Text('View food post'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
