# Lact8

A lactate threshold testing app for iOS that helps athletes identify their aerobic (LT1) and anaerobic (LT2) thresholds and calculate personalized training zones.

## Features

- **Guided step tests** - Enter lactate, heart rate and intensity per step, with a stage timer that buzzes when it is time to sample, a live lactate curve, and a draft that survives closing the app
- **Any unit you train in** - Watts, km/h, or pace (min/km) for running; decimal commas accepted
- **Automatic threshold detection** - LT1 via first significant lactate rise (>0.3 mmol/L); LT2 via the D-max method
- **A report that explains itself** - Plain-English training takeaways, the 4 mmol/L (OBLA) reference, W/kg, and data-quality notes that say how far to trust the result
- **Compare over time** - Overlay the previous test on the lactate curve, see the change in each threshold, and chart progression per sport
- **Training zones** - 3-Zone (Simple), 7-Zone (Touretski) or 8-Zone (Couzens), with intensity and heart-rate ranges side by side, shareable as text
- **Edit and export** - Correct a saved test, share a summary or Markdown report, or export everything as CSV or JSON

## Requirements

- iOS 16.0+
- Xcode 15.0+
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (for project generation)

## Installation

1. Clone the repository:
   ```bash
   git clone https://github.com/benreeve1984/lact8-iphone.git
   cd lact8-iphone
   ```

2. Generate the Xcode project:
   ```bash
   xcodegen generate
   ```

3. Open in Xcode:
   ```bash
   open Lact8.xcodeproj
   ```

4. Select your development team in Signing & Capabilities

5. Build and run (⌘R)

### Shipping to TestFlight

`scripts/ship.sh` archives a Release build and uploads it to App Store Connect. It reads an App Store Connect API key from `~/.appstoreconnect/config` and stamps the build number with the current time.

## How It Works

### Threshold Detection

**LT1 (Aerobic Threshold)**
- Primary: First step where lactate rises >0.3 mmol/L from the previous step
- Fallback: Interpolation to 2.0 mmol/L if no clear rise detected

**LT2 (Anaerobic Threshold)**
- Uses the D-max method: of the steps between LT1 and the final step, the one furthest below the line connecting those two points

### Conducting a Test

1. Start at a comfortable warm-up intensity
2. Increase intensity every 5 minutes (20-30W for cycling, 1 km/h for running)
3. Record lactate, heart rate, and power/pace at the end of each step
4. Continue until lactate rises sharply (>4-6 mmol/L) or exhaustion

## Project Structure

```
lact8-iphone/
├── App/                    # App entry point
├── Models/                 # Data models (LactateTest, TestStep)
├── Views/                  # SwiftUI views
│   ├── Components/         # Reusable charts and report cards
│   ├── Dashboard/          # Current thresholds, progression and zones
│   ├── History/            # Test history list and export
│   ├── NewTest/            # Test recording interface and stage timer
│   ├── Onboarding/         # First-launch walkthrough
│   ├── Report/             # Full report for one test
│   └── Settings/           # App settings
├── ViewModels/             # New-test form state and stage timer
├── Services/               # Threshold, zone and analysis logic, storage, export
├── Constants/              # App constants and thresholds
├── Persistence/            # Core Data stack
├── Errors/                 # Error types
├── Utilities/              # Theme, settings, haptics
├── Resources/              # Assets and Core Data model
└── scripts/                # TestFlight ship script
```

## Acknowledgements

The lactate testing methodology in this app is based on what I learned from [Alan Couzens](https://alancouzens.substack.com/) via the MadCrew Forum and his excellent Substack book *The Science of Maximal Athletic Development*.

Alan's work on training zone calculation, threshold detection, and the application of sports science principles to endurance training has been invaluable. I highly recommend his writing for anyone interested in the science behind endurance performance.

## Disclaimer

This app is for informational purposes only and does not constitute medical advice. Lactate testing should ideally be performed under professional supervision. Consult a qualified sports scientist or physician before making training decisions based on these results.

## License

MIT License - see LICENSE file for details.
