import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'main.dart';
import 'api_service.dart';

import 'package:firebase_auth/firebase_auth.dart';

class FoodListPage extends StatefulWidget {
  final List<FoodPost> posts;
  final UserData currentUser;
  final String? selectedListingId;

  const FoodListPage({
    super.key,
    required this.posts,
    required this.currentUser,
    this.selectedListingId,
  });

  @override
  State<FoodListPage> createState() => _FoodListPageState();
}

class _FoodListPageState extends State<FoodListPage> {
  final FirebaseFirestore firestore = FirebaseFirestore.instance;

  late final Stream<QuerySnapshot<Map<String, dynamic>>> listingsStream;

  ImageProvider<Object>? _imageProviderFor(String imageUrl) {
    final uri = Uri.tryParse(imageUrl);
    if (uri == null) {
      return null;
    }

    if (uri.scheme == 'data') {
      try {
        final imageData = uri.data;
        return imageData == null
            ? null
            : MemoryImage(imageData.contentAsBytes());
      } on FormatException {
        return null;
      }
    }

    if (uri.scheme == 'http' || uri.scheme == 'https') {
      return NetworkImage(imageUrl);
    }

    return null;
  }

  List<String> _reviewList(dynamic value) {
    if (value is! List) {
      return [];
    }

    return value.map((item) => item.toString()).toList();
  }

  Widget _buildPlateAiReview(Map<String, dynamic>? review) {
    if (review == null || review.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Text(
          'No PlateAI review is available for this listing.',
          style: TextStyle(color: Colors.black),
        ),
      );
    }

