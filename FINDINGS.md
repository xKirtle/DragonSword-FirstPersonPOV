# Camera findings

## Othello basic attack findings

Two complete LMB chains showed that Othello's spins happen in his animated skeleton. During the first 0.391 seconds, his pelvis turned about 418°, his upper spine 424° and his head 384°. His gameplay facing stayed fixed and the camera moved just 0.1°. These are horizontal angles tracked continuously across the ±180° boundary.

CombatFollow was 0. Across 284 basic attack samples, the yaw limit was active and the largest difference between gameplay facing and mouse aim was about 64°, inside the 80° limit. The limit therefore had no reason to drag the camera around. Actor remains the default to avoid forcing rapid spins into the view.

## Eye position

The eye position follows the animated head bone with a small offset. The available player skeletons have no dedicated eye bones. The mod smooths motion relative to the capsule. Automatic clearance uses the frontmost nearby head bones plus 4 cm of padding, bounded to 12–19 cm at normal character size. Looking up adds up to 3 cm. Forward lag compensation adds up to 8 cm. If no head pose is available the camera uses the fixed offsets.

## FOV

The camera component and the final view can report different angles. The mod applies the FOV through the local player controller. With `LogZoom` enabled, it checks the camera manager after 20 frames and, when supported, measures the horizontal angle between the edges of the viewport.

## In-game checks

1. Enter first person using either zoom control above. The camera should follow the character's head. On a familiar it follows the rider.
2. Stand still on foot, turn the mouse left or right, then walk forward. The character should already be facing the direction you looked. Try A, D and S to move sideways and backwards while facing the same way. Switch characters, mount, change riders and dismount. First person should resume after each handover without zooming in again.
3. Try a long idle animation, then an attack combo. The view should follow the idle and settle toward your mouse direction during the attack. Move the mouse to each side to check the horizontal limit.
4. Hold Alt to click a menu icon. Showing the cursor should keep the camera in first person. Check your shadow on a sunlit surface.
5. Zoom out and turn the camera while standing still. The mod should leave third-person facing entirely to the game. The normal camera should return, along with your character's head, original pitch limits and normal camera fade.
