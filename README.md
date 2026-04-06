# attendance_mobile_app

# SmartQ Attendance Mobile App

A production-ready Flutter mobile application for employee attendance tracking. This app provides real-time clock in/out functionality, onsite service scheduling, and complete attendance record management with local data persistence.

## 🎯 Features

### Core Functionality
- **Clock In/Out System**: Tap employee ID to clock in; tap again to clock out
- **Quick Access Buttons**: One-tap access to 5 pre-configured employees  
- **Manual Logout**: Dedicated manual clock-out feature with ID validation
- **Onsite Service Tracking**: Log off-site work with location and time details
- **Local Data Persistence**: All records automatically saved to device storage
- **Real-Time Display**: Live clock showing current time and formatted date

### User Interface
- **Mobile-Optimized Design**: Touch-friendly interfaces and responsive layouts
- **Comprehensive Feedback**: Color-coded buttons and success confirmations
- **Input Validation**: Real-time validation for all employee IDs and times
- **Auto-Navigation**: 3-second auto-return after successful actions
- **Accessibility**: Proper focus management and keyboard support

## 📋 Requirements

- **Flutter**: 3.32.8 or later
- **Dart**: 3.8 or later  
- **Device**: Android 5.0+ or iOS 11.0+
- **Storage**: ~50MB free space

## 🚀 Getting Started

### Installation

1. **Clone or access the project**:
   ```bash
   cd attendance_mobile_app
   ```

2. **Get dependencies**:
   ```bash
   flutter pub get
   ```

3. **Run the app**:
   ```bash
   flutter run
   ```

### Build for Production

**Android APK**:
```bash
flutter build apk --release
```

**Android App Bundle**:
```bash
flutter build appbundle --release
```

**iOS**:
```bash
flutter build ios --release
```

**Desktop (Windows)**:
```bash
flutter build windows --release
```

**Web**:
```bash
flutter build web --release
```

## 📱 Screens

### 1. Home Screen
- Employee ID input field with validation
- Quick access buttons for 5 employees
- Manual Logout button (orange)
- Onsite Service button (blue)
- Real-time clock and date display

### 2. Success Screen
- Success confirmation with checkmark icon
- Employee details (name, ID, department)
- Location and site information
- Time in/out timestamps
- Auto-returns to home after 3 seconds

### 3. Manual Logout Screen
- Employee ID input
- Logout button
- Cancel button to return home

### 4. Onsite Service Screen
- Employee ID field
- Site/location field
- Time In field (HH:MM AM/PM format)
- Time Out field (HH:MM AM/PM format)
- Save Schedule button
- Cancel button

## 👥 Employee Database

The following employees are pre-configured:

| ID | Name | Department |
|---|---|---|
| EMP001 | JUAN DELA CRUZ | Engineering |
| EMP002 | MARIA SANTOS | Human Resources |
| EMP003 | PEDRO GARCIA | Sales |
| EMP004 | ANNA REYES | Engineering |
| EMP005 | JOSE CRUZ | Marketing |

## 💾 Data Storage

All attendance records are stored locally using SharedPreferences with the following structure:

```json
{
  "id": "1711532400000",
  "employeeId": "EMP001",
  "employeeName": "JUAN DELA CRUZ",
  "date": "2026-03-27",
  "timeIn": "08:30:45 AM",
  "timeOut": "05:15:30 PM",
  "location": "Company",
  "site": null
}
```

## ⏰ Time Format

- **Display**: 12-hour format with AM/PM (e.g., "02:30:45 PM")
- **Input Validation**: Accepts HH:MM AM/PM (e.g., "08:30 AM")
- **Date Display**: Full format (e.g., "Monday, March 27, 2026")

## 🔧 Technical Details

### Dependencies
- `flutter`: UI framework
- `shared_preferences: ^2.2.0`: Local data storage
- `intl: ^0.19.0`: Internationalized date/time formatting
- `cupertino_icons: ^1.0.8`: Icon set

### Architecture
- **State Management**: StatefulWidget with local state
- **Data Models**: Employee and AttendanceRecord classes
- **UI Components**: Material Design 3
- **Storage**: Local SharedPreferences

### Code Organization
```
lib/main.dart
├── AttendanceApp (Root widget)
├── AttendanceHome (Main screen)
├── Employee (Data model)
├── AttendanceRecord (Data model)
└── Helper functions and UI builders
```

## 🧪 Testing

Run all tests:
```bash
flutter test
```

Run analysis:
```bash
flutter analyze
```

## 📝 Usage Workflow

### Clock In
1. Enter employee ID or tap quick access button
2. Hit enter or tap "Clock In / Out" button
3. Confirmation shows on success screen
4. Auto-returns to home after 3 seconds

### Clock Out (Auto)
1. Same employee scans again same day
2. System automatically marks as clock out
3. Shows updated record with time out

### Clock Out (Manual)
1. Tap "Manual Logout" button
2. Enter employee ID
3. Tap "Logout" button
4. Success confirmation appears

### Onsite Service
1. Tap "Onsite Service" button
2. Enter employee ID, site, start time, end time
3. Times must be in "HH:MM AM/PM" format
4. Tap "Save Schedule"
5. Record saved with "Onsite" location

## 🔌 Backend Integration

To connect to a backend API:

1. Create an API service class in `lib/services/api_service.dart`
2. Replace SharedPreferences calls with HTTP requests
3. Update record models for API serialization
4. Implement error handling and network timeouts
5. Add authentication/authorization tokens

## 🐛 Troubleshooting

### App Won't Start
```bash
flutter clean
flutter pub get
flutter run
```

### Time Display Issues
Ensure device time/timezone is set correctly. The app uses system time.

### Records Not Saving
Check device storage is not full. SharedPreferences stores data in app cache.

### Import Errors
```bash
flutter pub get
flutter pub upgrade
```

## 📱 Platform Support

| Platform | Status | Notes |
|----------|--------|-------|
| Android | ✅ Full | Android 5.0+ |
| iOS | ✅ Full | iOS 11.0+ |
| Windows | ✅ Full | Desktop app |
| macOS | ✅ Full | Requires Xcode |
| Web | ✅ Limited | No persistent storage |

## 📄 License

This project is part of the SmartQ Attendance System suite.

## 🤝 Contributing

To contribute improvements:
1. Test changes thoroughly
2. Run `flutter analyze` before committing
3. Update documentation
4. Create pull requests with clear descriptions

## 📞 Support

For issues or questions, refer to the main project documentation or contact the development team.

---

**Last Updated**: March 27, 2026  
**Version**: 1.0.0  
**Status**: ✅ Production Ready

