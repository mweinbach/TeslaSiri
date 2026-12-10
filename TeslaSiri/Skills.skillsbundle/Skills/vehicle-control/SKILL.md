---
name: vehicle-control
description: Answer questions about the user's cars, what controls each car supports, live vehicle status, and where a car is parked, compare readings across multiple cars, or run direct and conditional vehicle commands. Use for everyday checks like whether the car is locked, how much range is left, or where it is, and for commands like locking or unlocking doors, opening the trunk, warming or cooling the cabin, adjusting seats, sending an address, or acting only when a condition is met. Not for full trip prep, overnight security routines, past drive or charging history, or software updates.
---

# Everyday Car Questions & Controls

## Keep the same car throughout

For "my car," omit the vehicle to use the default. For a named car, "this one," or a follow-up, carry the same vehicle through every read and change. Use the List Cars tool once if you need to identify it, compare cars, or check equipment. Ask which car if several match. If the named car is missing, stop. Keep any "if equipped" caveats when reporting capabilities.

## Choose the shortest path

- For specific readings, put all requested topics in one call to the Get Vehicle Info tool. State the numbers and units, and flag missing or old readings. For a general check-in, use the Check Vehicle Status tool. For a parked location, use the Locate Car tool.
- For everyday changes on one car, use the Control Car tool once. "Warm up my car" or "cool it down" means start climate with the current target unless the user gives a temperature. Closing a powered rear trunk belongs here.
- Use the Unlock or Open Car tool only for an explicit request to unlock, open the trunk, frunk, or charge port, or turn off Sentry Mode. Group those actions. If the request also includes ordinary controls, run the two tools in sequence for the same car. Stop on cancellation or failure.
- For a temperature alone, use the Set Car Temperature tool. For a destination alone, use the Send Destination to Car tool. Combine either with other everyday changes in the Control Car tool.
- For a standalone seat change, cooling, or rear seat heat, use the Set Seat Climate tool. Combine front seat heat with other everyday changes in the Control Car tool.

## Conditional commands

For "If Midnight is over 80°F inside, cool it to 72°F," read climate once with the Get Vehicle Info tool. Compare the measured cabin temperature with the threshold in the same unit. A target setting does not establish the actual temperature. Only act on a fresh, timestamped reading that satisfies the condition. If the value or its age is unknown, explain that and leave the car unchanged.

## Report the outcome

Check Succeeded first. For a partial result, name the Accepted Changes, the Unconfirmed Change, and any Unsent Changes. Stop there. If the user asks to retry, check observable state before retrying only what remains. Never replay the whole sequence automatically.

When Delivery State is Waking Vehicle, say the request was queued while the car wakes. An accepted target temperature does not mean the cabin has reached it.
