#File that handles all communication between firebase database and the render server.
#contains funtions needed to move data to and from the database.

#firebase imports
import firebase_admin
from firebase_admin import credentials, firestore
#python libraries
from datetime import datetime, timezone, timedelta
from pathlib import Path
from dataclasses import dataclass, field
import math
from typing import List, Optional, Any
#fastAPI library
from fastapi import HTTPException

def init_firestore():
    if not firebase_admin._apps:
        for path in ("firebase_admin.json", "/etc/secrets/firebase_admin.json"):
            if Path(path).is_file():
                firebase_admin.initialize_app(credentials.Certificate(path))
                break
        else:
            try:
                firebase_admin.initialize_app()
            except Exception:
                return None
    return firestore.client()

db = init_firestore() 

def _response(status: int, message) -> dict:
    return {"status": status, "message":message}

UNAUTHORIZED = _response(401, "unauthorized")

# Added helper ISO parsing function
def parse_iso_datetime(dtIn: str) -> datetime:
    # dt = datetime.fromisoformat(dtIn.replace("Z", "+00:00"))
    # if dt.tzinfo is None:
    #     dt = dt.replace(tzinfo = timezone.utc)
    # return dt
    try:
        return _response(200,datetime.fromisoformat(dtIn.replace("Z", "+00:00")))
    except Exception as e:
        return _response(400, str(e))

def get_database_field(collection:str, document:str, field:str) -> dict:
    """gets a preexisting field within the database. Returns a empty string if it failed to do so"""
    httpsReturn = {"status": 200, "message": "OK"}
    # if db is None:
    #     return UNAUTHORIZED
    try:
        # docData = db.collection(collection).document(document).get().to_dict()
        docData = db.collection(collection).document(document).get()
        if not docData.exists:
            return _response(404, "Document not found")
        docData = docData.to_dict()
        # return _response(200, docData[field])
        return _response(200, docData.get(field))
    except Exception as e:
        return _response(400, str(e))

def edit_database_field(collection:str, document:str, field:str, data) -> dict:
    """Edit a preexisting field within the database. Returns https code"""
    if db is None:
        return UNAUTHORIZED
    try:
        db.collection(collection).document(document).update({field: data})
        return _response(200,"OK")
    except Exception as e:
            return _response(400, str(e))

def add_database_user(username:str, firstName:str, lastName:str, role:str, email:str) -> dict:
    """Add a new database user."""
    if db is None:
        return UNAUTHORIZED
    try:
        db.collection("users").document(username).set({
            "username": username,
            "email": email,
            "firstName": firstName,
            "lastName": lastName,
            "role": role,
            "status": "active",
            "createdAt": firestore.SERVER_TIMESTAMP
        })
        return _response(201, "Created")
    except Exception as e:
            return _response(400, str(e))

def delete_database_user(userName:str) -> dict:
    """Delete a user from the database."""    
    if db is None:
        return UNAUTHORIZED
    docRef = db.collection("users").document(userName)
    docRef.delete()
    if docRef.get().exists:
        return _response(409, "Conflict")
    return _response(204, "No Content")

def generate_ListingID (organizationID: int, location: str, startTime: str, foodType:str) -> str:
    """Get the ListingID for any listing, given its organization, location and start time."""
    return str(organizationID) + location + startTime + foodType

def add_listing(foodType:str, description:str, quantity:int, location:str, organizationID:int, startTime:str, endTime:str, imageURL: str, 
                isSafe: bool = True, freshnessScore: int = 10, expirationDays: int = 0, allergensList: Optional[List[str]] = None, 
                constraintsList: Optional[List[str]] = None, ai_description: str = "N/A", lat: Optional[float] = None, lng: Optional[float] = None, reservedBy: Optional[str] = None, foodConfidence: int = 100) -> dict:
    """Add a new listing to the database. Pass time as: datetime(...).isoformat()"""
    
    httpsReturn = {"status": 200, "message": "OK"}
    # if db != None:
    #     return UNAUTHORIZED

    if db is None:
        return UNAUTHORIZED

    listingID = generate_ListingID(organizationID, location, startTime, foodType)

    pickupStart = parse_iso_datetime(startTime)
    pickupEnd = parse_iso_datetime(endTime)
    if pickupStart["status"] != 200:
        return pickupStart
    if pickupEnd["status"] != 200:
        return pickupEnd

    try:
        db.collection("listings").document(listingID).set({
            "foodName": foodType,
            "description": description,
            "quantity": quantity,
            "maxQuantity": quantity,
            "location": location,
            "lat": lat,
            "lng": lng,
            "pickupStart": parse_iso_datetime(startTime)["message"],
            "pickupEnd": parse_iso_datetime(endTime)["message"],
            # "pickupStart": {
            #     "Date": startTime,
            #     "_seconds": startTime
            # },
            # "pickupEnd": {
            #     "Date": endTime,
            #     "_seconds": endTime
            # },
            "imageURL": imageURL,
            "status": "available",
            "createdAt": firestore.SERVER_TIMESTAMP,
            # "createdAt": {
            #     "Date": startTime,
            #     "_seconds": startTime
            # },
            "organizationID": organizationID,
            "reservedBy": "",
            "ai_metadata": {
                "safe": isSafe,
                "freshness": freshnessScore,
                "expiration": expirationDays,
                "allergens": allergensList or [],
                "constraints": constraintsList or [],
                "ai_description": ai_description,
                "food_confidence": foodConfidence,
            }
        })
        return _response(200,listingID)
    except Exception as e:
        return _response(400, str(e))

