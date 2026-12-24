#pragma once
#import <Foundation/Foundation.h>

/// Fork option: force the game's rumble to the iPhone's Taptic Engine while a controller is connected.
///
/// Some controllers (GameSir X5 Lite) advertise GameController haptics even though they have no vibration
/// motors, so the engine routes rumble to the controller and the phone stays silent. While this is enabled,
/// `GCController.haptics` is hidden from this process: the engine's haptics patch (0556) then sees player 1
/// with no controller channels and falls back to the phone Taptic Engine, as long as phone haptics are on.
void ibuilder_set_force_phone_rumble(BOOL enabled);
BOOL ibuilder_force_phone_rumble(void);
