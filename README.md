# CyclePlan Ride 0.1
Separate iPadOS 17+ SwiftUI prototype. Bundle ID com.cycleplan.ride. No cloud account required during rides.

## Windows build
Create a NEW private empty GitHub repository called CyclePlanRide (do not use your existing CyclePlan repository). Open Git Bash inside this folder:

```
git init -b main
git add .
git commit -m "Initial CyclePlan Ride"
git remote add origin https://github.com/Valeye11ow46/CyclePlanRide.git
git push -u origin main
```
Actions automatically builds an unsigned IPA using XcodeGen and Xcode. Download CyclePlanRide-IPA artifact, extract and install via AltStore Classic with AltServer running. Do not uninstall CyclePlan. Free Apple ID sideloading limits apply.

## First connection test
Exit Zwift and MYCYCLING apps and wake trainer. Scan Bluetooth, select trainer, then open Diagnostics. Copy service and characteristic list. FTMS service 1826, control point 2AD9 and supported power range 2AD8 are needed for this prototype's ERG mode. Zwift compatibility does not establish FTMS compatibility. If missing, do not attempt unsupported commands: send diagnostics to developer. Manual mode remains available. Connect HR monitor separately. Cadence currently comes from FTMS indoor bike data only.

Use default 4-minute test first (120 W then 150 W). Request ERG control, confirm power is streaming and control available, enable ERG, then start. Stop if resistance is unexpected; stop pedalling and disconnect or power off per trainer manual if stop does not release resistance. Do not rely on software stop as emergency stop. App pauses when backgrounded or ERG telemetry/control is lost. Power capped at 500 W and trainer range; no proprietary protocol implemented.

## Workouts
Export ZWO in CyclePlan, save in Files, then Import ZWO in Ride. Keep Ride ZWO FTP at 300 W for CyclePlan v0.2 exports (which encode LT2 targets relative to 300 W). LT1 220 W, LT2 280 W. SteadyState, ramp, warmup, cooldown and IntervalsT supported. Unsupported types rejected. Easy/hard carbs 45/60 g/h based on target <= LT1 or above. Reminder every 15 minutes, not a precise consumption schedule. Export TCX after pause/finish and import in CyclePlan. Export before resetting. Last recording stored locally, overwritten by new recording; recovery is for export, not exact workout resume. Manual mode with no sensors records time but no fabricated watts.

## Validation
Swift parser checked on Linux only. No Apple SDK compilation or device Bluetooth test performed. TCX import round trip not tested. Timer is foreground-only and sample timing is approximate. No proprietary MYCYCLING control, automatic inter-app sync or full ride history yet.