def delete_listing(listingID:str) -> dict:
    """Delete a listing from the database."""
    if db is None:
        return _response(401, "Unauthorized")
    docRef = db.collection('listings').document(listingID)
    # docRef.delete()


    if not docRef.get().exists:
        # docRef = delete_message(listingID)
        return _response(404, "Listing not found!")
    docRef.delete()

    delete_message(listingID)
    
    if docRef.get().exists:
        return _response(409, "Conflict")
    return _response(204, "No Content")

def edit_listing_location(listingID: str, location: str, lat:float, lng:float) -> dict:
    """Updates a listings address AND coordinates. edit_listing only 
    changes one field at a time"""
    if db is None:
        return UNAUTHORIZED
    try:
        db.collection("listings").document(listingID).update({
            "location": location, "lat": lat, "lng": lng
        })
        return _response(200, "OK")
    except Exception as e:
        return _response(400, str(e))

def update_listing(listingID: str, updateFields: dict) -> dict:
    if db is None:
        return UNAUTHORIZED
    try:
        if "startTime" in updateFields:
            res = parse_iso_datetime(updateFields["startTime"])
            if res["status"] != 200:
                return res
            updateFields["startTime"] = res["message"] 
        if "endTime" in updateFields:
                res = parse_iso_datetime(updateFields["endTime"])
                if res["status"] != 200:
                    return res
                updateFields["endTime"] = res["message"] 
        db.collection("listings").document(listingID).update(updateFields)
        return _response(200, "OK")
    except Exception as e:
        return _response(400, str(e))

"""Listing reservations"""

@firestore.transactional

def _adjust_spots(transaction,docRef,delta:int) -> int:
    """Atomically change remaing spots by delta. Raises ValueError if out of range."""
    snap = docRef.get(transaction=transaction)
    if not snap.exists:
        raise KeyError("Listing not foun")
    data = snap.to_dict()
    remaining = data["quantity"] + delta
    maxSpots = data.get("maxQuantity")
    if remaining < 0 or (maxSpots is not None and remaining > maxSpots):
        raise ValueError("Reservation amount out of range")
    transaction.update(docRef, {"quantity": remaining})
    return remaining

def _change_reservations(listingID: str, delta: int) -> dict:
    """changes the set reservation count within a listing."""
    if db is None: 
        return UNAUTHORIZED
    try:
        docRef = db.collection("listings").document(listingID)
        remaining = _adjust_spots(db.transaction(), docRef,delta)
        return _response(200, remaining)
    except ValueError as e:
        return _response(409, str(e))
    except KeyError as e:
        return _response(404,str(e))
    except Exception as e:
        return _response(400, str(e))
    
def add_reservation(listingID: str, amount: int) -> dict:
    """Reserve amount spots. Fails with 409 if no spots remain"""
    return _change_reservations(listingID, -amount)

def remove_reservation(listingID: str, amount: int) -> dict:
    """remove amount spots. Fails with 409 if exceeds listings max"""
    return _change_reservations(listingID, amount)

def get_remaining_spots(listingID: str) -> dict:
    """Gets the remaining spots available in given listing"""
    return get_database_field("listings",listingID, "quantity")

def _time_until(listingID:str, field:str) -> dict:
    # result = get_database_field("listings",listingID, field)
    # if result["status"] != 200:
    #     return result
    try:
        # target = datetime.fromisoformat(result["message"]["Date"])
        # if target.tzinfo is None:
        #     target = target.replace(tzinfo=timezone.utc)
        # delta = target - datetime.now(timezone.utc)
        # minutes = max(math.cell(delta.total_seconds() / 60),0)
        # return _response(200,minutes)
        docRef = db.collection("listings").document(listingID).get()

        if not docRef.exists: 
            return _response(404, "Listing not found")

        targetTime = docRef.to_dict().get(field)
        if targetTime is None:
            return _response(400, f"Field '{field}' is missing from the listing")
        
        parsed_res = parse_iso_datetime(str(targetTime))
        if parsed_res["status"] != 200:
            return parsed_res
        
        timeDelta = parsed_res["message"] - datetime.now(timezone.utc)
        mins = max(math.ceil(timeDelta.total_seconds() / 60), 0)
        return _response(200, mins)
    except Exception as e:
        return _response(400, str(e))
    
