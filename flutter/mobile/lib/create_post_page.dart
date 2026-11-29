import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'main.dart';
import 'api_service.dart';

class CreatePostPage extends StatefulWidget {
  final UserData currentUser;
  final Function(FoodPost) onPostCreated;

  const CreatePostPage({
    super.key,
    required this.currentUser,
    required this.onPostCreated,
  });

  @override
  State<CreatePostPage> createState() => _CreatePostPageState();
}

class _CreatePostPageState extends State<CreatePostPage> {
  static const _addressSearchChannel = MethodChannel(
    'com.plateshare/address_search',
  );

  var foodTypeController = TextEditingController();
  var descController = TextEditingController();
  var slotsController = TextEditingController();
  var locationController = TextEditingController();
  final List<String> _addressSuggestions = [];
  Timer? _addressSearchDebounce;
  int _addressSearchRequest = 0;
  bool _isSearchingAddresses = false;
  bool _hasSearchedAddresses = false;
  String? _addressSearchError;

  DateTime selectedDate = DateTime.now();
  TimeOfDay startTime = const TimeOfDay(hour: 12, minute: 0);
  TimeOfDay endTime = const TimeOfDay(hour: 13, minute: 0);
  File? pickedImage;

  var postFormKey = GlobalKey<FormState>();

  final FirebaseFirestore firestore = FirebaseFirestore.instance;
  final FirebaseAuth firebaseAuth = FirebaseAuth.instance;

  bool isPublishing = false;

  void _onLocationChanged(String value) {
    _addressSearchDebounce?.cancel();
    final request = ++_addressSearchRequest;
    final query = value.trim();

    setState(() {
      _addressSuggestions.clear();
      _isSearchingAddresses = false;
      _hasSearchedAddresses = false;
      _addressSearchError = null;
    });

    if (defaultTargetPlatform != TargetPlatform.android || query.length < 3) {
      return;
    }

    _addressSearchDebounce = Timer(const Duration(milliseconds: 400), () {
      _searchAddresses(query, request);
    });
  }

  Future<void> _searchAddresses(String query, int request) async {
    if (!mounted || request != _addressSearchRequest) return;

    setState(() {
      _isSearchingAddresses = true;
      _hasSearchedAddresses = false;
      _addressSearchError = null;
    });

    try {
      final suggestions = await _addressSearchChannel.invokeListMethod<String>(
        'searchAddresses',
        {'query': query},
      );
      if (!mounted || request != _addressSearchRequest) return;

      setState(() {
        _addressSuggestions
          ..clear()
          ..addAll(suggestions ?? []);
        _isSearchingAddresses = false;
        _hasSearchedAddresses = true;
      });
    } on PlatformException {
      if (!mounted || request != _addressSearchRequest) return;
      setState(() {
        _isSearchingAddresses = false;
        _addressSearchError = 'Address suggestions are unavailable. You can enter the address manually.';
      });
    } on MissingPluginException {
      if (!mounted || request != _addressSearchRequest) return;
      setState(() {
        _isSearchingAddresses = false;
        _addressSearchError = 'Address suggestions are unavailable. You can enter the address manually.';
      });
    }
  }

  void _selectAddress(String address) {
    locationController.value = TextEditingValue(
      text: address,
      selection: TextSelection.collapsed(offset: address.length),
    );
    setState(() {
      _addressSuggestions.clear();
      _hasSearchedAddresses = false;
      _addressSearchError = null;
    });
  }

  DateTime _combineDateAndTime(DateTime date, TimeOfDay time) {
    return DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
  }

  // NEW: Save the food listing to Firestore

