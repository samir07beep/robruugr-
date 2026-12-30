# robrun

External ROB RUN cheat. No injection, no driver, no DX hook.

## Build
1. Visual Studio 2022 Build Tools with "Desktop development with C++"
2. cmake and git on PATH
3. `build.bat`

## Use
1. Launch ROB RUN, load into a server, set the game to **borderless windowed**
2. `out\robrun.exe`
3. `Insert` menu, `F8` hide overlay

## Offsets
Shipped values are UE5 defaults and mostly wrong for this build. Resolve them:

    out\dump.exe PlayerState
    out\dump.exe Character
    out\dump.exe --bones

Paste results into `out\offsets.json`, restart the cheat. Zero means "feature off",
so nothing crashes on a missing field.

Fields that are always game specific: APlayerState_Role, ACharacter_Health,
ACharacter_MaxHealth, ACharacter_bIsAiming, APawn_HeldWeapon, AWeapon_Ammo,
AWeapon_Recoil, AWeapon_Spread, ALoot_Value, camera/base/postprocess offsets.

## HWID
`spoof.bat` as admin, then reboot, then a fresh Steam account.
Covers MachineGuid, HwProfileGuid, hostname, volume serial, MAC.
SMBIOS UUID and disk serial need a driver.

## Limits
- Silent aim writes ControlRotation, it does not intercept shots
- Chams need the game to render a custom-depth pass
- Freecam races the engine camera and jitters while strafing
- Nothing here is permanently undetected