def get_time_until_start(listingID: str) -> dict:
    """minutes until pickup starts (0) if pickup has started"""
    return _time_until(listingID, "pickupStart")

def get_time_until_end(listingID: str) -> dict:
    """minutes until pickup ends"""
    return _time_until(listingID, "pickupEnd")

def delete_message(listingID: str) -> dict:
    """Deletes the message document for a given listingID."""
    if db is None:
        return UNAUTHORIZED
    try:
        db.collection("messages").document(listingID).delete()
        if db.collection("messages").document(listingID).get().exists:
            return _response(409, "Conflict")
        return _response(204, f"No Content")
    except Exception as e:
        return _response(400, str(e))

def add_message(listingID: str, userSentTheMessage: bool, userID: str, content: str) -> dict:
    """Adds a new message to the database tied between a user and a listing."""
    if db is None:
        return UNAUTHORIZED
    try:
        msgRef = db.collection("messages").document(listingID)
        newMessage = {
            "userID": userID,
            "userSentTheMessage": userSentTheMessage,
            "content": content,
            "timestamp": datetime.now(timezone.utc).isoformat()
        }
        # adds the message to the list or creates doc if it doesn't exist
        msgRef.set({
            "messages": firestore.ArrayUnion([newMessage])
        }, merge=True)
        return _response(201, msgRef.id)
    except Exception as e:
        return _response(400, str(e))

def get_listing_messages(listingID: str) -> dict:
    """Retrieves all messages for a specific listing."""
    if db is None:
        return UNAUTHORIZED
    try:
        msgRef = db.collection("messages").document(listingID)
        doc = msgRef.get()
        if not doc.exists:
            return _response(404, "Page Not Found")
        
        messages: List[Any] = doc.to_dict().get("messages", [])
        return _response(200, messages)
    except Exception as e:
        return _response(400, str(e))

def get_listing_message_for_user(listingID: str, UserID: str) -> dict:
    """Retrieves all messages for a specific user within a listing."""
    if db is None:
        return UNAUTHORIZED
    try:
        allMessages = get_listing_messages(listingID)
        if int(allMessages["status"]) != 200:
            return allMessages
        allMessages = allMessages["message"]

        
        userMessage = [msg for msg in allMessages if msg.get("userID") == UserID] #a compact for loop to get all messages from a user
        return _response(200, userMessage)
    except Exception as e:
        return _response(400, str(e))

@dataclass
class Listing:
    foodType: str
    description: str
    maxReservations: int
    location: str
    organizationID: int
    startTime: str
    endTime: str
    imageURL: str
    lat: Optional[float] = None
    lng: Optional[float] = None
    reservedBy: Optional[str] = None
    
    # AI Fields
    isSafe: bool = True
    freshnessScore: int = 10
    expirationDays: int = 0
    allergensList: List[str] = field(default_factory = list)
    constraintsList: List[str] = field(default_factory = list)
    ai_description: str = "N/A"
    foodConfidence: int = 100
    
    def __post_init__(self):
        if self.maxReservations < 1:
            raise ValueError("maxReservations must be at least 1")
            
        start_res = parse_iso_datetime(self.startTime)
        end_res = parse_iso_datetime(self.endTime)
        
        # Fix: Check for parsing failures before attempting date comparisons
        if start_res["status"] != 200:
            raise ValueError(f"Invalid startTime format: {start_res['message']}")
        if end_res["status"] != 200:
            raise ValueError(f"Invalid endTime format: {end_res['message']}")
            
        start_dt = start_res["message"]
        end_dt = end_res["message"]

        if end_dt <= start_dt:
            raise ValueError("endTime must be after startTime")

        monthFromNow = datetime.now(timezone.utc) + timedelta(days=30)
        if end_dt > monthFromNow: 
            raise ValueError("endTime set too far into the future")
        
    @property
    def listingID(self) -> str:
        return generate_ListingID(self.organizationID, self.location, self.startTime, self.foodType)
    
def create_listing(listing:Listing) -> dict:
    """Writes a validated Liting to the db"""
    # return add_listing(listing.foodType, listing.description, listing.maxReservations,
    #                    listing.location, listing.organizationID, listing.startTime,
    #                    listing.endTime)
    return add_listing(
        foodType = listing.foodType,
        description = listing.description,
        quantity = listing.maxReservations,
        location = listing.location,
        lat = listing.lat,
        lng = listing.lng,
        organizationID = listing.organizationID,
        startTime = listing.startTime,
        endTime = listing.endTime,
        imageURL = listing.imageURL,
        isSafe = listing.isSafe,
        freshnessScore = listing.freshnessScore,
        expirationDays = listing.expirationDays,
        allergensList = listing.allergensList,
        constraintsList = listing.constraintsList,
        ai_description = listing.ai_description,
        foodConfidence = listing.foodConfidence,
        reservedBy = listing.reservedBy
    )