    final safe = review['safe'];
    final foodConfidence = (review['food_confidence'] as num?)?.toInt();
    final freshness = (review['freshness'] as num?)?.toInt();
    final expiration = (review['expiration'] as num?)?.toInt();
    final allergens = _reviewList(review['allergens']);
    final constraints = _reviewList(review['constraints']);
    final aiDescription =
        (review['ai_description'] ?? review['aiDescription'] ?? '').toString();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (safe is bool)
            _reviewDetail(
              'Food safety',
              safe ? 'Likely safe to eat' : 'Potentially unsafe',
            ),
          if (foodConfidence != null)
            _reviewDetail('Food confidence', '$foodConfidence%'),
          if (freshness != null)
            _reviewDetail('Freshness', '$freshness / 10'),
          if (expiration != null)
            _reviewDetail(
              'Estimated expiration',
              expiration == 1 ? '1 day' : '$expiration days',
            ),
          if (aiDescription.isNotEmpty && aiDescription != 'N/A')
            _reviewDetail('AI description', aiDescription),
          _reviewListDetail('Possible allergens', allergens),
          _reviewListDetail('Dietary constraints', constraints),
        ],
      ),
    );
  }

  Widget _reviewDetail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: RichText(
        text: TextSpan(
          style: const TextStyle(color: Colors.black, fontSize: 14),
          children: [
            TextSpan(
              text: '$label: ',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            TextSpan(text: value),
          ],
        ),
      ),
    );
  }

  Widget _reviewListDetail(String label, List<String> values) {
    return _reviewDetail(
      label,
      values.isEmpty ? 'None identified' : values.join(', '),
    );
  }

  @override
  void initState() {
    super.initState();
    listingsStream = firestore.collection('listings').snapshots();
  }

  Future<String> getOrganizationName(String organizationID) async {
    if (organizationID.isEmpty) {
      return "Unknown Organization";
    }

    try {
      final orgDoc = await firestore
          .collection('organizations')
          .doc(organizationID)
          .get();

      if (!orgDoc.exists) {
        return "Unknown Organization";
      }

      return orgDoc.data()?['organizationName'] as String? ??
          "Unknown Organization";
    } catch (e) {
      return "Unknown Organization";
    }
  }

  // Allows the user to reserve a listing
  Future<void> reserveSlot(String listingID, int currentQuantity) async {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('You must be logged in to reserve food.')),
      );

      return;
    }

    //if (currentQuantity <= 0) return;

    try {
      await firestore.runTransaction((transaction) async {
        final listingRef = firestore.collection('listings').doc(listingID);

        final snapshot = await transaction.get(listingRef);

        if (!snapshot.exists) {
          throw Exception('This food post no longer exists.');
        }

        final data = snapshot.data();

        final quantity = data?['quantity'] as int? ?? 0;

        final rawReservedBy = data?['reservedBy'];
        final List<String> reservedBy = rawReservedBy is List
            ? List<String>.from(rawReservedBy)
            : (rawReservedBy is String && rawReservedBy.isNotEmpty)
            ? [rawReservedBy]
            : [];

        if (reservedBy.contains(user.uid)) {
          throw Exception('You have already reserved this food listing.');
        }

        if (quantity <= 0) {
          throw Exception('No slots are available.');
        }

        reservedBy.add(user.uid);

        transaction.update(listingRef, {
          'quantity': quantity - 1,
          'reservedBy': reservedBy,
        });
      });

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Food slot reserved successfully!')),
      );
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Unable to reserve slot: $e')));
    }
  }

  // Function to delete a food listing
  Future<void> deleteFoodListing(String listingID) async {
    final bool? confirmDelete = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Confirm Deletion'),
        content: const Text(
          'Are you sure you want to delete this food listing? This action cannot be undone',
        ),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),

          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (!mounted || confirmDelete != true) return;

    // Buffering animation while deleting
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (loadingContext) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(width: 20),
              Expanded(child: Text('Deleting...')),
            ],
          ),
        ),
      ),
    );

    try {
      await ApiService.deleteListing(listingId: listingID);

      if (!mounted) return;

      Navigator.of(context, rootNavigator: true).pop();

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Food listing deleted successfully.')),
      );
    } catch (e) {
      if (!mounted) return;

      Navigator.of(context, rootNavigator: true).pop();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to delete food listing: $e')),
      );
    }
  }

  // Function to edit a food listing
  Future<void> editFoodListing(
    String listingID,
    String currentFoodName,
    String currentDescription,
    int currentQuantity,
  ) async {
    final foodNameController = TextEditingController(text: currentFoodName);

    final descriptionController = TextEditingController(
      text: currentDescription,
    );

    final quantityController = TextEditingController(
      text: currentQuantity.toString(),
    );

    bool isSaving = false;

    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setDialogState) {
              return PopScope(
                canPop: !isSaving,
                child: AlertDialog(
                  title: const Text('Edit Food Listing'),

                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextField(
                          controller: foodNameController,
                          enabled: !isSaving,
                          decoration: const InputDecoration(
                            labelText: 'Food Name',
                          ),
                        ),

                        TextField(
                          controller: descriptionController,
                          enabled: !isSaving,
                          decoration: const InputDecoration(
                            labelText: 'Description',
                          ),
                          maxLines: 3,
                        ),

                        TextField(
                          controller: quantityController,
                          enabled: !isSaving,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Available Slots',
                          ),
                        ),
                      ],
                    ),
                  ),

                  actions: [
                    TextButton(
                      onPressed: isSaving
                          ? null
                          : () {
                              Navigator.pop(dialogContext);
                            },
                      child: const Text('Cancel'),
                    ),

                    ElevatedButton(
                      onPressed: isSaving
                          ? null
                          : () async {
                              final foodName = foodNameController.text.trim();

                              final description = descriptionController.text
                                  .trim();

                              final quantity = int.tryParse(
                                quantityController.text.trim(),
                              );

                              if (foodName.isEmpty ||
                                  description.isEmpty ||
                                  quantity == null ||
                                  quantity < 0) {
                                ScaffoldMessenger.of(dialogContext)
                                    .showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Enter a food name, description, and valid quantity.',
                                        ),
                                      ),
                                    );
                                return;
                              }

                              // Disable Save and show loading animation
                              setDialogState(() {
                                isSaving = true;
                              });

                              try {
                                await ApiService.updateListing(
                                  listingId: listingID,
                                  foodName: foodName,
                                  description: description,
                                  quantity: quantity,
                                );

                                if (!mounted) return;

                                if (dialogContext.mounted) {
                                  Navigator.of(dialogContext).pop();
                                }

                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Food listing updated successfully.',
                                    ),
                                  ),
                                );
                              } catch (e) {
                                if (!mounted) return;

                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Failed to update food listing: $e',
                                    ),
                                  ),
                                );
                              } finally {
                                if (dialogContext.mounted) {
                                  setDialogState(() {
                                    isSaving = false;
                                  });
                                }
                              }
                            },

                      child: isSaving
                          ? const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                                SizedBox(width: 10),
                                Text('Saving Changes...'),
                              ],
                            )
                          : const Text('Save'),
                    ),
                  ],
                ),
              );
            },
          );
        },
      );
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 300));

      foodNameController.dispose();
      descriptionController.dispose();
      quantityController.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: listingsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: Text('Error loading food posts: ${snapshot.error}'),
          );
        }

        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final allListings = snapshot.data!.docs;
        final listings = widget.selectedListingId == null
            ? allListings
            : allListings
                  .where((listing) => listing.id == widget.selectedListingId)
                  .toList();

        if (listings.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24.0),
              child: Text(
                widget.selectedListingId == null
                    ? "No food posts available yet.\nOrganizations can create posts in the Post tab."
                    : "This food post is no longer available.",
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.black, fontSize: 16),
              ),
            ),
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: listings.length,
          itemBuilder: (context, index) {
            final listingDoc = listings[index];
            final listing = listingDoc.data();
            final rawAiReview = listing['ai_metadata'];
            final aiReview = rawAiReview is Map
                ? rawAiReview.map(
                    (key, value) => MapEntry(key.toString(), value),
                  )
                : null;

            final foodType = (listing['foodName'] ?? '').toString();

            final description = (listing['description'] ?? '').toString();

            final imageUrl = (listing['imageURL'] ?? '').toString();

            final remainingSlots = (listing['quantity'] as num?)?.toInt() ?? 0;

            final isDepleted = remainingSlots <= 0;

            final organizationID = (listing['organizationID'] ?? '').toString();

            final canManagePost =
                widget.currentUser.isApprovedOrg &&
                widget.currentUser.organizationID != null &&
                widget.currentUser.organizationID!.isNotEmpty &&
                organizationID == widget.currentUser.organizationID;

            final pickupStart =
                (listing['pickupStart'] as Timestamp?)?.toDate() ??
                DateTime.now();

            final pickupEnd =
                (listing['pickupEnd'] as Timestamp?)?.toDate() ??
                DateTime.now();

            final date = pickupStart;

            final startTime = TimeOfDay.fromDateTime(pickupStart);
            final endTime = TimeOfDay.fromDateTime(pickupEnd);

            final imageProvider = _imageProviderFor(imageUrl);

            return Card(
              margin: const EdgeInsets.only(bottom: 20),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(15),
              ),
              elevation: 4,
              color: Colors.white,
              child: Stack(
                children: [
                  if (imageProvider != null)
                    Positioned.fill(
                      child: Image(
                        image: imageProvider,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) =>
                            const SizedBox.expand(),
                      ),
                    ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        height: 280,
                        color: Colors.transparent,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ColoredBox(
                              color: Colors.white.withValues(alpha: 0.65),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // --- ORGANIZATION & FOOD TYPE ---
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            FutureBuilder<String>(
                                              future: getOrganizationName(
                                                organizationID,
                                              ),
                                              builder: (context, orgSnapshot) {
                                                return Text(
                                                  orgSnapshot.data ??
                                                      "Loading organization...",
                                                  style: const TextStyle(
                                                    color: Colors.black,
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                  overflow: TextOverflow.ellipsis,
                                                );
                                              },
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              foodType,
                                              style: const TextStyle(
                                                color: Colors.black,
                                                fontSize: 20,
                                                fontWeight: FontWeight.bold,
                                              ),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (canManagePost)
                                        PopupMenuButton<String>(
                                          icon: const Icon(
                                            Icons.more_vert,
                                            color: Colors.black,
                                          ),
                                          onSelected: (value) {
                                            if (value == 'edit') {
                                              editFoodListing(
                                                listingDoc.id,
                                                foodType,
                                                description,
                                                remainingSlots,
                                              );
                                            } else if (value == 'delete') {
                                              deleteFoodListing(listingDoc.id);
                                            }
                                          },
                                          itemBuilder: (context) => const [
                                            PopupMenuItem<String>(
                                              value: 'edit',
                                              child: Text('Edit'),
                                            ),
                                            PopupMenuItem<String>(
                                              value: 'delete',
                                              child: Text('Delete'),
                                            ),
                                          ],
                                        ),
                                    ],
                                  ),

                                  const SizedBox(height: 8),

                                  // --- DATE & TIME SCHEDULE ROW ---
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.calendar_today,
                                        color: Colors.orange,
                                        size: 14,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        "${date.month}/${date.day}/${date.year}",
                                        style: const TextStyle(
                                          color: Colors.black,
                                          fontSize: 12,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      const Icon(
                                        Icons.access_time,
                                        color: Colors.orange,
                                        size: 14,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        "${startTime.format(context)} - ${endTime.format(context)}",
                                        style: const TextStyle(
                                          color: Colors.black,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),

                                  // --- DESCRIPTION ---
                                  Expanded(
                                    child: Text(
                                      description,
                                      style: const TextStyle(
                                        color: Colors.black,
                                        fontSize: 14,
                                      ),
                                      maxLines: 3,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(height: 10),

                                  // --- SLOTS & RESERVE BUTTON ---
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        isDepleted
                                            ? "FULL / NO SLOTS LEFT"
                                            : "Slots Left: $remainingSlots",
                                        style: TextStyle(
                                          color: Colors.black,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14,
                                        ),
                                      ),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: isDepleted
                                              ? Colors.grey
                                              : Colors.orange,
                                          foregroundColor: Colors.black,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                        ),
                                        onPressed: isDepleted
                                            ? null
                                            : () {
                                                reserveSlot(
                                                  listingDoc.id,
                                                  remainingSlots,
                                                );
                                              },
                                        icon: const Icon(Icons.bookmark_add, size: 16),
                                        label: Text(
                                          isDepleted ? "Claimed" : "Reserve Slot",
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      ExpansionTile(
                        backgroundColor: Colors.white.withValues(alpha: 0.65),
                        collapsedBackgroundColor: Colors.white.withValues(
                          alpha: 0.65,
                        ),
                        title: const Text(
                          'PlateAI Review',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        leading: const Icon(Icons.auto_awesome),
                        collapsedIconColor: Colors.orange,
                        iconColor: Colors.orange,
                        textColor: Colors.black,
                        collapsedTextColor: Colors.black,
                        children: [_buildPlateAiReview(aiReview)],
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
