# DragonSword: Awakening - First Person POV

**FirstPersonPOV** is a [UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) Lua mod for **DragonSword: Awakening** on Windows. Zoom past the closest third-person view to see through your character's eyes. Zoom back out to return to the game's camera.

Your body, hands and weapons stay visible. The view follows the rider when mounted and resumes when you switch characters or teams. By default, you get a little idle sway, no head bob while running, and a steady view during attacks.

## Installation

1. Install [UE4SS v4.0.0](https://github.com/UE4SS-RE/RE-UE4SS/releases/tag/v4.0.0) in `DS\Binaries\Win64`.
2. Download `DragonSword-FirstPersonPOV-0.1.0.zip` from [Releases](https://github.com/xKirtle/DragonSword-FirstPersonPOV/releases/latest).
3. Close the game. In Steam, right-click the game and choose **Manage > Browse local files**. Extract the ZIP into the folder that contains `DS`.
4. Check that `DS\Binaries\Win64\ue4ss\Mods\FirstPersonPOV\Scripts\main.lua` exists. The included `enabled.txt` turns the mod on.

If you used a test build, move its old mod folder out of `Mods` before installing. Back up any custom `settings.txt` before updating. To uninstall, close the game and remove only the `FirstPersonPOV` folder. The mod makes no changes to saves or game assets.

## Zoom controls

| Input | Enter first person | Return to third person |
| --- | --- | --- |
| Mouse wheel | Scroll one notch past the closest third-person view | Scroll down once |
| Controller | Hold D-pad Left and push the right stick up. Keep pushing for a quarter second at the closest distance, or center the stick there and push up again. | Hold D-pad Left and push the right stick down |

Release D-pad Left to look around normally. Both inputs work on foot and on a familiar. You can enter with one and leave with the other. The game still receives the zoom input, so it may start zooming back immediately. ReverseWheel affects only the mouse.

## Movement and camera

- On foot, turn to look around. **A** and **D** strafe and **S** walks backwards. Sprint with **W**, **W+A** or **W+D**. Sideways dodges are available. Backward dodge and sprint are blocked by default. Rapid changes between directions can occasionally get through.
- The stamina gauge stays in view on foot and on a familiar. The game decides when to display it.
- When climbing a wall on a familiar, the downward limit follows the rider's torso.
- Hold **Alt** to use the cursor. The mod ignores zoom input while the cursor is visible. It yields to cinematic and skill cameras and resumes when gameplay returns.

## Settings

Edit `DS\Binaries\Win64\ue4ss\Mods\FirstPersonPOV\settings.txt` in the game folder. Save and press **Ctrl+R** to reload UE4SS, then zoom into first person again. A restart also works. Missing entries use the defaults below.

- **Field of view** defaults to 110° in first person. Third person uses the game's own FOV. Set either to 0 for game control.
- **Camera motion** can be adjusted separately for walking, combat and idle animations. Set `HeadFollow = false` to turn off animated head rotation. Mouse input remains independent of smoothing.
- **Looking down** stops 5° short of straight down by default. If a character's neck seam shows, try `LookDown = 75`.
- **Hair and headgear** clearance is estimated from the skeleton. Raise `EyeForward` if a costume still clips into view.

<details open>
<summary>All settings and defaults</summary>

| Setting | Default | Effect |
| --- | --- | --- |
| `FirstPersonFOV` | 110 | Horizontal FOV in degrees. Positive values are limited to 30–120. Set to 0 for game FOV |
| `ThirdPersonFOV` | 0 | Game FOV by default. Set to 30–120 for a custom angle |
| `StaminaHUD` | true | Move the native stamina gauge into first-person view |
| `StaminaX` | -210 | Horizontal offset in UI units from center. Negative moves left, positive moves right |
| `StaminaScale` | 1.5 | Gauge scale in first person, from 0.5 to 2.5 |
| `Strafe` | true | Keep facing the mouse direction during first-person walking and sprinting on foot |
| `ForwardOnlySprint` | true | Sprint only in a forward direction on foot in first person. W+A and W+D are allowed |
| `BlockBackwardSprintDodge` | true | Block backward dodges and backward sprinting even when ForwardOnlySprint is off |
| `EyeUp` | 5 | Centimetres above the head bone, scaled by character size |
| `AutoEyeClearance` | true | Estimate clearance once per mesh. Set false to use EyeForward alone before neck clearance |
| `EyeForward` | 7 | Forward distance in cm, scaled by character size. A minimum with automatic clearance on |
| `LookDown` | 85 | Maximum downward angle in degrees. Relative to the rider's torso during familiar climbs |
| `NeckClearance` | 4 | Extra forward distance in cm at maximum downward pitch, scaled by character size. Set to 0 to disable |
| `IdleSway` | 10 | Percentage of sway retained during ordinary standing. With HeadFollow on, longer idle animations use FollowStrength |
| `HeadFollow` | true | Add animated head rotation to first-person mouse look |
| `MovementFollow` | 0 | Percentage of normal rotation and step motion while moving on foot. 0 removes head bobbing |
| `YawReference` | Actor | Actor, Spine or Pelvis. Selects the center of the animation yaw limit |
| `AnimationYawLimit` | 80 | Horizontal degrees per side during on-foot actions. 0 or 180 disables it |
| `CombatFollow` | 0 | Percentage of normal follow retained during recognized attacks, skills and dodges on foot |
| `FollowStrength` | 40 | Percentage of animated head rotation. 0 removes the extra rotation, 100 restores full movement |
| `TurnWhileIdle` | true | Turn the standing character with the mouse in first person on foot |
| `IdleTurnSpeed` | 900 | Maximum turning speed in degrees per second. Lower for a slower catch-up after fast mouse turns |
| `FollowSmoothing` | 0.06 | Animation rotation smoothing in seconds. Use 0 for immediate rotation. Mouse input is independent of this setting |
| `Stabilize` | 0.045 | Head position smoothing in seconds. 0 skips this step. MovementFollow still applies on foot |
| `ReduceFade` | true | Reduce the game's close-camera fading on the player and weapons |
| `ReverseWheel` | false | Set true if the game zooms in with wheel down |
| `LogZoom` | false | Enable startup messages, zoom samples, mode changes and camera measurements. Warnings and errors stay visible when disabled. |

</details>

## Tuning head movement

The default preset uses 40% of animated head rotation when normal follow is active. A 20° head turn adds 8° to the view. Ordinary standing uses 10% of that movement, so the same turn would add 0.8°. Longer idle animations get normal follow.

- **For walking, strafing and sprinting**, `MovementFollow = 0` completely removes head bobbing and animated head turns. The camera still travels with your character and allows large posture changes and headgear clearance. Set it to 25 for some motion or 100 for full step motion and normal head follow strength. This works independently of the Strafe setting. Idle animations, combat and riding keep their own behavior.
- **For combat**, start with `CombatFollow = 0`. The last visible offset fades out over 60 ms when the mod recognizes an attack, skill or dodge on foot. It holds through gaps up to 160 ms and eases back over 220 ms. A spin during this period never enters the rotation filter at zero follow.
- **For a little combat movement**, set `CombatFollow = 25`. This keeps a quarter of your normal follow, or 10% of the original motion at the defaults. Set it to 100 to keep your usual follow throughout. Set `HeadFollow = false` to disable animated head rotation everywhere. The movement position adjustment and yaw limit still apply.
- **If turns feel delayed**, lower `FollowSmoothing`. It filters animated turns, nods and tilts. At 0.06 seconds, a small head turn covers roughly 63% of the distance in 60 ms and 95% in 180 ms. At 1 second it takes roughly 3 seconds to settle. Change `FollowStrength` to reduce how far the view turns.
- **For softer motion in all directions**, adjust `Stabilize`. It smooths the head position relative to the body before MovementFollow is applied. Very high values can make the camera lag behind the head. Mouse input and movement through the world stay immediate.

The mod checks animation names, the game's combat category, evasion state and scripted movement. Some character-specific moves may go unrecognized. The physical camera still follows the moving head and the game can take over for skill cameras.

## Horizontal look during animations

`AnimationYawLimit = 80` allows 80° left and 80° right of the selected reference in first person on foot. Try 65 for a tighter range or 90 to see directly sideways. Set it to 0 to disable the limit. It works with HeadFollow on or off.

The limit applies during attacks, dodges, scripted idles and other actions that control the character's facing. If the reference turns far enough, the edge of that range carries the view with it. Extra mouse travel at the stop is discarded so you can reverse immediately. Animated offsets are clipped separately and never steer your aim. Pitch, ordinary movement, familiar riding and third-person play retain their existing controls.

Set `YawReference` to one of these values in settings.txt, then press Ctrl+R and zoom back in.

| Value | Center of the view limit |
| --- | --- |
| Actor | Gameplay facing. The default keeps most animated spins out of the view. |
| Spine | Upper torso (spine_03). Includes twists and attack spins. |
| Pelvis | Hips (Pelvis). Follows lower-body turns and can still spin very quickly. |

Spine and Pelvis affect only the horizontal view limit. They can pull the view away from your aim even with CombatFollow at 0. Mouse aim stays relative to Actor. When the action ends, the camera eases back to your normal view. A missing bone falls back to Actor. With AnimationYawLimit disabled, changing YawReference has no effect.

## Known limitations

- The game controls targeting, footwork and attack animations. Some attacks can pass outside the view. Fast spins can be disorienting with Spine or Pelvis selected.
- Separate heads and hair can still cast shadows. When the character uses a combined mesh, the shadow may lack a head.
- Set `LogZoom = true` to log camera changes and FOV measurements. Look for `[FirstPersonPOV]` in `DS\Binaries\Win64\ue4ss\UE4SS.log`. Warnings and errors remain enabled by default.

## Development

From the repository root, run `lua tests/zoom.lua` with Lua 5.4. The tests simulate the game's camera and inputs and deliberately trigger one camera error to verify recovery. Run `python build.py` to create the installable ZIP in `dist/`.

See [FINDINGS.md](https://github.com/xKirtle/DragonSword-FirstPersonPOV/blob/main/FINDINGS.md) for the camera measurements and [CHANGELOG.md](https://github.com/xKirtle/DragonSword-FirstPersonPOV/blob/main/CHANGELOG.md) for release history.

## License

[MIT](https://github.com/xKirtle/DragonSword-FirstPersonPOV/blob/main/LICENSE). This is an unofficial mod.