  // Publish to Firebase and update the existing local list
  Future<void> _publishPost() async {
    if (isPublishing) return;

    if (!postFormKey.currentState!.validate()) {
      return;
    }


    if (int.parse(slotsController.text) <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Available Slots must be greater than zero.'),
        ),
      );
      return;
    }

    final pickupStart =
        _combineDateAndTime(selectedDate, startTime);

    final pickupEnd =
        _combineDateAndTime(selectedDate, endTime);

    if (!pickupEnd.isAfter(pickupStart)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('End time must be after start time.'),
        ),
      );
      return;
    }

    setState(() {
      isPublishing = true;
    });
    // Sends food post information to the API using the ApiService.createPost().
    try {
      final user = FirebaseAuth.instance.currentUser;

      if (user == null) {
        throw Exception('You must be logged in to create a post.');
      }

      final orgQuery = await FirebaseFirestore.instance
          .collection('organizations')
          .where('ownerID', isEqualTo: user.uid)
          .limit(1)
          .get();


      if (orgQuery.docs.isEmpty) {
        throw Exception('No organization found for the current user.');
      }

      if (orgQuery.docs.first.data()['status'] != 'active') {
        throw Exception('Your organization has not beenapproved to create posts.');
      }

      final organizationID = orgQuery.docs.first.id;

      // Temporarily disabled
      if (pickedImage == null) { 
        throw Exception('Please select an image for the post.');
      }

      final response = await ApiService.createPost ( 
        foodName: foodTypeController.text.trim(),
        description: descController.text.trim(),
        quantity: int.parse(slotsController.text),
        pickupStart: pickupStart,
        pickupEnd: pickupEnd,
        organizationID: organizationID,
        location: locationController.text.trim(),
        imageFile: pickedImage!, // should be pickedImage! but temporarily allowing null for testing purposes
      );

      final postID = (response['listingID'] ??
                      response['listingId'] ??
                      response['id'])?.toString();

      if (postID == null || postID.isEmpty) {
        throw Exception('API response did not contain a listing ID.');
      }

      if (!mounted) return;

      // Keep your original FoodPost functionality.
      var newPost = FoodPost(
        id: postID,
        orgName: widget.currentUser.orgName!,
        foodType: foodTypeController.text,
        description: descController.text,
        imageFile: pickedImage,
        date: selectedDate,
        startTime: startTime,
        endTime: endTime,
        remainingSlots: int.parse(slotsController.text),
      );

      widget.onPostCreated(newPost);
    } catch (e) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to publish post: $e'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          isPublishing = false;
        });
      }
    }
  }

  // Function to pick an image from gallery
  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final pickedFile = await picker.pickImage(source: ImageSource.gallery);
    if (pickedFile != null) {
      setState(() {
        pickedImage = File(pickedFile.path);
      });
    }
  }

  // Function to pick the post date
  Future<void> _selectDate(BuildContext context) async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null && picked != selectedDate) {
      setState(() {
        selectedDate = picked;
      });
    }
  }

  // Function to pick start time
  Future<void> _selectStartTime(BuildContext context) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: startTime,
    );
    if (picked != null && picked != startTime) {
      setState(() {
        startTime = picked;
      });
    }
  }

  // Function to pick end time
  Future<void> _selectEndTime(BuildContext context) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: endTime,
    );
    if (picked != null && picked != endTime) {
      setState(() {
        endTime = picked;
      });
    }
  }

  @override
  void dispose() {
    _addressSearchDebounce?.cancel();
    foodTypeController.dispose();
    descController.dispose();
    slotsController.dispose();
    locationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.currentUser.isOrganization ||
        widget.currentUser.orgName == null ||
        widget.currentUser.orgName!.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(Icons.block, size: 70, color: Colors.red),
              SizedBox(height: 15),
              Text(
                "Posting Access Restricted",
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Colors.red,
                ),
              ),
              SizedBox(height: 10),
              Text(
                "You must be signed in as an Organization with a valid Organization Name to create posts.",
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey, fontSize: 15),
              ),
            ],
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: postFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // --- IMAGE PICKER SECTION ---
            GestureDetector(
              onTap: _pickImage,
              child: Container(
                height: 180,
                decoration: BoxDecoration(
                  color: Colors.grey[200],
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade400),
                ),
                child: pickedImage != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(
                          pickedImage!,
                          fit: BoxFit.cover,
                          width: double.infinity,
                        ),
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: const [
                          Icon(Icons.add_a_photo, size: 40, color: Colors.grey),
                          SizedBox(height: 8),
                          Text(
                            "Tap to add food image",
                            style: TextStyle(color: Colors.grey, fontSize: 16),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(height: 20),

            // --- TEXT FIELDS ---
            TextFormField(
              controller: foodTypeController,
              decoration: const InputDecoration(
                labelText: "Food Type",
                border: OutlineInputBorder(),
              ),
              validator: (v) => v == null || v.isEmpty ? "Required" : null,
            ),
            const SizedBox(height: 15),
            TextFormField(
              controller: descController,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: "Description",
                border: OutlineInputBorder(),
              ),
              validator: (v) => v == null || v.isEmpty ? "Required" : null,
            ),
            const SizedBox(height: 15),
            TextFormField(
              controller: slotsController,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: "Available Slots",
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                if (v == null || v.isEmpty) return "Required";
                if (int.tryParse(v) == null) return "Enter a valid number";
                return null;
              },
            ),

            const SizedBox(height: 15),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: locationController,
                  onChanged: _onLocationChanged,
                  decoration: InputDecoration(
                    labelText: "Pickup Location",
                    hintText: "Type a place, street, or partial address",
                    helperText: "Suggestions are focused on Stillwater, OK",
                    border: const OutlineInputBorder(),
                    suffixIcon: _isSearchingAddresses
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : const Icon(Icons.search),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return "Pickup location is required";
                    }

                    return null;
                  },
                ),
                if (_addressSuggestions.isNotEmpty)
                  Card(
                    margin: const EdgeInsets.only(top: 4),
                    child: Column(
                      children: [
                        for (final address in _addressSuggestions)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.location_on_outlined),
                            title: Text(address),
                            onTap: () => _selectAddress(address),
                          ),
                      ],
                    ),
                  ),
                if (_addressSearchError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 12),
                    child: Text(
                      _addressSearchError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  )
                else if (_hasSearchedAddresses && _addressSuggestions.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 6, left: 12),
                    child: Text(
                      'No matching addresses found. You can enter the address manually.',
                      style: TextStyle(color: Colors.black54, fontSize: 12),
                    ),
                  ),
              ],
            ),

            const SizedBox(height: 20),

            // --- DAY & TIME SECTION ---
            const Text(
              "Date & Time Schedule",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),

            // Date Selection Button
            OutlinedButton.icon(
              onPressed: () => _selectDate(context),
              icon: const Icon(Icons.calendar_today),
              label: Text(
                "Date: ${selectedDate.toLocal().toString().split(' ')[0]}",
              ),
              style: OutlinedButton.styleFrom(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
              ),
            ),
            const SizedBox(height: 10),

            // Start & End Time Selection Row
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _selectStartTime(context),
                    icon: const Icon(Icons.access_time),
                    label: Text("Start: ${startTime.format(context)}"),
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _selectEndTime(context),
                    icon: const Icon(Icons.access_time_filled),
                    label: Text("End: ${endTime.format(context)}"),
                    style: OutlinedButton.styleFrom(
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 25),

            // --- PUBLISH BUTTON with Buffer ---
            ElevatedButton(
              onPressed: isPublishing ? null : _publishPost,
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),

              child: isPublishing
                  ? const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),

                        SizedBox(width: 10),
                        Text("Publishing...", style: TextStyle(fontSize: 16)),
                      ],
                    )
                  : const Text("Publish Post", style: TextStyle(fontSize: 16)),
            ),
          ],
        ),
      ),
    );
  }
}
